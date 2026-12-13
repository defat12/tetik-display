//
//  ContentView.swift
//  TetikDisplay (Mac)
//
//  Menü çubuğundaki simgeye tıklayınca açılan panel: bağlı cihazlar,
//  Wi‑Fi'de bulunanlar ve görüntü ayarları.
//

import SwiftUI
import AppKit
import TetikProtocol

struct ContentView: View {
    @Bindable var controller: StreamController
    @State private var showAdvanced = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if !controller.sessions.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(controller.sessions) { session in
                        SessionRow(session: session, controller: controller)
                    }
                }
            }

            if !controller.untrustedDevices.isEmpty {
                Divider()
                Text("Wi‑Fi'de bulunan cihazlar")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(controller.untrustedDevices) { device in
                    HStack {
                        Image(systemName: device.kind == .iphone ? "iphone" : "ipad.landscape")
                            .frame(width: 22)
                        Text(device.name)
                            .lineLimit(1)
                        Spacer()
                        Button("Bağlan") { controller.connect(device) }
                            .controlSize(.small)
                    }
                }
            }

            Divider()
            settingsSection

            Divider()
            HStack {
                Button("Ekran Ayarları…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                Spacer()
                Button("Çıkış") {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .padding(16)
        .frame(width: 360)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Tetik Display")
                    .font(.headline)
                Text(controller.status)
                    .font(.callout)
                    .foregroundStyle(controller.permissionWarning == nil ? .secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var settingsSection: some View {
        let settings = controller.settings
        @Bindable var bindable = settings

        Picker("Mod", selection: $bindable.mode) {
            ForEach(DisplayMode.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()

        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text("Konum").foregroundStyle(.secondary)
                Picker("Konum", selection: $bindable.placement) {
                    ForEach(DisplayPlacement.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .disabled(settings.mode != .extend)
            }
            GridRow {
                Text("Çözünürlük").foregroundStyle(.secondary)
                Picker("Çözünürlük", selection: $bindable.scale) {
                    ForEach(ResolutionScale.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .disabled(settings.mode != .extend)
            }
            GridRow {
                Text("Kare hızı").foregroundStyle(.secondary)
                Picker("Kare hızı", selection: $bindable.frameRate) {
                    ForEach(FrameRateSetting.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            GridRow {
                Text("Kalite").foregroundStyle(.secondary)
                Picker("Kalite", selection: $bindable.quality) {
                    ForEach(QualityPreset.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }

        Toggle("iPad/iPhone'u ana ekran yap", isOn: $bindable.useAsMainDisplay)
            .disabled(settings.mode != .extend)
        Toggle("Wi‑Fi ile kablosuz bağlan", isOn: $bindable.wifiEnabled)
        Toggle("Sesi iPad/iPhone'dan çal", isOn: $bindable.audioEnabled)
        if settings.audioEnabled {
            audioStatus
        }
        Toggle("Mac açılınca otomatik başlat", isOn: Binding(
            get: { controller.launchAtLogin },
            set: { controller.setLaunchAtLogin($0) }
        ))
        if controller.launchAtLogin {
            loginStatus
        }

        DisclosureGroup("Gelişmiş", isExpanded: $showAdvanced) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Kodlama", selection: $bindable.codec) {
                    ForEach(CodecSetting.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Bağlantı yavaşlayınca kaliteyi otomatik düşür", isOn: $bindable.adaptiveBitRate)
                Toggle("Bağlanınca ses çıkışını Tetik Display yap", isOn: $bindable.autoSwitchOutput)
                Text("120 FPS sadece ProMotion ekranlı iPad/iPhone'larda kullanılır. Cihaz düşük güç modundaysa 30 FPS'e inilir.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)
        }
    }
}

extension ContentView {
    /// "Mac açılınca başlat" gerçekten çalışacak mı? Çalışmayacaksa nedenini ve çaresini göster.
    @ViewBuilder
    var loginStatus: some View {
        if !controller.isInApplications {
            HStack(alignment: .top) {
                Text(controller.moveError ?? "Uygulama Uygulamalar klasöründe değil, Mac açılınca bulunamayabilir.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Uygulamalar'a taşı") { controller.moveToApplications() }
                    .controlSize(.small)
            }
        } else {
            switch controller.loginItemState {
            case .enabled:
                EmptyView()
            case .requiresApproval:
                HStack(alignment: .top) {
                    Text("macOS izin bekliyor: Giriş Öğeleri'nde Tetik Display'i aç.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Aç") { controller.openLoginItemsSettings() }
                        .controlSize(.small)
                }
            case .off:
                Text("Açılışta başlatma kaydedilemedi, anahtarı kapatıp yeniden aç.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            case .failed(let message):
                Text("Açılışta başlatma kurulamadı: \(message)")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Ses sürücüsü kurulu mu, ses nereye gidiyor?
    @ViewBuilder
    var audioStatus: some View {
        if !controller.audioDriverInstalled {
            HStack {
                Text("Ses için sürücü gerekli (bir kez, yönetici şifresiyle).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Kur") { controller.installAudioDriver() }
                    .controlSize(.small)
            }
        } else if let error = controller.audioError {
            Text(error)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        } else if let target = controller.audioTarget {
            Label("Ses: \(target.displayName) (çıkış: Tetik Display)", systemImage: "speaker.wave.2.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Text("Ses çıkışı olarak \"Tetik Display\"i seçince ses bağlı cihazdan çalar.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Bağlı bir cihazın satırı.
private struct SessionRow: View {
    let session: DisplaySession
    let controller: StreamController

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: session.symbol)
                .font(.system(size: 22))
                .foregroundStyle(session.isStreaming ? Color.green : Color.secondary)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(session.displayName)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Label(session.transport.title, systemImage: session.transport.symbol)
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                    if let battery = session.hello?.batteryLevel, battery >= 0 {
                        Label("\(Int(battery * 100))%", systemImage: batterySymbol(battery))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if session.isStreaming, let params = session.parameters, let size = session.streamSize {
                    Text("\(size.width)×\(size.height) · \(params.fps) FPS · \(params.codec == .hevc ? "HEVC" : "H.264")")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text("\(session.fps) fps · \(String(format: "%.1f", session.mbps)) Mbit/s")
                        if let latency = session.latencyMs {
                            Text("· \(latency) ms")
                        }
                        if session.isThrottled {
                            Text("· kalite düşürüldü")
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                } else {
                    Text(session.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)

            Menu {
                Button("Bağlantıyı kes") { controller.disconnect(session) }
                if session.transport == .wifi {
                    Button("Bu cihazı unut") { controller.forget(session) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private func batterySymbol(_ level: Float) -> String {
        if session.hello?.isCharging == true { return "battery.100.bolt" }
        switch level {
        case ..<0.15: return "battery.0"
        case ..<0.4: return "battery.25"
        case ..<0.65: return "battery.50"
        case ..<0.9: return "battery.75"
        default: return "battery.100"
        }
    }
}
