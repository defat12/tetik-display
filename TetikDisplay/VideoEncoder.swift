//
//  VideoEncoder.swift
//  TetikDisplay (Mac)
//
//  VideoToolbox ile donanımsal, düşük gecikmeli H.264 / HEVC kodlama.
//

import Foundation
import VideoToolbox
import CoreMedia
import TetikProtocol

nonisolated enum EncoderError: LocalizedError {
    case createFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .createFailed(let status): return "Video kodlayıcı oluşturulamadı (\(status))."
        }
    }
}

nonisolated final class VideoEncoder: @unchecked Sendable {
    /// (paket verisi, anahtar kare mi?)
    var onOutput: (@Sendable (Data, Bool) -> Void)?

    private let lock = NSLock()
    private var session: VTCompressionSession?
    private var forceKeyFrame = true
    private var frameCount = 0
    private var byteCount = 0
    private var codec = VideoCodec.h264
    private var fps = 60

    func configure(width: Int, height: Int, codec: VideoCodec, fps: Int, bitRate: Int) throws {
        invalidate()

        let spec = [kVTVideoEncoderSpecification_EnableLowLatencyRateControl: kCFBooleanTrue!] as CFDictionary
        var newSession: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(width),
            height: Int32(height),
            codecType: codec == .hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264,
            encoderSpecification: spec,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: nil,
            refcon: nil,
            compressionSessionOut: &newSession
        )
        guard status == noErr, let s = newSession else {
            throw EncoderError.createFailed(status)
        }

        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ProfileLevel,
                             value: codec == .hevc ? kVTProfileLevel_HEVC_Main_AutoLevel : kVTProfileLevel_H264_ConstrainedHigh_AutoLevel)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: NSNumber(value: fps))
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: NSNumber(value: fps * 4))
        Self.applyBitRate(bitRate, fps: fps, to: s)
        VTCompressionSessionPrepareToEncodeFrames(s)

        lock.withLock {
            session = s
            self.codec = codec
            self.fps = fps
            forceKeyFrame = true
        }
    }

    /// Yayın sürerken bit hızını değiştirir (uyarlanabilir kalite).
    func setBitRate(_ bitRate: Int) {
        let (current, fps) = lock.withLock { (session, self.fps) }
        guard let current else { return }
        Self.applyBitRate(bitRate, fps: fps, to: current)
    }

    private static func applyBitRate(_ bitRate: Int, fps: Int, to session: VTCompressionSession) {
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: bitRate))
        // Ani sahne değişimlerinde bile kabloyu / Wi‑Fi'yi taşırmasın: 1 sn'de en fazla 1.5x.
        let bytesPerSecond = Double(bitRate) / 8 * 1.5
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_DataRateLimits,
                             value: [NSNumber(value: bytesPerSecond), NSNumber(value: 1.0)] as CFArray)
    }

    func invalidate() {
        let old: VTCompressionSession? = lock.withLock {
            let s = session
            session = nil
            return s
        }
        if let old {
            VTCompressionSessionInvalidate(old)
        }
    }

    func requestKeyFrame() {
        lock.withLock { forceKeyFrame = true }
    }

    func takeStats() -> (frames: Int, bytes: Int) {
        lock.withLock {
            let result = (frameCount, byteCount)
            frameCount = 0
            byteCount = 0
            return result
        }
    }

    func encode(_ sampleBuffer: CMSampleBuffer) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let (current, keyFrame): (VTCompressionSession?, Bool) = lock.withLock {
            let k = forceKeyFrame
            forceKeyFrame = false
            return (session, k)
        }
        guard let current else { return }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let frameProps: CFDictionary? = keyFrame
            ? [kVTEncodeFrameOptionKey_ForceKeyFrame: kCFBooleanTrue!] as CFDictionary
            : nil

        VTCompressionSessionEncodeFrame(
            current,
            imageBuffer: pixelBuffer,
            presentationTimeStamp: pts,
            duration: .invalid,
            frameProperties: frameProps,
            infoFlagsOut: nil
        ) { [weak self] status, _, encoded in
            guard status == noErr, let encoded, let self else { return }
            self.handleEncoded(encoded)
        }
    }

    private func handleEncoded(_ sample: CMSampleBuffer) {
        guard let dataBuffer = CMSampleBufferGetDataBuffer(sample) else { return }

        var isKeyFrame = true
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]],
           let first = attachments.first,
           let notSync = first[kCMSampleAttachmentKey_NotSync] as? Bool {
            isKeyFrame = !notSync
        }

        var output = Data()

        // Anahtar karelerden önce SPS/PPS (HEVC'de VPS/SPS/PPS) bilgisini gönder;
        // cihazdaki çözücü bunlarla kurulur.
        let codec = lock.withLock { self.codec }
        if isKeyFrame, let format = CMSampleBufferGetFormatDescription(sample) {
            output.append(Packet.makeParameterSets(Self.parameterSets(of: format, codec: codec), codec: codec))
        }

        let length = CMBlockBufferGetDataLength(dataBuffer)
        var frame = Data(count: length)
        let copyStatus = frame.withUnsafeMutableBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferCopyDataBytes(dataBuffer, atOffset: 0, dataLength: length, destination: base)
        }
        guard copyStatus == noErr else { return }
        output.append(Packet.make(type: Packet.videoFrame, payload: frame))

        lock.withLock {
            frameCount += 1
            byteCount += output.count
        }
        onOutput?(output, isKeyFrame)
    }

    private static func parameterSets(of format: CMFormatDescription, codec: VideoCodec) -> [Data] {
        func get(_ index: Int,
                 _ pointer: UnsafeMutablePointer<UnsafePointer<UInt8>?>?,
                 _ size: UnsafeMutablePointer<Int>?,
                 _ count: UnsafeMutablePointer<Int>?) -> OSStatus {
            switch codec {
            case .hevc:
                return CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(
                    format, parameterSetIndex: index, parameterSetPointerOut: pointer,
                    parameterSetSizeOut: size, parameterSetCountOut: count, nalUnitHeaderLengthOut: nil)
            case .h264:
                return CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                    format, parameterSetIndex: index, parameterSetPointerOut: pointer,
                    parameterSetSizeOut: size, parameterSetCountOut: count, nalUnitHeaderLengthOut: nil)
            }
        }

        var count = 0
        _ = get(0, nil, nil, &count)
        var sets: [Data] = []
        for index in 0..<count {
            var pointer: UnsafePointer<UInt8>?
            var size = 0
            if get(index, &pointer, &size, nil) == noErr, let pointer {
                sets.append(Data(bytes: pointer, count: size))
            }
        }
        return sets
    }
}
