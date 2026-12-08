//
//  StreamController.swift
//  TetikDisplay (Mac)
//
//  Uygulama açılır açılmaz cihazları bekler:
//    - USB ile takılan her iPad/iPhone'a bağlanır (kablo her zaman önceliklidir),
//    - aynı Wi‑Fi ağındaki, daha önce izin verilmiş cihazlara kablosuz bağlanır,
//    - her bağlı cihaz için ayrı bir DisplaySession (ayrı ekran) çalıştırır.
//

import Foundation
import Observation
import CoreGraphics
import AppKit
import ServiceManagement
import TetikProtocol

@MainActor
@Observable
final class StreamController {
    let settings = StreamSettings()
    private(set) var sessions: [DisplaySession] = []
    /// Wi‑Fi'de bulunan ama henüz bağlı olmayan cihazlar.
    private(set) var discovered: [DiscoveredDevice] = []
    private(set) var usbAttachedCount = 0
    /// İzin eksikse kullanıcıya gösterilecek uyarı.
    private(set) var permissionWarning: String?
    private(set) var usbError: String?
    private(set) var launchAtLogin = false

    var isStreaming: Bool { sessions.contains { $0.isStreaming } }

    /// Menü çubuğunda gösterilecek tek satırlık durum.
    var status: String {
        if let permissionWarning { return permissionWarning }
        let streaming = sessions.filter(\.isStreaming).count
        if streaming == 1 { return "1 cihaz bağlı" }
        if streaming > 1 { return "\(streaming) cihaz bağlı" }
        if !sessions.isEmpty { return "Cihaz bağlanıyor..." }
        if let usbError { return "USB hatası: \(usbError). Tekrar deneniyor..." }
        if usbAttachedCount > 0 { return "Cihaz takılı. iPad/iPhone'da Tetik Display'i aç." }
        return settings.wifiEnabled
            ? "iPad/iPhone bekleniyor (USB-C kablo ya da aynı Wi‑Fi)"
            : "iPad/iPhone bekleniyor (USB-C kablo)"
    }

    /// Wi‑Fi'de görünen ama henüz izin verilmemiş cihazlar.
    var untrustedDevices: [DiscoveredDevice] {
        discovered.filter { !settings.trustedDeviceIDs.contains($0.id) && !isConnected($0.id) }
    }

    private enum Keys {
        static let didSetupLogin = "didSetupLaunchAtLogin"
    }

    @ObservationIgnored private let watcher = USBMuxWatcher()
    @ObservationIgnored private let usb = USBConnector()
    @ObservationIgnored private let wifi = WiFiBrowser()
    @ObservationIgnored private var wifiConnecting = Set<String>()
    @ObservationIgnored private var wifiRetryAfter: [String: Date] = [:]
    @ObservationIgnored private var timer: Timer?

    init() {
        let defaults = UserDefaults.standard
        launchAtLogin = SMAppService.mainApp.status == .enabled

        wireUp()

        // İlk çalıştırmada "Mac açılınca başlat"ı otomatik aç.
        if !defaults.bool(forKey: Keys.didSetupLogin) {
            defaults.set(true, forKey: Keys.didSetupLogin)
            setLaunchAtLogin(true)
        }

        checkPermissions(prompt: true)

        // Başlat düğmesi yok: hemen cihazları dinlemeye başla.
        watcher.start()
        if settings.wifiEnabled { wifi.start() }

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    // MARK: - Kullanıcı eylemleri

    /// Wi‑Fi'de bulunan cihaza izin ver ve bağlan. Sonraki seferlerde kendiliğinden bağlanır.
    func connect(_ device: DiscoveredDevice) {
        settings.trust(device.id)
        wifiRetryAfter[device.id] = nil
        evaluateWiFi()
    }

    /// Cihazı unut: Wi‑Fi'de artık kendiliğinden bağlanma, bağlıysa kes.
    func forget(_ session: DisplaySession) {
        if let id = session.hello?.id { settings.forget(id) }
        if session.transport == .wifi { session.disconnect() }
    }

    func disconnect(_ session: DisplaySession) {
        // Wi‑Fi'de hemen yeniden bağlanmasın diye bir süre bekle.
        if let id = session.hello?.id { wifiRetryAfter[id] = Date().addingTimeInterval(60) }
        session.disconnect()
    }

    func isConnected(_ deviceID: String) -> Bool {
        sessions.contains { $0.hello?.id == deviceID }
    }

    // MARK: - Bağlantılar

    private func wireUp() {
        let usb = self.usb

        settings.onChange = { [weak self] key in
            self?.settingChanged(key)
        }

        watcher.onAttached = { [weak self] deviceID in
            usb.deviceAttached(deviceID)
            Task { @MainActor in self?.usbError = nil }
        }
        watcher.onDetached = { deviceID in
            usb.deviceDetached(deviceID)
        }
        watcher.onError = { [weak self] message in
            Task { @MainActor in
                self?.usbError = message
                try? await Task.sleep(for: .seconds(3))
                self?.watcher.start()
            }
        }
        usb.onAttachedCountChanged = { [weak self] count in
            Task { @MainActor in self?.usbAttachedCount = count }
        }
        usb.onConnected = { [weak self] usbID, stream in
            Task { @MainActor in
                guard let self else {
                    stream.close()
                    return
                }
                self.addSession(stream: stream, usbID: usbID)
            }
        }
        wifi.onChange = { [weak self] devices in
            Task { @MainActor in
                self?.discovered = devices
                self?.evaluateWiFi()
            }
        }
    }

    private func addSession(stream: ByteStream, usbID: Int?) {
        let session = DisplaySession(link: DeviceLink(stream: stream), settings: settings, usbID: usbID)
        session.onIdentified = { [weak self] session in
            self?.identified(session)
        }
        session.onEnded = { [weak self] session in
            self?.removeSession(session)
        }
        sessions.append(session)
        updatePrimary()
        session.start()
    }

    /// Aynı cihaz hem USB hem Wi‑Fi ile bağlıysa kablolu olanı tut.
    private func identified(_ session: DisplaySession) {
        guard let deviceID = session.hello?.id else { return }
        let duplicates = sessions.filter { $0 !== session && $0.hello?.id == deviceID }
        for other in duplicates {
            if session.transport == .usb || other.transport == .wifi {
                other.disconnect()
            } else {
                session.disconnect()
                return
            }
        }
        wifiConnecting.remove(deviceID)
    }

    private func removeSession(_ session: DisplaySession) {
        sessions.removeAll { $0 === session }
        updatePrimary()
        if let usbID = session.usbID {
            usb.sessionEnded(usbID)
        }
        if session.transport == .wifi, let id = session.hello?.id, wifiRetryAfter[id] == nil {
            // Ağ kısa süre gittiyse birkaç saniye sonra tekrar dene.
            wifiRetryAfter[id] = Date().addingTimeInterval(3)
        }
    }

    private func updatePrimary() {
        let primary = sessions.first
        for session in sessions {
            session.isPrimary = session === primary
        }
    }

    // MARK: - Wi‑Fi

    /// İzinli ve bağlı olmayan Wi‑Fi cihazlarına bağlan.
    private func evaluateWiFi() {
        guard settings.wifiEnabled else { return }
        let now = Date()
        for device in discovered {
            guard settings.trustedDeviceIDs.contains(device.id),
                  !isConnected(device.id),
                  !wifiConnecting.contains(device.id),
                  (wifiRetryAfter[device.id] ?? .distantPast) <= now else { continue }
            wifiConnecting.insert(device.id)
            let endpoint = device.endpoint
            let deviceID = device.id
            Thread.detachNewThread { [weak self] in
                let stream = try? NetworkByteStream.connect(to: endpoint)
                Task { @MainActor in
                    guard let self else {
                        stream?.close()
                        return
                    }
                    guard let stream, self.settings.wifiEnabled, !self.isConnected(deviceID) else {
                        stream?.close()
                        self.wifiConnecting.remove(deviceID)
                        self.wifiRetryAfter[deviceID] = Date().addingTimeInterval(5)
                        return
                    }
                    self.addSession(stream: stream, usbID: nil)
                    // Cihaz kendini tanıtınca `identified` bu kaydı siler; tanıtmazsa bir süre sonra.
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(10))
                        self.wifiConnecting.remove(deviceID)
                    }
                }
            }
        }
    }

    // MARK: - Ayarlar

    private func settingChanged(_ key: String) {
        switch key {
        case StreamSettings.Keys.useAsMain:
            for session in sessions {
                session.applyMainDisplayPreference(settings.useAsMainDisplay)
            }
        case StreamSettings.Keys.wifi:
            if settings.wifiEnabled {
                wifi.start()
            } else {
                wifi.stop()
                for session in sessions where session.transport == .wifi {
                    session.disconnect()
                }
            }
        case StreamSettings.Keys.adaptive, StreamSettings.Keys.trusted:
            break
        default:
            // Görüntüyü etkileyen ayar: yayınları yeni ayarlarla baştan kur.
            for session in sessions {
                session.restart()
            }
        }
    }

    // MARK: - İzinler

    private func checkPermissions(prompt: Bool) {
        if !CGPreflightScreenCaptureAccess() {
            if prompt { CGRequestScreenCaptureAccess() }
            permissionWarning = "Ekran kaydı izni gerekli. Sistem Ayarları'nda Tetik Display'e izin ver, sonra uygulamayı yeniden aç."
        } else if !InputInjector.hasPermission(prompt: prompt) {
            // Dokunmatik / kalem / klavye için fareyi kontrol etme izni.
            permissionWarning = "Dokunmatik için izin gerekli: Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik → Tetik Display'i aç."
        } else {
            permissionWarning = nil
        }
    }

    // MARK: - Mac açılınca başlat

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            print("Açılışta başlatma ayarlanamadı: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Saniyelik iş

    private func tick() {
        for session in sessions {
            session.tick()
        }
        evaluateWiFi()
        // Kullanıcı izni sonradan verdiyse uyarıyı kaldır (soru tekrar sorulmaz).
        if permissionWarning != nil { checkPermissions(prompt: false) }
    }
}
