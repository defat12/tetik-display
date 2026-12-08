//
//  ReceiverModel.swift
//  TetikDisplayPad (iPad / iPhone)
//
//  Bağlantının durumu, cihaz bilgisi (Mac'e gönderilen), istatistikler,
//  kısayollar ve basılı tutulan değiştirici tuşlar.
//

import Foundation
import Observation
import UIKit
import VideoToolbox
import CoreMedia
import TetikProtocol

@MainActor
@Observable
final class ReceiverModel {
    private(set) var link: LinkKind?
    private(set) var hasVideo = false
    private(set) var streamInfo: StreamInfo?
    private(set) var fps = 0
    private(set) var mbps = 0.0
    private(set) var latencyMs: Int?
    /// Kısayol çubuğunda basılı tutulan değiştiriciler (⌘-tık vb.).
    private(set) var heldModifiers = Set<ModifierKey>()

    var status: String {
        if link != nil { return "Mac'e bağlandı, görüntü bekleniyor..." }
        return isPhone
            ? "iPhone'u Mac'e kabloyla bağla ya da aynı Wi‑Fi ağına gir. Mac'te Tetik Display çalışıyorsa görüntü kendiliğinden gelecek."
            : "iPad'i Mac'e USB-C kabloyla bağla ya da aynı Wi‑Fi ağına gir. Mac'te Tetik Display çalışıyorsa görüntü kendiliğinden gelecek."
    }

    var deviceName: String { UIDevice.current.name }
    let isPhone = UIDevice.current.userInterfaceIdiom == .phone

    @ObservationIgnored let renderer = VideoRenderer()
    @ObservationIgnored private let audioPlayer = AudioPlayer()
    @ObservationIgnored let settings = AppSettings.shared
    @ObservationIgnored private let receiver = StreamReceiver()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var pixelSize: CGSize
    @ObservationIgnored private var helloTask: Task<Void, Never>?
    @ObservationIgnored private var statsTimer: Timer?

    init() {
        // Yerleşim gelene kadar: ekranın yatay piksel boyutu.
        let native = UIScreen.main.nativeBounds.size
        pixelSize = CGSize(width: max(native.width, native.height), height: min(native.width, native.height))
    }

    // MARK: - Başlatma

    func start() {
        guard !started else { return }
        started = true

        UIDevice.current.isBatteryMonitoringEnabled = true
        let renderer = self.renderer

        receiver.onParameterSets = { sets, codec in
            renderer.updateFormat(parameterSets: sets, codec: codec)
        }
        receiver.onVideoFrame = { frame in
            renderer.enqueue(frame)
        }
        let audioPlayer = self.audioPlayer
        receiver.onAudio = { sampleRate, channels, pcm in
            audioPlayer.enqueue(sampleRate: sampleRate, channels: channels, pcm: pcm)
        }
        receiver.onStreamInfo = { [weak self] info in
            Task { @MainActor in self?.streamInfo = info }
        }
        receiver.onConnectionChanged = { [weak self] link in
            if link != nil { renderer.reset() } else { audioPlayer.stop() }
            Task { @MainActor in
                guard let self else { return }
                self.link = link
                if link == nil {
                    self.hasVideo = false
                    self.streamInfo = nil
                    self.latencyMs = nil
                    self.heldModifiers.removeAll() // Mac tarafı oturum bitince tuşları bırakır
                }
                self.updateIdleTimer()
            }
        }
        renderer.onFirstFrame = { [weak self] in
            Task { @MainActor in
                self?.hasVideo = true
                self?.updateIdleTimer()
            }
        }

        let center = NotificationCenter.default
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange,
                     UIDevice.batteryLevelDidChangeNotification,
                     UIDevice.batteryStateDidChangeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.sendHello() }
            }
        }

        receiver.update(hello: makeHello())
        receiver.start(advertise: settings.wifiVisible)
        updateIdleTimer()

        statsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollStats() }
        }
    }

    // MARK: - Cihaz bilgisi

    /// Görüntü alanının piksel boyutu değişti (döndürme / kısayol çubuğu).
    /// Mac sanal ekranı bu boyutta kurar; art arda değişimleri biraz bekleyip tek seferde gönder.
    func pixelSizeChanged(_ size: CGSize) {
        guard size != pixelSize else { return }
        pixelSize = size
        helloTask?.cancel()
        helloTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.sendHello()
        }
    }

    private func sendHello() {
        receiver.update(hello: makeHello())
    }

    private func makeHello() -> DeviceHello {
        let device = UIDevice.current
        let battery = device.batteryLevel
        // Kodlayıcılar çift sayı ister.
        var width = Int(pixelSize.width)
        var height = Int(pixelSize.height)
        width -= width % 2
        height -= height % 2
        return DeviceHello(
            id: Self.deviceID,
            name: device.name,
            kind: isPhone ? .iphone : .ipad,
            pixelWidth: width,
            pixelHeight: height,
            maxFPS: UIScreen.main.maximumFramesPerSecond,
            supportsHEVC: VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC),
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            batteryLevel: battery >= 0 ? battery : nil,
            isCharging: device.batteryState == .charging || device.batteryState == .full,
            wantsAudio: settings.playAudio
        )
    }

    /// Uygulama silinip yüklenene kadar sabit kalan kimlik (Mac izinleri buna bağlı).
    private static var deviceID: String {
        let key = "deviceID"
        if let saved = UserDefaults.standard.string(forKey: key) { return saved }
        let new = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        UserDefaults.standard.set(new, forKey: key)
        return new
    }

    // MARK: - Giriş

    func sendInput(_ packet: Data) {
        guard hasVideo else { return }
        receiver.send(packet)
    }

    func perform(_ shortcut: Shortcut) {
        guard hasVideo else { return }
        for packet in shortcut.combo.packets() {
            receiver.send(packet)
        }
    }

    func handlePencil(_ gesture: PencilGesture) {
        let shortcut = gesture == .doubleTap ? settings.pencilDoubleTap : settings.pencilSqueeze
        if let shortcut { perform(shortcut) }
    }

    /// Değiştiriciyi basılı tut / bırak (ör. ⌘'yi tutup parmakla tıklayınca ⌘-tık).
    func toggle(_ modifier: ModifierKey) {
        guard hasVideo else { return }
        let isDown = !heldModifiers.contains(modifier)
        if isDown { heldModifiers.insert(modifier) } else { heldModifiers.remove(modifier) }
        receiver.send(Packet.makeKey(usage: modifier.usage, isDown: isDown))
    }

    /// "Sesi bu cihazda çal" değişti: Mac'e bildir.
    func audioSettingChanged() {
        if !settings.playAudio { audioPlayer.stop() }
        sendHello()
    }

    func setWiFiVisible(_ visible: Bool) {
        receiver.setAdvertising(visible)
    }

    // MARK: - Diğer

    func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = hasVideo || settings.keepAwake
    }

    private func pollStats() {
        receiver.takeStats { [weak self] frames, bytes, roundTrip in
            Task { @MainActor in
                guard let self else { return }
                self.fps = frames
                self.mbps = Double(bytes) * 8 / 1_000_000
                if let roundTrip { self.latencyMs = Int((roundTrip * 1000).rounded()) }
            }
        }
    }
}
