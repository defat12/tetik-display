//
//  AudioPlayer.swift
//  TetikDisplayPad (iPad / iPhone)
//
//  Mac'ten gelen 16 bit PCM sesi düşük gecikmeyle çalar.
//  Ağdaki dalgalanmaları yumuşatmak için ~40 ms tampon tutar; tampon
//  ~150 ms'yi geçerse eski sesi atar ki görüntüyle ses kaymasın.
//

import Foundation
import AVFoundation

nonisolated final class AudioPlayer: @unchecked Sendable {
    private let lock = NSLock()
    private let setupQueue = DispatchQueue(label: "tetik.audio.setup")

    // Halka tampon: araya girmeli stereo Float (L R L R ...).
    private var ring = [Float](repeating: 0, count: 48_000 * 2) // 1 sn
    private var readIndex = 0
    private var available = 0 // örnek (frame * 2)
    private var primed = false

    private var engine: AVAudioEngine?
    private var sampleRate: Double = 0

    /// Çalmaya başlamadan önce biriktirilecek süre.
    private let startLatency = 0.04
    /// Bundan fazla birikirse eski ses atılır.
    private let maxLatency = 0.15

    /// Mac'ten gelen ses parçası (alım kuyruğunda).
    func enqueue(sampleRate rate: UInt32, channels: UInt8, pcm: Data) {
        let rate = Double(rate)
        if rate != lock.withLock({ sampleRate }) {
            restart(sampleRate: rate)
        }

        let channelCount = Int(channels)
        let frames = pcm.count / 2 / channelCount
        guard frames > 0 else { return }

        lock.withLock {
            pcm.withUnsafeBytes { raw in
                let samples = raw.bindMemory(to: Int16.self)
                for frame in 0..<frames {
                    let left = Float(Int16(littleEndian: samples[frame * channelCount])) / 32768
                    let right = channelCount > 1
                        ? Float(Int16(littleEndian: samples[frame * channelCount + 1])) / 32768
                        : left
                    write(left, right)
                }
            }
            // Gecikme birikmesin.
            let maxSamples = Int(sampleRate * maxLatency) * 2
            if available > maxSamples {
                let drop = available - Int(sampleRate * startLatency) * 2
                readIndex = (readIndex + drop) % ring.count
                available -= drop
            }
        }
    }

    func stop() {
        setupQueue.async { [weak self] in
            guard let self else { return }
            let old: AVAudioEngine? = self.lock.withLock {
                let e = self.engine
                self.engine = nil
                self.sampleRate = 0
                self.available = 0
                self.primed = false
                return e
            }
            old?.stop()
        }
    }

    // MARK: - Özel

    /// lock tutulurken çağrılır.
    private func write(_ left: Float, _ right: Float) {
        if available + 2 > ring.count {
            // Tampon dolu: en eskiyi at.
            readIndex = (readIndex + 2) % ring.count
            available -= 2
        }
        let writeIndex = (readIndex + available) % ring.count
        ring[writeIndex] = left
        ring[(writeIndex + 1) % ring.count] = right
        available += 2
    }

    private func restart(sampleRate rate: Double) {
        lock.withLock {
            sampleRate = rate
            available = 0
            primed = false
        }
        setupQueue.async { [weak self] in
            self?.startEngine(sampleRate: rate)
        }
    }

    private func startEngine(sampleRate rate: Double) {
        let old: AVAudioEngine? = lock.withLock {
            let e = engine
            engine = nil
            return e
        }
        old?.stop()

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setPreferredIOBufferDuration(0.005)
        try? session.setActive(true)

        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let newEngine = AVAudioEngine()
        let source = AVAudioSourceNode(format: format) { [weak self] isSilence, _, frameCount, bufferList in
            guard let self else { return noErr }
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            self.render(frames: Int(frameCount), buffers: buffers, isSilence: isSilence)
            return noErr
        }
        newEngine.attach(source)
        newEngine.connect(source, to: newEngine.mainMixerNode, format: format)
        do {
            try newEngine.start()
            lock.withLock { engine = newEngine }
        } catch {
            print("Ses başlatılamadı: \(error.localizedDescription)")
        }
    }

    /// Ses iş parçacığında çağrılır: tampondan çalınacak sesi verir.
    private func render(frames: Int, buffers: UnsafeMutableAudioBufferListPointer, isSilence: UnsafeMutablePointer<ObjCBool>) {
        guard buffers.count >= 2,
              let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
              let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return }

        lock.lock()
        defer { lock.unlock() }

        if !primed && available >= Int(sampleRate * startLatency) * 2 {
            primed = true
        }
        let playable = primed ? min(frames, available / 2) : 0
        for frame in 0..<playable {
            left[frame] = ring[readIndex]
            right[frame] = ring[(readIndex + 1) % ring.count]
            readIndex = (readIndex + 2) % ring.count
        }
        available -= playable * 2
        for frame in playable..<frames {
            left[frame] = 0
            right[frame] = 0
        }
        if playable < frames {
            primed = false // tampon boşaldı: tekrar biraz biriktir
        }
        isSilence.pointee = ObjCBool(playable == 0)
    }
}
