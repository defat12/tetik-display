//
//  Connectors.swift
//  TetikDisplay (Mac)
//
//  Cihazları bulup bağlantı açan iki parça:
//    - USBConnector: usbmuxd'nin bildirdiği her takılı iPad/iPhone için,
//      Tetik Display uygulaması açılana kadar saniyede bir bağlanmayı dener.
//    - WiFiBrowser: aynı ağdaki iPad/iPhone'ları Bonjour ile bulur.
//

import Foundation
import Network
import TetikProtocol

// MARK: - USB

nonisolated final class USBConnector: @unchecked Sendable {
    /// Yeni bir USB bağlantısı açıldı (arka plan iş parçacığında).
    var onConnected: (@Sendable (_ usbID: Int, _ stream: USBByteStream) -> Void)?
    /// Takılı cihaz sayısı değişti.
    var onAttachedCountChanged: (@Sendable (Int) -> Void)?

    private let lock = NSLock()
    /// Takılı cihaz -> deneme kuşağı. Kuşak değişince eski döngü durur.
    private var attached: [Int: Int] = [:]
    private var busy = Set<Int>()
    private var generation = 0

    func deviceAttached(_ id: Int) {
        let count: Int = lock.withLock {
            generation += 1
            attached[id] = generation
            return attached.count
        }
        onAttachedCountChanged?(count)
        startLoop(id)
    }

    func deviceDetached(_ id: Int) {
        let count: Int = lock.withLock {
            attached[id] = nil
            busy.remove(id)
            return attached.count
        }
        onAttachedCountChanged?(count)
    }

    /// O cihazın oturumu bitti; hâlâ takılıysa yeniden bağlanmayı dene.
    func sessionEnded(_ id: Int) {
        let stillAttached: Bool = lock.withLock {
            busy.remove(id)
            guard attached[id] != nil else { return false }
            generation += 1
            attached[id] = generation
            return true
        }
        if stillAttached { startLoop(id) }
    }

    var attachedCount: Int {
        lock.withLock { attached.count }
    }

    private func startLoop(_ id: Int) {
        guard let gen = lock.withLock({ attached[id] }) else { return }
        Thread.detachNewThread { [weak self] in
            self?.connectLoop(id, generation: gen)
        }
    }

    private func connectLoop(_ id: Int, generation gen: Int) {
        while lock.withLock({ attached[id] == gen && !busy.contains(id) }) {
            if let fd = try? USBMux.connect(deviceID: id, port: Packet.port) {
                let accepted: Bool = lock.withLock {
                    guard attached[id] == gen, !busy.contains(id) else { return false }
                    busy.insert(id)
                    return true
                }
                let stream = USBByteStream(fd: fd)
                if accepted {
                    onConnected?(id, stream)
                } else {
                    stream.close()
                }
                return
            }
            Thread.sleep(forTimeInterval: 1)
        }
    }
}

// MARK: - Wi‑Fi

nonisolated struct DiscoveredDevice: Identifiable, Equatable, Sendable {
    /// iPad/iPhone'un kalıcı kimliği (TXT kaydından).
    let id: String
    let name: String
    let kind: DeviceKind
    let endpoint: NWEndpoint
}

nonisolated final class WiFiBrowser: @unchecked Sendable {
    /// Bulunan cihaz listesi değişti (ana kuyrukta).
    var onChange: (@Sendable ([DiscoveredDevice]) -> Void)?

    private var browser: NWBrowser?

    func start() {
        stop()
        let descriptor = NWBrowser.Descriptor.bonjourWithTXTRecord(type: Discovery.serviceType, domain: nil)
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        let newBrowser = NWBrowser(for: descriptor, using: parameters)
        newBrowser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.publish(results)
        }
        newBrowser.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                // Ağ değişmiş olabilir: biraz sonra yeniden başla.
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.start() }
            }
        }
        newBrowser.start(queue: .main)
        browser = newBrowser
    }

    func stop() {
        browser?.cancel()
        browser = nil
        onChange?([])
    }

    private func publish(_ results: Set<NWBrowser.Result>) {
        var devices: [DiscoveredDevice] = []
        for result in results {
            guard case .service(let name, _, _, _) = result.endpoint else { continue }
            var id = name
            var kind = DeviceKind.ipad
            if case .bonjour(let txt) = result.metadata {
                if let value = txt[Discovery.idKey], !value.isEmpty { id = value }
                if let value = txt[Discovery.kindKey], let parsed = DeviceKind(rawValue: value) { kind = parsed }
            }
            // Aynı cihaz birden fazla arayüzde görünebilir (Wi‑Fi + kablolu ağ); ilkini al.
            if !devices.contains(where: { $0.id == id }) {
                devices.append(DiscoveredDevice(id: id, name: name, kind: kind, endpoint: result.endpoint))
            }
        }
        devices.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        onChange?(devices)
    }
}
