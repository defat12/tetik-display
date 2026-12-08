//
//  AudioCapture.swift
//  TetikDisplay (Mac)
//
//  "Tetik Display" ses sürücüsüyle çalışır (AudioDriver/). Sürücü Ses ayarlarında
//  bir çıkış aygıtı olarak görünür ve oraya giden sesi kendi girişine geri verir.
//  Bu sınıf o girişi okuyup 16 bit stereo PCM'e çevirir ve ~10 ms'lik parçalar
//  halinde verir. Ayrıca bağlanınca Mac'in ses çıkışını Tetik Display'e
//  geçirir, bağlantı bitince eski çıkışa döndürür.
//
//  İlk kullanımda macOS mikrofon izni ister (sanal aygıtın girişini okumak için).
//

import Foundation
import CoreAudio
import AudioToolbox

nonisolated enum AudioCaptureError: LocalizedError {
    case driverMissing
    case ioProc(OSStatus)

    var errorDescription: String? {
        switch self {
        case .driverMissing:
            return "Ses sürücüsü kurulu değil. Terminal'de AudioDriver/install.sh çalıştır."
        case .ioProc(let s):
            return "Ses başlatılamadı (\(s)). Sistem Ayarları → Gizlilik ve Güvenlik → Mikrofon → Tetik Display açık mı?"
        }
    }
}

nonisolated final class AudioCapture: @unchecked Sendable {
    /// Sürücünün aygıt kimliği (AudioDriver/TetikAudio.c ile aynı olmalı).
    static let deviceUID = "TetikDisplayAudio_UID"

    /// (örnekleme hızı, kanal sayısı = 2, Int16 PCM) — ses kuyruğunda çağrılır.
    var onAudio: (@Sendable (UInt32, UInt8, Data) -> Void)?

    private let queue = DispatchQueue(label: "tetik.audio", qos: .userInteractive)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var pending = Data()
    private var previousOutput: AudioObjectID?

    private(set) var isRunning = false

    /// Sürücü kurulu mu?
    static var isDriverInstalled: Bool { driverDevice() != nil }

    func start() throws {
        guard !isRunning else { return }
        guard let device = Self.driverDevice() else { throw AudioCaptureError.driverMissing }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamFormat,
                                                 mScope: kAudioObjectPropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var rate: UInt32 = 48_000
        if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &format) == noErr, format.mSampleRate > 0 {
            rate = UInt32(format.mSampleRate.rounded())
        }

        var newProc: AudioDeviceIOProcID?
        var status = AudioDeviceCreateIOProcIDWithBlock(&newProc, device, queue) { [weak self] _, inputData, _, _, _ in
            self?.consume(inputData, sampleRate: rate)
        }
        guard status == noErr, let newProc else { throw AudioCaptureError.ioProc(status) }

        status = AudioDeviceStart(device, newProc)
        guard status == noErr else {
            AudioDeviceDestroyIOProcID(device, newProc)
            throw AudioCaptureError.ioProc(status)
        }
        deviceID = device
        procID = newProc
        isRunning = true
    }

    func stop() {
        if let procID, deviceID != kAudioObjectUnknown {
            AudioDeviceStop(deviceID, procID)
            AudioDeviceDestroyIOProcID(deviceID, procID)
        }
        procID = nil
        deviceID = AudioObjectID(kAudioObjectUnknown)
        isRunning = false
        queue.async { [weak self] in self?.pending.removeAll() }
    }

    // MARK: - Mac'in ses çıkışı

    /// Mac'in ses çıkışını Tetik Display yapar; öncekini hatırlar.
    func routeMacOutputToDevice() {
        guard let driver = Self.driverDevice(), let current = Self.defaultOutput(), current != driver else { return }
        previousOutput = current
        Self.setDefaultOutput(driver)
    }

    /// Çıkış hâlâ Tetik Display ise önceki çıkışa döndürür.
    func restoreMacOutput() {
        guard let previous = previousOutput else { return }
        previousOutput = nil
        guard let driver = Self.driverDevice(), Self.defaultOutput() == driver else { return }
        Self.setDefaultOutput(previous)
    }

    private static func driverDevice() -> AudioObjectID? {
        var uid = deviceUID as CFString
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = withUnsafeMutablePointer(to: &uid) { uidPointer in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                       UInt32(MemoryLayout<CFString>.size), uidPointer, &size, &device)
        }
        guard status == noErr, device != kAudioObjectUnknown else { return nil }
        return device
    }

    private static func defaultOutput() -> AudioObjectID? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        return device
    }

    private static func setDefaultOutput(_ device: AudioObjectID) {
        var value = device
        let size = UInt32(MemoryLayout<AudioObjectID>.size)
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
            var address = AudioObjectPropertyAddress(mSelector: selector,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, size, &value)
        }
    }

    // MARK: - Dönüştürme (ses kuyruğunda)

    /// Float32 (araya girmeli ya da kanal başına ayrı) -> Int16 stereo araya girmeli.
    private func consume(_ input: UnsafePointer<AudioBufferList>, sampleRate: UInt32) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = buffers.first, let firstData = first.mData else { return }
        let floatSize = MemoryLayout<Float>.size

        var chunk = Data()
        if buffers.count == 1 {
            // Tek tampon: kanallar araya girmiş (L R L R ...).
            let channels = max(Int(first.mNumberChannels), 1)
            let frames = Int(first.mDataByteSize) / floatSize / channels
            let samples = firstData.assumingMemoryBound(to: Float.self)
            chunk = Self.interleave(frames: frames) { frame in
                let left = samples[frame * channels]
                return (left, channels > 1 ? samples[frame * channels + 1] : left)
            }
        } else {
            // Kanal başına ayrı tampon.
            guard let secondData = buffers[1].mData else { return }
            let frames = min(Int(first.mDataByteSize), Int(buffers[1].mDataByteSize)) / floatSize
            let left = firstData.assumingMemoryBound(to: Float.self)
            let right = secondData.assumingMemoryBound(to: Float.self)
            chunk = Self.interleave(frames: frames) { frame in (left[frame], right[frame]) }
        }
        // Sessizlik gönderme (cihaz kendi tarafında sessizlik çalar).
        guard !chunk.isEmpty, !chunk.allSatisfy({ $0 == 0 }) else { return }
        pending.append(chunk)

        // ~10 ms'lik parçalar halinde gönder (az paket, düşük gecikme).
        let chunkBytes = Int(sampleRate / 100) * 4
        while pending.count >= chunkBytes {
            let piece = pending.prefix(chunkBytes)
            pending.removeFirst(chunkBytes)
            onAudio?(sampleRate, 2, Data(piece))
        }
    }

    private static func interleave(frames: Int, _ sample: (Int) -> (Float, Float)) -> Data {
        guard frames > 0 else { return Data() }
        var data = Data(count: frames * 4)
        data.withUnsafeMutableBytes { raw in
            let out = raw.bindMemory(to: Int16.self)
            for frame in 0..<frames {
                let (left, right) = sample(frame)
                out[frame * 2] = toInt16(left).littleEndian
                out[frame * 2 + 1] = toInt16(right).littleEndian
            }
        }
        return data
    }

    private static func toInt16(_ value: Float) -> Int16 {
        Int16(max(-1, min(1, value)) * 32767)
    }
}
