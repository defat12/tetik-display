//
//  StreamReceiver.swift
//  TetikDisplayPad (iPad)
//
//  7777 portunu dinler. Mac, usbmuxd üzerinden USB kablo ile bu porta bağlanır.
//

import Foundation
import Network
import TetikProtocol

nonisolated final class StreamReceiver: @unchecked Sendable {
    var onParameterSets: (@Sendable ([Data]) -> Void)?
    var onVideoFrame: (@Sendable (Data) -> Void)?
    var onConnectionChanged: (@Sendable (Bool) -> Void)?

    /// iPad ekranının piksel boyutu (yatay). Mac sanal ekranı buna göre oluşturur.
    var screenWidth: UInt32 = 2360
    var screenHeight: UInt32 = 1640

    private let queue = DispatchQueue(label: "tetik.receive", qos: .userInteractive)
    private var listener: NWListener?
    private var connection: NWConnection?

    func start() {
        queue.async { [weak self] in
            self?.startListener()
        }
    }

    // MARK: - Dinleme

    private func startListener() {
        listener?.cancel()
        listener = nil

        let parameters = NWParameters.tcp
        if let tcp = parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.noDelay = true
        }
        parameters.allowLocalEndpointReuse = true

        guard let port = NWEndpoint.Port(rawValue: Packet.port),
              let newListener = try? NWListener(using: parameters, on: port) else {
            retryListenerLater()
            return
        }

        newListener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        newListener.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                self?.retryListenerLater()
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

        newConnection.stateUpdateHandler = { [weak self, weak newConnection] state in
            guard let self else { return }
            switch state {
            case .ready:
                if let newConnection {
                    self.sendDeviceInfo(on: newConnection)
                }
                self.onConnectionChanged?(true)
            case .failed, .cancelled:
                if let newConnection, self.connection === newConnection {
                    self.connection = nil
                    self.onConnectionChanged?(false)
                }
            default:
                break
            }
        }
        newConnection.start(queue: queue)
        readHeader(newConnection)
    }

    private func sendDeviceInfo(on conn: NWConnection) {
        var payload = Data()
        var width = screenWidth.bigEndian
        var height = screenHeight.bigEndian
        withUnsafeBytes(of: &width) { payload.append(contentsOf: $0) }
        withUnsafeBytes(of: &height) { payload.append(contentsOf: $0) }
        conn.send(content: Packet.make(type: Packet.deviceInfo, payload: payload),
                  completion: .contentProcessed { _ in })
    }

    /// Mac'e paket gönder (dokunma / kalem olayları).
    func send(_ data: Data) {
        queue.async { [weak self] in
            self?.connection?.send(content: data, completion: .contentProcessed { _ in })
        }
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
            self.handle(Data(data))
            self.readHeader(conn)
        }
    }

    private func handle(_ packet: Data) {
        guard let type = packet.first else { return }
        let payload = packet.dropFirst()

        switch type {
        case Packet.parameterSets:
            var sets: [Data] = []
            var index = payload.startIndex
            while index + 2 <= payload.endIndex {
                let size = Int(payload[index]) << 8 | Int(payload[index + 1])
                index += 2
                guard index + size <= payload.endIndex else { break }
                sets.append(Data(payload[index..<(index + size)]))
                index += size
            }
            if !sets.isEmpty {
                onParameterSets?(sets)
            }

        case Packet.videoFrame:
            onVideoFrame?(Data(payload))

        default:
            break
        }
    }
}
