//
//  DeviceLink.swift
//  TetikDisplay (Mac)
//
//  USB üzerinden iPad uygulamasına bağlanır, bağlantı koparsa tekrar dener
//  ve kodlanmış video paketlerini gönderir.
//

import Foundation
import Darwin
import TetikProtocol

nonisolated final class DeviceLink: @unchecked Sendable {
    var onConnected: (@Sendable () -> Void)?
    var onDisconnected: (@Sendable () -> Void)?
    var onNeedKeyFrame: (@Sendable () -> Void)?
    /// iPad bağlanınca ekran boyutunu (piksel, yatay) bildirir.
    var onDeviceInfo: (@Sendable (Int, Int) -> Void)?
    /// iPad'den gelen dokunma / kalem olayları (okuma iş parçacığında).
    var onInput: (@Sendable (InputEvent) -> Void)?
    /// iPad'e bağlı klavyeden gelen tuş olayları (okuma iş parçacığında).
    var onKey: (@Sendable (KeyEvent) -> Void)?

    private let lock = NSLock()
    private var fd: Int32 = -1
    private var deviceID: Int?
    private var generation = 0
    private var pendingWrites = 0
    private let sendQueue = DispatchQueue(label: "tetik.send", qos: .userInteractive)

    /// Bu sayıdan fazla paket gönderilmeyi bekliyorsa (kablo yetişemiyorsa)
    /// ara kareleri atlarız.
    private let maxPending = 3

    var isConnected: Bool {
        lock.withLock { fd >= 0 }
    }

    func deviceAttached(_ id: Int) {
        let gen: Int = lock.withLock {
            deviceID = id
            generation += 1
            return generation
        }
        Thread.detachNewThread { [weak self] in
            self?.connectLoop(deviceID: id, generation: gen)
        }
    }

    func deviceDetached(_ id: Int) {
        lock.withLock {
            if deviceID == id {
                deviceID = nil
                generation += 1
            }
        }
        dropConnection()
    }

    func close() {
        lock.withLock {
            deviceID = nil
            generation += 1
        }
        dropConnection()
    }

    func send(_ data: Data, isKeyFrame: Bool) {
        enum Decision { case send, skip, skipAndAskKey }
        let decision: Decision = lock.withLock {
            guard fd >= 0 else { return .skip }
            if pendingWrites >= maxPending && !isKeyFrame { return .skipAndAskKey }
            pendingWrites += 1
            return .send
        }

        switch decision {
        case .skip:
            return
        case .skipAndAskKey:
            onNeedKeyFrame?()
            return
        case .send:
            sendQueue.async { [weak self] in
                guard let self else { return }
                let socketFD = self.lock.withLock { self.fd }
                if socketFD >= 0 {
                    do {
                        try USBMux.writeAll(socketFD, data)
                    } catch {
                        Darwin.shutdown(socketFD, SHUT_RDWR)
                    }
                }
                self.lock.withLock { self.pendingWrites -= 1 }
            }
        }
    }

    // MARK: - Özel

    private func dropConnection() {
        lock.withLock {
            if fd >= 0 {
                Darwin.shutdown(fd, SHUT_RDWR) // readLoop bunu fark edip soketi kapatır
            }
        }
    }

    private func isCurrent(_ gen: Int) -> Bool {
        lock.withLock { generation == gen }
    }

    /// iPad uygulaması açılana kadar saniyede bir bağlanmayı dener.
    private func connectLoop(deviceID id: Int, generation gen: Int) {
        while isCurrent(gen) {
            if let socketFD = try? USBMux.connect(deviceID: id, port: Packet.port) {
                let accepted: Bool = lock.withLock {
                    guard generation == gen, fd < 0 else { return false }
                    fd = socketFD
                    pendingWrites = 0
                    return true
                }
                guard accepted else {
                    Darwin.close(socketFD)
                    return
                }
                onConnected?()
                readLoop(socketFD, deviceID: id)
                return
            }
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// Bağlantı açık kaldığı sürece iPad'den gelen paketleri okur.
    private func readLoop(_ socketFD: Int32, deviceID id: Int) {
        while true {
            guard let header = try? USBMux.readExactly(socketFD, 4) else { break }
            let length = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.bigEndian)
            guard length > 0, length < 1_000_000,
                  let body = try? USBMux.readExactly(socketFD, length) else { break }
            handleIncoming(body)
        }

        lock.withLock {
            if fd == socketFD { fd = -1 }
        }
        sendQueue.sync {} // bekleyen yazmaların bitmesini bekle
        Darwin.close(socketFD)
        onDisconnected?()

        // Cihaz hâlâ takılıysa (örn. iPad uygulaması kapatılıp açıldıysa) tekrar dene.
        let retryGen: Int? = lock.withLock {
            guard deviceID == id else { return nil }
            generation += 1
            return generation
        }
        if let retryGen {
            Thread.sleep(forTimeInterval: 1)
            connectLoop(deviceID: id, generation: retryGen)
        }
    }

    private func handleIncoming(_ packet: Data) {
        guard let type = packet.first else { return }
        let payload = Data(packet.dropFirst())

        if type == Packet.deviceInfo, payload.count >= 8 {
            let width = payload.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 0, as: UInt32.self) }.bigEndian
            let height = payload.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }.bigEndian
            if width > 0, height > 0 {
                onDeviceInfo?(Int(width), Int(height))
            }
        } else if type == Packet.input, let event = Packet.parseInput(payload) {
            onInput?(event)
        } else if type == Packet.key, let event = Packet.parseKey(payload) {
            onKey?(event)
        }
    }
}
