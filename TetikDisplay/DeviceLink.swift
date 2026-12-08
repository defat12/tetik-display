//
//  DeviceLink.swift
//  TetikDisplay (Mac)
//
//  Tek bir iPad/iPhone ile açık bağlantı (USB ya da Wi‑Fi). Gelen paketleri
//  okur, kodlanmış video paketlerini gönderir, gecikmeyi ölçer.
//  Bağlantı kopunca `onDisconnected` bir kez çağrılır; yeniden bağlanmayı
//  USBConnector / WiFiBrowser üstlenir.
//

import Foundation
import TetikProtocol

nonisolated final class DeviceLink: @unchecked Sendable {
    /// iPad/iPhone kendini tanıttı ya da bilgisi değişti (okuma iş parçacığında).
    var onHello: (@Sendable (DeviceHello) -> Void)?
    var onInput: (@Sendable (InputEvent) -> Void)?
    var onKey: (@Sendable (KeyEvent) -> Void)?
    var onNeedKeyFrame: (@Sendable () -> Void)?
    var onDisconnected: (@Sendable () -> Void)?

    let stream: ByteStream
    var kind: TransportKind { stream.kind }

    private let lock = NSLock()
    private var open = true
    private var pendingWrites = 0
    private var pendingAudio = 0
    private var droppedFrames = 0
    private var roundTrip: TimeInterval?
    private let sendQueue = DispatchQueue(label: "tetik.send", qos: .userInteractive)

    /// Bu sayıdan fazla paket gönderilmeyi bekliyorsa (bağlantı yetişemiyorsa)
    /// ara kareleri atlarız. Wi‑Fi'de daha sıkı tutuyoruz ki gecikme birikmesin.
    private var maxPending: Int { stream.kind == .usb ? 3 : 2 }

    init(stream: ByteStream) {
        self.stream = stream
    }

    var isConnected: Bool {
        lock.withLock { open }
    }

    /// Okumayı başlatır. Callback'ler bundan önce ayarlanmalı.
    func start() {
        Thread.detachNewThread { [self] in
            readLoop()
        }
    }

    func close() {
        stream.close()
    }

    /// Video paketi: bağlantı tıkanıyorsa ara kareleri atlar.
    func send(_ data: Data, isKeyFrame: Bool) {
        enum Decision { case send, skip, skipAndAskKey }
        let decision: Decision = lock.withLock {
            guard open else { return .skip }
            if pendingWrites >= maxPending && !isKeyFrame {
                droppedFrames += 1
                return .skipAndAskKey
            }
            pendingWrites += 1
            return .send
        }

        switch decision {
        case .skip:
            return
        case .skipAndAskKey:
            onNeedKeyFrame?()
        case .send:
            enqueueWrite(data, counted: true)
        }
    }

    /// Ses paketi (~10 ms). Bağlantı tıkanırsa sesi biriktirmek yerine atar ki gecikme büyümesin.
    func sendAudio(_ data: Data) {
        let ok: Bool = lock.withLock {
            guard open, pendingAudio < 8 else { return false }
            pendingAudio += 1
            return true
        }
        guard ok else { return }
        let stream = self.stream
        sendQueue.async { [weak self] in
            do {
                try stream.write(data)
            } catch {
                stream.close()
            }
            if let self {
                self.lock.withLock { self.pendingAudio -= 1 }
            }
        }
    }

    /// Küçük kontrol paketleri (ping, bilgi): her zaman gönderilir.
    func sendControl(_ data: Data) {
        guard isConnected else { return }
        enqueueWrite(data, counted: false)
    }

    /// Son ölçülen gidiş-dönüş süresi ve son çağrıdan beri atlanan kare sayısı.
    func takeStats() -> (roundTrip: TimeInterval?, dropped: Int) {
        lock.withLock {
            let result = (roundTrip, droppedFrames)
            droppedFrames = 0
            return result
        }
    }

    func sendPing() {
        sendControl(Packet.makePing(timestamp: Self.now()))
    }

    // MARK: - Özel

    private func enqueueWrite(_ data: Data, counted: Bool) {
        let stream = self.stream
        sendQueue.async { [weak self] in
            do {
                try stream.write(data)
            } catch {
                stream.close() // readLoop fark eder ve bağlantıyı kapatır
            }
            if counted, let self {
                self.lock.withLock { self.pendingWrites -= 1 }
            }
        }
    }

    private func readLoop() {
        while true {
            guard let header = try? stream.read(4) else { break }
            let length = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.bigEndian)
            guard length > 0, length < 1_000_000,
                  let body = try? stream.read(length) else { break }
            handleIncoming(body)
        }

        lock.withLock { open = false }
        stream.close()
        sendQueue.sync {} // bekleyen yazmaların bitmesini bekle
        onDisconnected?()
    }

    private func handleIncoming(_ packet: Data) {
        guard let type = packet.first else { return }
        let payload = Data(packet.dropFirst())

        switch type {
        case Packet.hello:
            if let hello = Packet.parseJSON(DeviceHello.self, payload) {
                onHello?(hello)
            }

        case Packet.deviceInfo where payload.count >= 8:
            // Eski iPad uygulaması (protokol 1): sadece ekran boyutu gelir.
            let width = payload.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 0, as: UInt32.self) }.bigEndian
            let height = payload.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }.bigEndian
            if width > 0, height > 0 {
                onHello?(DeviceHello(protocolVersion: 1, id: "legacy-\(ObjectIdentifier(self).hashValue)",
                                     name: "iPad", kind: .ipad,
                                     pixelWidth: Int(width), pixelHeight: Int(height)))
            }

        case Packet.input:
            if let event = Packet.parseInput(payload) { onInput?(event) }

        case Packet.key:
            if let event = Packet.parseKey(payload) { onKey?(event) }

        case Packet.ping:
            // Karşı taraf gecikme ölçüyor: aynı damgayı geri yolla.
            sendControl(Packet.make(type: Packet.pong, payload: payload))

        case Packet.pong:
            if let sent = Packet.parseTimestamp(payload) {
                let now = Self.now()
                if now >= sent {
                    let rtt = TimeInterval(now - sent) / 1_000_000_000
                    lock.withLock { roundTrip = rtt }
                }
            }

        default:
            break
        }
    }

    /// Monoton saat, nanosaniye.
    private static func now() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }
}
