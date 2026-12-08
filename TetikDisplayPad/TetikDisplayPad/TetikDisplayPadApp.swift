//
//  TetikDisplayPadApp.swift
//  TetikDisplayPad (iPad / iPhone)
//
//  Mac'ten kablo ya da Wi‑Fi ile gelen görüntüyü tam ekran gösterir.
//

import SwiftUI
import UIKit

@main
struct TetikDisplayPadApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppSettings.shared.orientation.mask
    }
}

/// Ayarlardaki "Yön" değişince ekranı hemen o yöne çevirir.
enum OrientationController {
    static func apply() {
        let mask = AppSettings.shared.orientation.mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}
