//
//  StreamReceiver.swift
//  TetikDisplayPad (iPad / iPhone)
//
//  7777 portunu dinler. Mac buraya iki yoldan bağlanır:
//    - USB-C / Lightning kablo: usbmuxd üzerinden (Mac tarafında)
//    - Wi‑Fi: bu cihaz Bonjour ile kendini yayınlar, Mac bulup bağlanır
//  Aynı anda tek Mac bağlantısı olur; yeni gelen eskisinin yerini alır
//  (Mac, cihaz kabloyla da bağlıysa Wi‑Fi yerine kabloyu seçer).
//

import Foundation
import Network
import TetikProtocol

nonisolated enum LinkKind: Sendable {
    case usb
    case wifi

    var title: String {
        switch self {
        case .usb: return "USB"
        case .wifi: return "Wi‑Fi"
        }
    }
}

nonisolated final class StreamReceiver: @unchecked Sendable {
    var onParameterSets: (@Sendable ([Data], VideoCodec) -> Void)?
    var onVideoFrame: (@Sendable (Data) -> Void)?
    var onStreamInfo: (@Sendable (StreamInfo) -> Void)?
    /// (örnekleme hızı, kanal, Int16 PCM)
    var onAudio: (@Sendable (UInt32, UInt8, Data) -> Void)?
    /// nil = bağlantı yok.
    var onConnectionChanged: (@Sendable (LinkKind?) -> Void)?

    private let queue = DispatchQueue(label: "tetik.receive", qos: .userInteractive)
    private var listener: NWListener?
    private var connection: NWConnection?
    private var hello: DeviceHello?
    private var advertise = true

    // İstatistik (queue üzerinde)
    private var frames = 0
    private var bytes = 0
    private var roundTrip: TimeInterval?

    func start(advertise: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.advertise = advertise
            self.startListener()
        }
    }

    /// Wi‑Fi görünürlüğünü açar / kapatır (USB her zaman çalışır).
    func setAdvertising(_ enabled: Bool) {
        queue.async { [weak self] in
            guard let self, self.advertise != enabled else { return }
            self.advertise = enabled
            self.startListener()
        }
    }

    /// Cihaz bilgisini günceller; bağlıysa hemen Mac'e gönderir.
    func update(hello newHello: DeviceHello) {
        queue.async { [weak self] in
            guard let self else { return }
            let old = self.hello
            guard old != newHello else { return }
            self.hello = newHello
            if let connection = self.connection {
                self.sendHello(on: connection)
            }
            // Bonjour'da görünen ad / kimlik değiştiyse yayını yenile.
            if self.advertise, self.listener != nil, old?.name != newHello.name || old?.id != newHello.id {
                self.startListener()
            }
        }
    }

    /// Mac'e paket gönder (dokunma / kalem / klavye olayları).
    func send(_ data: Data) {
        queue.async { [weak self] in
            self?.connection?.send(content: data, completion: .contentProcessed { _ in })
        }
    }

    /// Gecikme ölçümü için ping at; son ölçülen değerleri ve sayaçları döndür.
    func takeStats(_ completion: @escaping @Sendable (_ frames: Int, _ bytes: Int, _ roundTrip: TimeInterval?) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            let result = (self.frames, self.bytes, self.roundTrip)
            self.frames = 0
            self.bytes = 0
            self.connection?.send(content: Packet.makePing(timestamp: Self.now()),
                                  completion: .contentProcessed { _ in })
            completion(result.0, result.1, result.2)
        }
    }

    // MARK: - Dinleme

    private func startListener() {
        listener?.cancel()
        listener = nil

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 2
        tcp.keepaliveInterval = 1
        tcp.keepaliveCount = 3
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.allowLocalEndpointReuse = true
        parameters.includePeerToPeer = true
        parameters.serviceClass = .interactiveVideo

        guard let port = NWEndpoint.Port(rawValue: Packet.port),
              let newListener = try? NWListener(using: parameters, on: port) else {
            retryListenerLater()
            return
        }

        if advertise, let hello {
            let txt = NWTXTRecord([Discovery.idKey: hello.id, Discovery.kindKey: hello.kind.rawValue])
            newListener.service = NWListener.Service(name: hello.name, type: Discovery.serviceType, txtRecord: txt)
        }

        newListener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        newListener.stateUpdateHandler = { [weak self, weak newListener] state in
            if case .failed = state, let self, self.listener === newListener {
                self.retryListenerLater()
            }
        }
        newListener.start(queue: queue)
        listener = newListener
    }

    private func retryListenerLater() {
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.startListener()
        }
    }

    private func accept(_ newConnection: NWConnection) {
        // Aynı anda tek Mac bağlantısı.
        connection?.cancel()
        connection = newConnection
        frames = 0
        bytes = 0
        roundTrip = nil

        newConnection.stateUpdateHandler = { [weak self, weak newConnection] state in
            guard let self, let newConnection else { return }
            switch state {
            case .ready:
                guard self.connection === newConnection else { return }
                self.sendHello(on: newConnection)
                let kind: LinkKind = newConnection.currentPath?.usesInterfaceType(.wifi) == true ? .wifi : .usb
                self.onConnectionChanged?(kind)
            case .failed, .cancelled:
                if self.connection === newConnection {
                    self.connection = nil
                    self.onConnectionChanged?(nil)
                }
            default:
                break
            }
        }
        newConnection.start(queue: queue)
        readHeader(newConnection)
    }

    private func sendHello(on conn: NWConnection) {
        guard let hello, let packet = Packet.makeJSON(type: Packet.hello, hello) else { return }
        conn.send(content: packet, completion: .contentProcessed { _ in })
    }

    // MARK: - Paket okuma: [4 bayt uzunluk][1 bayt tür][veri]

    private func readHeader(_ conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            guard let data, data.count == 4 else {
                if isComplete || error != nil { conn.cancel() }
                return
            }
            let length = data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.bigEndian
            guard length > 0, length < 50_000_000 else {
                conn.cancel()
                return
            }
            self.readBody(conn, length: Int(length))
        }
    }

    private func readBody(_ conn: NWConnection, length: Int) {
        conn.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] data, _, _, _ in
            guard let self else { return }
            guard let data, data.count == length else {
                conn.cancel()
                return
            }
            self.handle(Data(data), from: conn)
            self.readHeader(conn)
        }
    }

    private func handle(_ packet: Data, from conn: NWConnection) {
        guard let type = packet.first else { return }
        let payload = Data(packet.dropFirst())

        switch type {
        case Packet.parameterSets, Packet.hevcParameterSets:
            let sets = Packet.parseParameterSets(payload)
            if !sets.isEmpty {
                onParameterSets?(sets, type == Packet.hevcParameterSets ? .hevc : .h264)
            }

        case Packet.videoFrame:
            frames += 1
            bytes += packet.count + 4
            onVideoFrame?(payload)

        case Packet.streamInfo:
            if let info = Packet.parseJSON(StreamInfo.self, payload) {
                onStreamInfo?(info)
            }

        case Packet.audio:
            if let audio = Packet.parseAudio(payload) {
                onAudio?(audio.sampleRate, audio.channels, audio.pcm)
            }

        case Packet.ping:
            conn.send(content: Packet.make(type: Packet.pong, payload: payload),
                      completion: .contentProcessed { _ in })

        case Packet.pong:
            if let sent = Packet.parseTimestamp(payload) {
                let now = Self.now()
                if now >= sent { roundTrip = TimeInterval(now - sent) / 1_000_000_000 }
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
