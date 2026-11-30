//
//  USBMux.swift
//  TetikDisplay (Mac)
//
//  macOS'taki usbmuxd servisi üzerinden, USB ile bağlı iPad'deki bir TCP
//  portuna doğrudan bağlanır (Peertalk'un yaptığı şeyin sade bir Swift hali).
//  Not: Bu dosyanın çalışması için App Sandbox kapalı olmalı.
//

import Foundation
import Darwin

nonisolated enum USBMuxError: LocalizedError {
    case socket(String)
    case badMessage
    case connectRefused(Int)

    var errorDescription: String? {
        switch self {
        case .socket(let message): return message
        case .badMessage: return "usbmuxd'den anlaşılamayan cevap geldi."
        case .connectRefused(let code): return "iPad bağlantıyı reddetti (kod \(code))."
        }
    }
}

nonisolated enum USBMux {
    static let socketPath = "/var/run/usbmuxd"

    // MARK: - Soket

    static func openSocket() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw USBMuxError.socket("Soket açılamadı (\(errno)).") }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            for (i, byte) in pathBytes.enumerated() where i < buffer.count - 1 {
                buffer[i] = byte
            }
        }

        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            let err = errno
            Darwin.close(fd)
            throw USBMuxError.socket("usbmuxd'ye bağlanılamadı (\(err)). App Sandbox kapalı mı?")
        }

        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    static func baseMessage(_ type: String) -> [String: Any] {
        [
            "MessageType": type,
            "ClientVersionString": "TetikDisplay-1.0",
            "ProgName": "TetikDisplay",
            "kLibUSBMuxVersion": 3,
        ]
    }

    // MARK: - Mesajlaşma (16 bayt little-endian başlık + XML plist)

    static func send(_ fd: Int32, _ message: [String: Any], tag: UInt32 = 1) throws {
        let body = try PropertyListSerialization.data(fromPropertyList: message, format: .xml, options: 0)
        var packet = Data(capacity: 16 + body.count)
        appendLE(UInt32(16 + body.count), to: &packet) // uzunluk
        appendLE(1, to: &packet)                        // sürüm: plist
        appendLE(8, to: &packet)                        // tür: plist mesajı
        appendLE(tag, to: &packet)
        packet.append(body)
        try writeAll(fd, packet)
    }

    static func receive(_ fd: Int32) throws -> [String: Any] {
        let header = try readExactly(fd, 16)
        let length = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian
        guard length >= 16, length < 1_000_000 else { throw USBMuxError.badMessage }
        let body = try readExactly(fd, Int(length) - 16)
        guard let plist = try PropertyListSerialization.propertyList(from: body, format: nil) as? [String: Any] else {
            throw USBMuxError.badMessage
        }
        return plist
    }

    /// iPad'deki `port`a bağlanır. Başarılı olursa dönen soket, iPad uygulamasıyla
    /// doğrudan konuşan ham bir TCP bağlantısıdır.
    static func connect(deviceID: Int, port: UInt16) throws -> Int32 {
        let fd = try openSocket()
        do {
            var message = baseMessage("Connect")
            message["DeviceID"] = deviceID
            message["PortNumber"] = Int(port.bigEndian) // usbmuxd portu ağ bayt sırasında ister
            try send(fd, message)
            let reply = try receive(fd)
            let number = reply["Number"] as? Int ?? -1
            guard number == 0 else { throw USBMuxError.connectRefused(number) }
            return fd
        } catch {
            Darwin.close(fd)
            throw error
        }
    }

    // MARK: - Yardımcılar

    static func writeAll(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let written = Darwin.write(fd, base + offset, raw.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw USBMuxError.socket("Yazma hatası (\(errno)).")
                }
                if written == 0 { throw USBMuxError.socket("Bağlantı kapandı.") }
                offset += written
            }
        }
    }

    static func readExactly(_ fd: Int32, _ count: Int) throws -> Data {
        var data = Data(count: count)
        guard count > 0 else { return data }
        try data.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < count {
                let n = Darwin.read(fd, base + offset, count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw USBMuxError.socket("Okuma hatası (\(errno)).")
                }
                if n == 0 { throw USBMuxError.socket("Bağlantı kapandı.") }
                offset += n
            }
        }
        return data
    }

    private static func appendLE(_ value: UInt32, to data: inout Data) {
        var v = value.littleEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
    }
}

// MARK: - Cihaz takip

/// USB ile takılan / çıkarılan iOS cihazlarını dinler.
nonisolated final class USBMuxWatcher: @unchecked Sendable {
    var onAttached: (@Sendable (Int) -> Void)?
    var onDetached: (@Sendable (Int) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    private let lock = NSLock()
    private var fd: Int32 = -1
    private var running = false

    func start() {
        stop()
        lock.withLock { running = true }
        Thread.detachNewThread { [weak self] in
            self?.run()
        }
    }

    func stop() {
        lock.withLock {
            running = false
            if fd >= 0 {
                Darwin.shutdown(fd, SHUT_RDWR) // bekleyen read'i uyandırır
            }
        }
    }

    private func run() {
        var socketFD: Int32 = -1
        do {
            socketFD = try USBMux.openSocket()
            let stillRunning: Bool = lock.withLock {
                if running { fd = socketFD }
                return running
            }
            guard stillRunning else {
                Darwin.close(socketFD)
                return
            }

            try USBMux.send(socketFD, USBMux.baseMessage("Listen"))

            while true {
                let message = try USBMux.receive(socketFD)
                switch message["MessageType"] as? String {
                case "Attached":
                    let properties = message["Properties"] as? [String: Any]
                    if properties?["ConnectionType"] as? String == "USB",
                       let deviceID = message["DeviceID"] as? Int {
                        onAttached?(deviceID)
                    }
                case "Detached":
                    if let deviceID = message["DeviceID"] as? Int {
                        onDetached?(deviceID)
                    }
                default:
                    break
                }
            }
        } catch {
            let wasRunning: Bool = lock.withLock {
                if fd == socketFD { fd = -1 }
                return running
            }
            if socketFD >= 0 { Darwin.close(socketFD) }
            if wasRunning {
                onError?(error.localizedDescription)
            }
        }
    }
}
