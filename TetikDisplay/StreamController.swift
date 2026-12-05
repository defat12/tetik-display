//
//  StreamController.swift
//  TetikDisplay (Mac)
//
//  Uygulama açılır açılmaz iPad'i bekler. iPad takılıp Tetik Display açılınca:
//    - "İkinci ekran" modunda iPad boyutunda sanal bir monitör oluşturur,
//    - o ekranı (ya da ayna modunda ana ekranı) yakalayıp iPad'e gönderir.
//  Kablo çıkınca sanal ekranı kaldırır, pencereler Mac'e geri döner.
//

import Foundation
import Observation
import CoreGraphics
import AppKit
import ServiceManagement

enum DisplayMode: String, CaseIterable, Identifiable {
    case extend
    case mirror

    var id: String { rawValue }
    var title: String {
        switch self {
        case .extend: return "İkinci ekran"
        case .mirror: return "Ayna"
        }
    }
}

@MainActor
@Observable
final class StreamController {
    var status = "iPad bekleniyor..."
    var isStreaming = false
    var fps = 0
    var mbps = 0.0
    private(set) var launchAtLogin = false

    var mode: DisplayMode {
        didSet {
            guard mode != oldValue else { return }
            UserDefaults.standard.set(mode.rawValue, forKey: Keys.mode)
            restartSession()
        }
    }

    var useAsMainDisplay: Bool {
        didSet {
            guard useAsMainDisplay != oldValue else { return }
            UserDefaults.standard.set(useAsMainDisplay, forKey: Keys.useAsMain)
            applyMainDisplayPreference()
        }
    }

    private enum Keys {
        static let mode = "displayMode"
        static let useAsMain = "useAsMainDisplay"
        static let didSetupLogin = "didSetupLaunchAtLogin"
    }

    @ObservationIgnored private let watcher = USBMuxWatcher()
    @ObservationIgnored private let capturer = ScreenCapturer()
    @ObservationIgnored private let encoder = VideoEncoder()
    @ObservationIgnored private let link = DeviceLink()
    @ObservationIgnored private let injector = InputInjector()
    @ObservationIgnored private let keyInjector = KeyInjector()
    @ObservationIgnored private var statsTimer: Timer?
    @ObservationIgnored private var virtualDisplay: VirtualDisplay?
    @ObservationIgnored private var previousMainDisplay: CGDirectDisplayID?
    @ObservationIgnored private var deviceSize: (width: Int, height: Int)?
    @ObservationIgnored private var sessionTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        mode = DisplayMode(rawValue: defaults.string(forKey: Keys.mode) ?? "") ?? .extend
        useAsMainDisplay = defaults.bool(forKey: Keys.useAsMain)
        launchAtLogin = SMAppService.mainApp.status == .enabled

        wireUp()

        // İlk çalıştırmada "Mac açılınca başlat"ı otomatik aç.
        if !defaults.bool(forKey: Keys.didSetupLogin) {
            defaults.set(true, forKey: Keys.didSetupLogin)
            setLaunchAtLogin(true)
        }

        // Ekran kaydı izni yoksa bir kez iste.
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            status = "Ekran kaydı izni gerekli. Sistem Ayarları'nda Tetik Display'e izin ver, sonra uygulamayı yeniden aç."
        } else if !InputInjector.hasPermission(prompt: true) {
            // Dokunmatik / kalem için fareyi kontrol etme izni.
            status = "Dokunmatik için izin gerekli: Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik → Tetik Display'i aç."
        }

        // Başlat düğmesi yok: hemen iPad'i dinlemeye başla.
        watcher.start()
        startStats()
    }

    // MARK: - Bağlantılar

    private func wireUp() {
        let encoder = self.encoder
        let link = self.link
        let injector = self.injector
        let keyInjector = self.keyInjector

        // ⌘-tık / ⇧-tık için iPad klavyesindeki değiştiriciler fare olaylarına da eklensin.
        injector.modifierFlags = { keyInjector.currentModifiers }
        link.onInput = { event in
            injector.handle(event)
        }
        link.onKey = { event in
            keyInjector.handle(event)
        }

        capturer.onFrame = { sampleBuffer in
            if link.isConnected {
                encoder.encode(sampleBuffer)
            }
        }
        encoder.onOutput = { data, isKeyFrame in
            link.send(data, isKeyFrame: isKeyFrame)
        }
        link.onNeedKeyFrame = {
            encoder.requestKeyFrame()
        }
        link.onConnected = { [weak self] in
            Task { @MainActor in
                self?.status = "iPad'e bağlandı, ekran hazırlanıyor..."
            }
        }
        link.onDeviceInfo = { [weak self] width, height in
            Task { @MainActor in
                self?.beginSession(width: width, height: height)
            }
        }
        link.onDisconnected = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.endSession()
                self.status = "iPad bekleniyor... (kablo takılı ve iPad'de Tetik Display açık olmalı)"
            }
        }
        watcher.onAttached = { [weak self] deviceID in
            link.deviceAttached(deviceID)
            Task { @MainActor in
                if self?.isStreaming == false {
                    self?.status = "iPad bulundu. iPad'de Tetik Display'i aç."
                }
            }
        }
        watcher.onDetached = { deviceID in
            link.deviceDetached(deviceID)
        }
        watcher.onError = { [weak self] message in
            Task { @MainActor in
                self?.status = "USB hatası: \(message). Tekrar deneniyor..."
                try? await Task.sleep(for: .seconds(3))
                self?.watcher.start()
            }
        }
    }

    // MARK: - Oturum

    private func beginSession(width: Int, height: Int) {
        deviceSize = (width, height)
        sessionTask?.cancel()
        sessionTask = Task { [weak self] in
            await self?.runSession(width: width, height: height)
        }
    }

    private func restartSession() {
        guard let size = deviceSize, link.isConnected else { return }
        beginSession(width: size.width, height: size.height)
    }

    private func runSession(width: Int, height: Int) async {
        await teardown()
        do {
            let displayID: CGDirectDisplayID
            switch mode {
            case .extend:
                let display = try VirtualDisplay(pixelWidth: width, pixelHeight: height)
                virtualDisplay = display
                displayID = display.displayID
                try await Task.sleep(for: .milliseconds(800)) // macOS ekranı yerleştirsin
                if useAsMainDisplay { makeVirtualMain() }
            case .mirror:
                displayID = CGMainDisplayID()
            }

            try Task.checkCancellation()
            guard link.isConnected else {
                await teardown()
                return
            }

            let size = try await capturer.start(displayID: displayID)
            try encoder.configure(width: size.width, height: size.height)
            encoder.requestKeyFrame()
            injector.setTarget(displayID) // dokunuşlar bu ekrana gitsin
            keyInjector.setActive(true,
                                  repeatDelay: NSEvent.keyRepeatDelay,
                                  repeatInterval: NSEvent.keyRepeatInterval)

            isStreaming = true
            status = mode == .extend
                ? "iPad ikinci ekran olarak çalışıyor."
                : "Mac ekranı iPad'e aynalanıyor."
        } catch is CancellationError {
            // Yeni oturum başladı, sorun yok.
        } catch {
            isStreaming = false
            status = "Hata: \(error.localizedDescription)"
            await teardown()
        }
    }

    private func endSession() {
        sessionTask?.cancel()
        sessionTask = nil
        deviceSize = nil
        isStreaming = false
        Task { await teardown() }
    }

    private func teardown() async {
        injector.setTarget(nil)
        keyInjector.setActive(false) // basılı kalan tuşları bırak
        encoder.invalidate()
        await capturer.stop()
        if virtualDisplay != nil {
            restorePreviousMain()
            virtualDisplay = nil // sanal ekran kaybolur, pencereler Mac'e döner
        }
    }

    // MARK: - Ana ekran

    private func makeVirtualMain() {
        guard let virtualDisplay else { return }
        let currentMain = CGMainDisplayID()
        if currentMain != virtualDisplay.displayID {
            previousMainDisplay = currentMain
        }
        DisplayArranger.makeMain(virtualDisplay.displayID)
    }

    private func restorePreviousMain() {
        guard let virtualDisplay,
              let previous = previousMainDisplay,
              CGMainDisplayID() == virtualDisplay.displayID,
              DisplayArranger.isOnline(previous) else { return }
        DisplayArranger.makeMain(previous)
    }

    private func applyMainDisplayPreference() {
        guard virtualDisplay != nil else { return }
        if useAsMainDisplay {
            makeVirtualMain()
        } else {
            restorePreviousMain()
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
            status = "Açılışta başlatma ayarlanamadı: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - İstatistik

    private func startStats() {
        statsTimer?.invalidate()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let stats = self.encoder.takeStats()
                self.fps = stats.frames
                self.mbps = Double(stats.bytes) * 8 / 1_000_000
            }
        }
    }
}
