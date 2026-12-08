//
//  SettingsView.swift
//  TetikDisplayPad (iPad / iPhone)
//
//  Cihaz tarafındaki ayarlar. Görüntü kalitesi, kare hızı, ekran konumu gibi
//  ayarlar Mac'teki menü çubuğu simgesinden yapılır.
//

import SwiftUI
import TetikProtocol

struct SettingsView: View {
    let model: ReceiverModel
    @Bindable private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Dokunma", selection: $settings.touchMode) {
                        ForEach(TouchMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(settings.touchMode.detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if settings.touchMode == .trackpad {
                        LabeledContent("İmleç hızı") {
                            Slider(value: $settings.trackpadSpeed, in: 0.4...3)
                                .frame(maxWidth: 220)
                        }
                    }
                } header: {
                    Text("Dokunma")
                } footer: {
                    Text("Üç parmakla dokunarak bu menüyü istediğin zaman açabilirsin.")
                }

                Section("Kısayol çubuğu") {
                    Picker("Konum", selection: $settings.sidebar) {
                        ForEach(SidebarPosition.allCases) { Text($0.title).tag($0) }
                    }
                    if settings.sidebar != .off {
                        ForEach(Shortcut.allCases) { shortcut in
                            Toggle(isOn: shortcutBinding(shortcut)) {
                                Label(shortcut.title, systemImage: shortcut.symbol)
                            }
                        }
                    }
                }

                Section {
                    Picker("Çift dokunma", selection: $settings.pencilDoubleTap) {
                        Text("Kapalı").tag(Shortcut?.none)
                        ForEach(Shortcut.allCases) { Text($0.title).tag(Optional($0)) }
                    }
                    Picker("Sıkma (Pencil Pro)", selection: $settings.pencilSqueeze) {
                        Text("Kapalı").tag(Shortcut?.none)
                        ForEach(Shortcut.allCases) { Text($0.title).tag(Optional($0)) }
                    }
                } header: {
                    Text("Apple Pencil")
                } footer: {
                    Text("Kalem baskı ve eğim bilgisiyle çizer; havada gezdirince imleç onu takip eder.")
                }

                Section {
                    Toggle("Mac'in sesini bu cihazda çal", isOn: $settings.playAudio)
                } header: {
                    Text("Ses")
                } footer: {
                    Text("Mac'te ses çıkışı olarak \"Tetik Display\" seçilince ses buradan çıkar. Sesi bu cihazın düğmeleriyle aç/kıs.")
                }

                Section("Ekran") {
                    Picker("Yön", selection: $settings.orientation) {
                        ForEach(OrientationLock.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Bilgi rozetini göster (fps, gecikme)", isOn: $settings.showStats)
                    Toggle("Ekran kararmasın", isOn: $settings.keepAwake)
                }

                Section {
                    Toggle("Wi‑Fi'de görünür ol", isOn: $settings.wifiVisible)
                } header: {
                    Text("Kablosuz")
                } footer: {
                    Text("Mac aynı ağdaysa bu cihazı \"\(model.deviceName)\" adıyla bulur. İlk seferde Mac'teki Tetik Display menüsünden \"Bağlan\"a basman gerekir. Kablo takılıysa her zaman kablo kullanılır.")
                }

                Section("Durum") {
                    LabeledContent("Bağlantı", value: model.link?.title ?? "Yok")
                    if let info = model.streamInfo {
                        LabeledContent("Görüntü", value: "\(info.width)×\(info.height), \(info.fps) FPS")
                        LabeledContent("Kodlama", value: info.codec == .hevc ? "HEVC" : "H.264")
                        LabeledContent("Mod", value: info.mode == "mirror" ? "Ayna" : "İkinci ekran")
                    }
                    if let latency = model.latencyMs {
                        LabeledContent("Gecikme (gidiş-dönüş)", value: "\(latency) ms")
                    }
                }
            }
            .navigationTitle("Tetik Display")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") { dismiss() }
                }
            }
        }
        .onChange(of: settings.wifiVisible) { _, visible in
            model.setWiFiVisible(visible)
        }
        .onChange(of: settings.playAudio) { _, _ in
            model.audioSettingChanged()
        }
        .onChange(of: settings.keepAwake) { _, _ in
            model.updateIdleTimer()
        }
        .onChange(of: settings.orientation) { _, _ in
            OrientationController.apply()
        }
    }

    private func shortcutBinding(_ shortcut: Shortcut) -> Binding<Bool> {
        Binding(
            get: { settings.sidebarShortcuts.contains(shortcut) },
            set: { isOn in
                if isOn {
                    // Listedeki sırayı koru.
                    let wanted = Set(settings.sidebarShortcuts).union([shortcut])
                    settings.sidebarShortcuts = Shortcut.allCases.filter { wanted.contains($0) }
                } else {
                    settings.sidebarShortcuts.removeAll { $0 == shortcut }
                }
            }
        )
    }
}
