//
//  ContentView.swift
//  TetikDisplayPad (iPad / iPhone)
//
//  Ana ekran: Mac görüntüsü, isteğe bağlı kısayol çubuğu ve bilgi rozeti.
//  Görüntü yokken bağlanma yönergeleri ve ayarlar düğmesi gösterilir.
//

import SwiftUI
import TetikProtocol

struct ContentView: View {
    @State private var model = ReceiverModel()
    @State private var showSettings = false
    private let settings = AppSettings.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            HStack(spacing: 0) {
                if model.hasVideo && settings.sidebar == .left {
                    ShortcutBar(model: model, showSettings: $showSettings)
                }

                VideoLayerView(model: model,
                               touchMode: settings.touchMode,
                               trackpadSpeed: settings.trackpadSpeed) {
                    showSettings = true
                }

                if model.hasVideo && settings.sidebar == .right {
                    ShortcutBar(model: model, showSettings: $showSettings)
                }
            }
            .modifier(FullScreenOnPad(isPhone: model.isPhone))

            if !model.hasVideo {
                WaitingView(model: model, showSettings: $showSettings)
            }

            if model.hasVideo && settings.showStats {
                StatsBadge(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all) // kenar kaydırmaları önce uygulamaya gelsin
        .sheet(isPresented: $showSettings) {
            SettingsView(model: model)
        }
        .onAppear {
            model.start()
        }
    }
}

/// iPad'de görüntü tüm ekranı kaplar; iPhone'da çentik / Dynamic Island'ın altına girmesin.
private struct FullScreenOnPad: ViewModifier {
    let isPhone: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isPhone {
            content
        } else {
            content.ignoresSafeArea()
        }
    }
}

// MARK: - Bekleme ekranı

private struct WaitingView: View {
    let model: ReceiverModel
    @Binding var showSettings: Bool

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.06, blue: 0.21), .black],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: model.isPhone ? 88 : 120, height: model.isPhone ? 88 : 120)
                    .clipShape(RoundedRectangle(cornerRadius: model.isPhone ? 20 : 27, style: .continuous))
                    .shadow(color: .pink.opacity(0.35), radius: 24, y: 8)

                Text("Tetik Display")
                    .font(model.isPhone ? .title.bold() : .largeTitle.bold())

                if model.link != nil {
                    ProgressView()
                        .tint(.white)
                }

                Text(model.status)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: 460)

                HStack(spacing: 22) {
                    Label("Kablo", systemImage: "cable.connector")
                    if AppSettings.shared.wifiVisible {
                        Label("Wi‑Fi: \(model.deviceName)", systemImage: "wifi")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.55))

                Button {
                    showSettings = true
                } label: {
                    Label("Ayarlar", systemImage: "gearshape")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .padding(.top, 6)
            }
            .foregroundStyle(.white)
            .padding(32)
        }
    }
}

// MARK: - Bilgi rozeti

private struct StatsBadge: View {
    let model: ReceiverModel

    var body: some View {
        HStack(spacing: 8) {
            if let link = model.link {
                Label(link.title, systemImage: link == .usb ? "cable.connector" : "wifi")
            }
            Text("\(model.fps) fps")
            Text(String(format: "%.1f Mbit/s", model.mbps))
            if let latency = model.latencyMs {
                Text("\(latency) ms")
            }
            if let info = model.streamInfo {
                Text("\(info.width)×\(info.height) \(info.codec == .hevc ? "HEVC" : "H.264")")
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.black.opacity(0.55), in: Capsule())
    }
}

// MARK: - Kısayol çubuğu

private struct ShortcutBar: View {
    let model: ReceiverModel
    @Binding var showSettings: Bool
    private let settings = AppSettings.shared

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 6) {
                ForEach(ModifierKey.allCases) { modifier in
                    let held = model.heldModifiers.contains(modifier)
                    barButton(symbol: modifier.symbol, highlighted: held) {
                        model.toggle(modifier)
                    }
                }

                Divider().overlay(.white.opacity(0.2)).padding(.vertical, 4)

                ForEach(settings.sidebarShortcuts) { shortcut in
                    barButton(symbol: shortcut.symbol, highlighted: false) {
                        model.perform(shortcut)
                    }
                    .accessibilityLabel(shortcut.title)
                }

                Divider().overlay(.white.opacity(0.2)).padding(.vertical, 4)

                barButton(symbol: "gearshape", highlighted: false) {
                    showSettings = true
                }
                .accessibilityLabel("Ayarlar")
            }
            .padding(.vertical, 10)
        }
        .frame(width: model.isPhone ? 44 : 56)
        .background(Color(white: 0.09))
    }

    private func barButton(symbol: String, highlighted: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: model.isPhone ? 16 : 19, weight: .medium))
                .frame(width: model.isPhone ? 36 : 44, height: model.isPhone ? 34 : 40)
                .foregroundStyle(highlighted ? Color.black : Color.white)
                .background(highlighted ? Color.orange : Color.white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Görüntü

/// Görüntüyü gösterir ve dokunuşları yakalar.
struct VideoLayerView: UIViewRepresentable {
    let model: ReceiverModel
    let touchMode: TouchMode
    let trackpadSpeed: Double
    let onMenu: () -> Void

    func makeUIView(context: Context) -> TouchVideoView {
        let view = TouchVideoView()
        view.backgroundColor = .black
        model.renderer.attach(view.displayLayer)
        let renderer = model.renderer
        view.videoSize = { renderer.currentVideoSize }
        configure(view)
        return view
    }

    func updateUIView(_ uiView: TouchVideoView, context: Context) {
        configure(uiView)
    }

    private func configure(_ view: TouchVideoView) {
        let model = self.model
        view.onInput = { packet in model.sendInput(packet) }
        view.onPixelSizeChange = { size in model.pixelSizeChanged(size) }
        view.onPencilGesture = { gesture in model.handlePencil(gesture) }
        view.onMenuGesture = onMenu
        view.touchMode = touchMode
        view.trackpadSpeed = trackpadSpeed
    }
}
