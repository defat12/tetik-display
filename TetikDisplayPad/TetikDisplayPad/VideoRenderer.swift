//
//  VideoRenderer.swift
//  TetikDisplayPad (iPad / iPhone)
//
//  Gelen H.264 / HEVC karelerini donanımsal olarak çözüp ekrana basar.
//  AVSampleBufferDisplayLayer çözmeyi kendi içinde VideoToolbox ile yapar.
//

import Foundation
import AVFoundation
import CoreMedia
import TetikProtocol

/// Sendable olmayan Core Media nesnelerini ana kuyruğa taşımak için.
nonisolated struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
}

nonisolated final class VideoRenderer: @unchecked Sendable {
    var onFirstFrame: (@Sendable () -> Void)?

    private let lock = NSLock()
    private var format: CMVideoFormatDescription?
    private var lastParameterSets: [Data] = []
    private var lastCodec = VideoCodec.h264
    private var firstFrameShown = false
    private var videoSize = CGSize.zero
    private weak var displayLayer: AVSampleBufferDisplayLayer?

    /// Gelen görüntünün piksel boyutu (dokunuş konumlarını hesaplamak için).
    var currentVideoSize: CGSize {
        lock.withLock { videoSize }
    }

    func attach(_ layer: AVSampleBufferDisplayLayer) {
        layer.videoGravity = .resizeAspect
        lock.withLock { displayLayer = layer }
    }

    /// Yeni bağlantıda eski görüntüyü temizle.
    func reset() {
        lock.withLock {
            format = nil
            lastParameterSets = []
            firstFrameShown = false
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, let layer = self.lock.withLock({ self.displayLayer }) else { return }
            layer.sampleBufferRenderer.flush()
        }
    }

    func updateFormat(parameterSets sets: [Data], codec: VideoCodec) {
        let unchanged = lock.withLock { sets == lastParameterSets && codec == lastCodec }
        if unchanged { return }

        // Parametre setlerini çağrı boyunca sabit kalan belleğe kopyala.
        let buffers: [UnsafeMutablePointer<UInt8>] = sets.map { data in
            let pointer = UnsafeMutablePointer<UInt8>.allocate(capacity: max(data.count, 1))
            data.copyBytes(to: pointer, count: data.count)
            return pointer
        }
        defer { buffers.forEach { $0.deallocate() } }

        let pointers = buffers.map { UnsafePointer($0) }
        let sizes = sets.map { $0.count }

        var newFormat: CMVideoFormatDescription?
        let status: OSStatus
        switch codec {
        case .h264:
            status = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: sets.count,
                parameterSetPointers: pointers,
                parameterSetSizes: sizes,
                nalUnitHeaderLength: 4,
                formatDescriptionOut: &newFormat
            )
        case .hevc:
            status = CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: sets.count,
                parameterSetPointers: pointers,
                parameterSetSizes: sizes,
                nalUnitHeaderLength: 4,
                extensions: nil,
                formatDescriptionOut: &newFormat
            )
        }
        guard status == noErr, let newFormat else {
            print("Format oluşturulamadı: \(status)")
            return
        }

        let dimensions = CMVideoFormatDescriptionGetDimensions(newFormat)
        lock.withLock {
            format = newFormat
            lastParameterSets = sets
            lastCodec = codec
            videoSize = CGSize(width: Int(dimensions.width), height: Int(dimensions.height))
        }
    }

    func enqueue(_ frame: Data) {
        guard let format = lock.withLock({ self.format }) else { return }
        let length = frame.count
        guard length > 0 else { return }

        var blockBuffer: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: length,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: length,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &blockBuffer
        ) == noErr, let blockBuffer else { return }

        let copyStatus = frame.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: length)
        }
        guard copyStatus == noErr else { return }

        var sampleBuffer: CMSampleBuffer?
        var sampleSize = length
        guard CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: format,
            sampleCount: 1,
            sampleTimingEntryCount: 0,
            sampleTimingArray: nil,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        ) == noErr, let sampleBuffer else { return }

        // Zaman damgası beklemeden hemen göster (düşük gecikme).
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }

        let box = UncheckedBox(value: sampleBuffer)
        DispatchQueue.main.async { [weak self] in
            guard let self, let layer = self.lock.withLock({ self.displayLayer }) else { return }
            let renderer = layer.sampleBufferRenderer
            if renderer.status == .failed {
                renderer.flush()
            }
            renderer.enqueue(box.value)

            let isFirst: Bool = self.lock.withLock {
                if self.firstFrameShown { return false }
                self.firstFrameShown = true
                return true
            }
            if isFirst {
                self.onFirstFrame?()
            }
        }
    }
}
