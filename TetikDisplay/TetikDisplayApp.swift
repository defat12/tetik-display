//
//  TetikDisplayApp.swift
//  TetikDisplay (Mac)
//
//  Mac ekranını USB-C kablo ya da Wi‑Fi üzerinden iPad ve iPhone'lara gönderen uygulama.
//  Dock'ta görünmez; menü çubuğunda bir simge olarak çalışır.
//

import SwiftUI

@main
struct TetikDisplayApp: App {
    @State private var controller = StreamController()

    var body: some Scene {
        MenuBarExtra {
            ContentView(controller: controller)
        } label: {
            Image(systemName: controller.isStreaming ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle")
        }
        .menuBarExtraStyle(.window)
    }
}
