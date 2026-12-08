//
//  Transport.swift
//  TetikDisplay (Mac)
//
//  iPad/iPhone ile konuşulan bayt akışı. İki çeşit var:
//    - USB: usbmuxd üzerinden açılan ham soket (kablo, en düşük gecikme)
//    - Wi‑Fi: Bonjour ile bulunan cihaza Network.framework TCP bağlantısı
//  DeviceLink ikisini de aynı şekilde kullanır (engelleyen okuma / yazma).
//

import Foundation
import Darwin
import Network

nonisolated enum TransportKind: String, Sendable {
    case usb
    case wifi

    var title: String {
        switch self {
        case .usb: return "USB"
        case .wifi: return "Wi‑Fi"
        }
    }

    var symbol: String {
        switch self {
        case .usb: return "cable.connector"
        case .wifi: return "wifi"
        }
    }
}

nonisolated enum TransportError: LocalizedError {
    case closed
    case timeout
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .closed: return "Bağlantı kapandı."
        case .timeout: return "Bağlantı zaman aşımına uğradı."
        case .failed(let message): return message
        }
    }
}

/// Engelleyen (blocking) okuma / yazma yapan bağlantı. Ayrı iş parçacıklarından çağrılır.
nonisolated protocol ByteStream: AnyObject, Sendable {
    var kind: TransportKind { get }
    func write(_ data: Data) throws
    func read(_ count: Int) throws -> Data
    /// Bekleyen okuma / yazmaları uyandırır; tekrar çağrılabilir.
    func close()
}

// MARK: - USB

nonisolated final class USBByteStream: ByteStream, @unchecked Sendable {
    let kind = TransportKind.usb
    private let fd: Int32
    private let lock = NSLock()
    private var isShutdown = false

    init(fd: Int32) {
        self.fd = fd
    }

    deinit {
        Darwin.close(fd)
    }

    func write(_ data: Data) throws {
        try USBMux.writeAll(fd, data)
    }

    func read(_ count: Int) throws -> Data {
        try USBMux.readExactly(fd, count)
    }

    func close() {
        lock.withLock {
            guard !isShutdown else { return }
            isShutdown = true
            Darwin.shutdown(fd, SHUT_RDWR) // bekleyen read/write hata ile döner
        }
    }
}

// MARK: - Wi‑Fi

nonisolated final class NetworkByteStream: ByteStream, @unchecked Sendable {
    let kind = TransportKind.wifi
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "tetik.wifi", qos: .userInteractive)

    private init(connection: NWConnection) {
        self.connection = connection
    }

    /// Bonjour ile bulunan cihaza bağlanır; hazır olana kadar bekler.
    static func connect(to endpoint: NWEndpoint, timeout: TimeInterval = 5) throws -> NetworkByteStream {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 2
        tcp.keepaliveInterval = 1
        tcp.keepaliveCount = 3
        tcp.connectionTimeout = Int(timeout)
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.serviceClass = .interactiveVideo
        parameters.prohibitedInterfaceTypes = [.cellular]

        let connection = NWConnection(to: endpoint, using: parameters)
        let stream = NetworkByteStream(connection: connection)

        let semaphore = DispatchSemaphore(value: 0)
        let result = ResultBox()
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                if result.set(nil) { semaphore.signal() }
            case .failed(let error), .waiting(let error):
                if result.set(error.localizedDescription) { semaphore.signal() }
            case .cancelled:
                if result.set("İptal edildi.") { semaphore.signal() }
            default:
                break
            }
        }
        connection.start(queue: stream.queue)

        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            connection.cancel()
            throw TransportError.timeout
        }
        if let message = result.message {
            connection.cancel()
            throw TransportError.failed(message)
        }
        // Bundan sonraki durum değişikliklerinde (kopma) okuma zaten hata ile döner.
        connection.stateUpdateHandler = nil
        return stream
    }

    func write(_ data: Data) throws {
        let semaphore = DispatchSemaphore(value: 0)
        let result = ResultBox()
        connection.send(content: data, completion: .contentProcessed { error in
            _ = result.set(error?.localizedDescription)
            semaphore.signal()
        })
        semaphore.wait()
        if let message = result.message { throw TransportError.failed(message) }
    }

    func read(_ count: Int) throws -> Data {
        guard count > 0 else { return Data() }
        let semaphore = DispatchSemaphore(value: 0)
        let box = DataBox()
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, isComplete, error in
            box.data = data
            box.failed = error != nil || (data == nil && isComplete)
            semaphore.signal()
        }
        semaphore.wait()
        guard !box.failed, let data = box.data, data.count == count else { throw TransportError.closed }
        return data
    }

    func close() {
        connection.cancel()
    }

    /// Bağlantı kurulumunda ilk sonucu saklar.
    nonisolated private final class ResultBox: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private(set) var message: String?

        /// İlk çağrıda true döner.
        func set(_ value: String?) -> Bool {
            lock.withLock {
                guard !done else { return false }
                done = true
                message = value
                return true
            }
        }
    }

    nonisolated private final class DataBox: @unchecked Sendable {
        var data: Data?
        var failed = false
    }
}
