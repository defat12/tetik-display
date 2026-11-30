//
//  TetikDisplayApp.swift
//  TetikDisplay (Mac)
//
//  Mac ekranını USB-C kablo üzerinden iPad'e gönderen uygulama.
//  Dock'ta görünmez; menü çubuğunda bir iPad simgesi olarak çalışır.
//

import SwiftUI

@main
struct TetikDisplayApp: App {
    @State private var controller = StreamController()

    var body: some Scene {
        MenuBarExtra {
            ContentView(controller: controller)
        } label: {
            Image(systemName: "ipad.landscape")
        }
        .menuBarExtraStyle(.window)
    }
}
