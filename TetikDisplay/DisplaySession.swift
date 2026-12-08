//
//  DisplaySession.swift
//  TetikDisplay (Mac)
//
//  Bağlı tek bir iPad/iPhone'un yayını: sanal ekran, yakalama, kodlama,
//  dokunma / kalem / klavye girişi ve istatistikler. Birden fazla cihaz
//  bağlıysa her biri için ayrı bir DisplaySession çalışır.
//

import Foundation
import Observation
import CoreGraphics
import AppKit
import TetikProtocol

@MainActor
@Observable
final class DisplaySession: Identifiable {
    let id = UUID()
    /// USB ile bağlıysa usbmuxd cihaz numarası.
    let usbID: Int?

    private(set) var hello: DeviceHello?
    private(set) var status = "Cihaz bilgisi bekleniyor..."
    private(set) var isStreaming = false
    private(set) var parameters: StreamParameters?
    private(set) var streamSize: (width: Int, height: Int)?
    private(set) var fps = 0
    private(set) var mbps = 0.0
    private(set) var latencyMs: Int?
    /// Uyarlanabilir kalite şu an hedefin altında mı?
    private(set) var isThrottled = false

    var transport: TransportKind { link.kind }
    var displayName: String { hello?.name ?? (transport == .usb ? "USB cihazı" : "Wi‑Fi cihazı") }
    var symbol: String {
        switch hello?.kind {
        case .iphone: return "iphone"
        default: return "ipad.landscape"
        }
    }

    /// Ana ekran yapılabilecek ilk cihaz mı? (StreamController belirler)
    var isPrimary = false

    /// Cihaz kendini tanıttı (ilk kez ya da bilgisi değişti).
    @ObservationIgnored var onIdentified: ((DisplaySession) -> Void)?
    /// Bağlantı koptu; oturum bitti.
    @ObservationIgnored var onEnded: ((DisplaySession) -> Void)?

    @ObservationIgnored let link: DeviceLink
    @ObservationIgnored private let settings: StreamSettings
    @ObservationIgnored private let capturer = ScreenCapturer()
    @ObservationIgnored private let encoder = VideoEncoder()
    @ObservationIgnored private let injector = InputInjector()
    @ObservationIgnored private let keyInjector = KeyInjector()
    @ObservationIgnored private var virtualDisplay: VirtualDisplay?
    @ObservationIgnored private var previousMainDisplay: CGDirectDisplayID?
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var currentBitRate = 0
    @ObservationIgnored private var ended = false

    init(link: DeviceLink, settings: StreamSettings, usbID: Int?) {
        self.link = link
        self.settings = settings
        self.usbID = usbID
        wireUp()
    }

    /// Bağlantıyı okumaya başlar; cihaz kendini tanıtınca yayın başlar.
    func start() {
        link.start()
    }

    /// Ayarlar değişti: yayını yeni ayarlarla baştan kur.
    func restart() {
        guard let hello, !ended else { return }
        beginStream(hello)
    }

    /// Bağlantıyı kapatır (ör. aynı cihaz USB ile de bağlandıysa Wi‑Fi'yi).
    func disconnect() {
        link.close()
    }

    // MARK: - Bağlantılar

    private func wireUp() {
        let encoder = self.encoder
        let link = self.link
        let injector = self.injector
        let keyInjector = self.keyInjector

        // ⌘-tık / ⇧-tık için cihaz klavyesindeki değiştiriciler fare olaylarına da eklensin.
        injector.modifierFlags = { keyInjector.currentModifiers }
        link.onInput = { event in injector.handle(event) }
        link.onKey = { event in keyInjector.handle(event) }
        link.onNeedKeyFrame = { encoder.requestKeyFrame() }

        capturer.onFrame = { sampleBuffer in
            if link.isConnected {
                encoder.encode(sampleBuffer)
            }
        }
        encoder.onOutput = { data, isKeyFrame in
            link.send(data, isKeyFrame: isKeyFrame)
        }
        link.onHello = { [weak self] hello in
            Task { @MainActor in self?.receive(hello) }
        }
        link.onDisconnected = { [weak self] in
            Task { @MainActor in self?.finish() }
        }
    }

    private func receive(_ newHello: DeviceHello) {
        guard !ended else { return }
        let old = hello
        hello = newHello
        onIdentified?(self)
        guard !ended else { return } // onIdentified bu oturumu kapatmış olabilir
        if old == nil || newHello.needsNewStream(comparedTo: old!) {
            beginStream(newHello)
        }
    }

    // MARK: - Yayın

    private func beginStream(_ hello: DeviceHello) {
        let params = settings.parameters(for: hello, transport: transport)
        streamTask?.cancel()
        streamTask = Task { [weak self] in
            await self?.runStream(hello: hello, params: params)
        }
    }

    private func runStream(hello: DeviceHello, params: StreamParameters) async {
        isStreaming = false
        status = "Ekran hazırlanıyor..."
        await teardown()
        do {
            let displayID: CGDirectDisplayID
            switch params.mode {
            case .extend:
                let display = try VirtualDisplay(
                    pixelWidth: hello.pixelWidth,
                    pixelHeight: hello.pixelHeight,
                    scale: params.scale,
                    refreshRate: params.fps,
                    name: "Tetik Display (\(hello.name))",
                    ppi: hello.kind.approximatePPI,
                    serial: VirtualDisplay.serial(for: hello.id)
                )
                virtualDisplay = display
                displayID = display.displayID
                try await Task.sleep(for: .milliseconds(800)) // macOS ekranı yerleştirsin
                DisplayArranger.place(display.displayID, params.placement)
                if isPrimary && settings.useAsMainDisplay { makeVirtualMain() }
            case .mirror:
                displayID = CGMainDisplayID()
            }

            try Task.checkCancellation()
            guard link.isConnected else {
                await teardown()
                return
            }

            let size = try await capturer.start(
                displayID: displayID,
                fitting: (hello.pixelWidth, hello.pixelHeight),
                fps: params.fps
            )
            try Task.checkCancellation()
            try encoder.configure(width: size.width, height: size.height,
                                  codec: params.codec, fps: params.fps, bitRate: params.bitRate)
            currentBitRate = params.bitRate
            isThrottled = false

            if hello.protocolVersion >= 2 {
                let info = StreamInfo(codec: params.codec, width: size.width, height: size.height,
                                      fps: params.fps, bitRate: params.bitRate, mode: params.mode.rawValue)
                if let packet = Packet.makeJSON(type: Packet.streamInfo, info) {
                    link.sendControl(packet)
                }
            }
            encoder.requestKeyFrame()
            injector.setTarget(displayID) // dokunuşlar bu ekrana gitsin
            keyInjector.setActive(true,
                                  repeatDelay: NSEvent.keyRepeatDelay,
                                  repeatInterval: NSEvent.keyRepeatInterval)

            parameters = params
            streamSize = size
            isStreaming = true
            status = params.mode == .extend ? "İkinci ekran olarak çalışıyor" : "Mac ekranını aynalıyor"
        } catch is CancellationError {
            // Yeni yayın başladı, sorun yok.
        } catch {
            isStreaming = false
            status = "Hata: \(error.localizedDescription)"
            await teardown()
        }
    }

    private func finish() {
        guard !ended else { return }
        ended = true
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
        status = "Bağlantı koptu"
        Task {
            await teardown()
            onEnded?(self)
        }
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

    func applyMainDisplayPreference(_ wantsMain: Bool) {
        guard virtualDisplay != nil else { return }
        if wantsMain && isPrimary {
            makeVirtualMain()
        } else {
            restorePreviousMain()
        }
    }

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

    // MARK: - Saniyelik iş: istatistik, gecikme, uyarlanabilir kalite

    func tick() {
        let encoded = encoder.takeStats()
        fps = encoded.frames
        mbps = Double(encoded.bytes) * 8 / 1_000_000

        let linkStats = link.takeStats()
        if let rtt = linkStats.roundTrip {
            latencyMs = Int((rtt * 1000).rounded())
        }
        link.sendPing()

        guard isStreaming, let target = parameters?.bitRate, currentBitRate > 0 else { return }
        var next = currentBitRate
        if !settings.adaptiveBitRate {
            next = target
        } else if linkStats.dropped > 2 {
            // Bağlantı yetişemiyor: kaliteyi düşür ki görüntü takılmasın.
            next = max(target / 5, Int(Double(currentBitRate) * 0.7))
        } else if linkStats.dropped == 0 {
            next = min(target, Int(Double(currentBitRate) * 1.08))
        }
        if abs(next - currentBitRate) > currentBitRate / 30 || (next == target && currentBitRate != target) {
            currentBitRate = next
            encoder.setBitRate(next)
        }
        isThrottled = currentBitRate < target * 9 / 10
    }
}
