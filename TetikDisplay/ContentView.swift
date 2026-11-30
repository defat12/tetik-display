//
//  ContentView.swift
//  TetikDisplay (Mac)
//
//  Menü çubuğundaki iPad simgesine tıklayınca açılan panel.
//

import SwiftUI
import AppKit

struct ContentView: View {
    @Bindable var controller: StreamController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "ipad.landscape")
                    .font(.system(size: 28))
                    .foregroundStyle(controller.isStreaming ? Color.green : Color.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tetik Display")
                        .font(.headline)
                    Text(controller.status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if controller.isStreaming {
                        Text("\(controller.fps) fps  ·  \(String(format: "%.1f", controller.mbps)) Mbit/s")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Divider()

            Picker("Mod", selection: $controller.mode) {
                ForEach(DisplayMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Toggle("iPad'i ana ekran yap", isOn: $controller.useAsMainDisplay)
                .disabled(controller.mode != .extend)

            Toggle("Mac açılınca otomatik başlat", isOn: Binding(
                get: { controller.launchAtLogin },
                set: { controller.setLaunchAtLogin($0) }
            ))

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
        .frame(width: 330)
    }
}
