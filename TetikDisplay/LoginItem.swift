//
//  LoginItem.swift
//  TetikDisplay (Mac)
//
//  "Mac açılınca Tetik Display de açılsın" işini güvenilir yapar:
//    - Uygulama Uygulamalar klasöründe değilse (Xcode'un derleme klasörü,
//      İndirilenler, macOS'un karantina kopyası...) giriş öğesi bir sonraki
//      açılışta bulunamaz ya da eski bir kopyayı açar. Bunu fark edip tek
//      tıkla Uygulamalar'a taşır ve oradan yeniden açar.
//    - Giriş öğesini her açılışta denetler; kopmuşsa yeniden kaydeder.
//    - macOS onay isterse (Sistem Ayarları → Giriş Öğeleri) bunu söyler ve
//      ilgili ayar sayfasını açar.
//

import AppKit
import ServiceManagement

nonisolated enum LoginItemState: Equatable {
    case enabled
    /// Kayıtlı ama kullanıcı Sistem Ayarları'nda kapatmış / onay bekliyor.
    case requiresApproval
    case off
    case failed(String)
}

@MainActor
enum LoginItem {
    static var state: LoginItemState {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        default: return .off
        }
    }

    /// Kaydı yapar ya da kaldırır, sonucu döner.
    @discardableResult
    static func set(_ enabled: Bool) -> LoginItemState {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else if SMAppService.mainApp.status != .notRegistered {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Onay bekleniyorsa register hata atar ama durum "requiresApproval" olur.
            if SMAppService.mainApp.status == .requiresApproval { return .requiresApproval }
            return .failed(error.localizedDescription)
        }
        return state
    }

    static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    // MARK: - Uygulamalar klasörü

    static let applicationsURL = URL(fileURLWithPath: "/Applications", isDirectory: true)

    /// Uygulama /Applications (ya da ~/Applications) içinden mi çalışıyor?
    static var isInApplications: Bool {
        let path = Bundle.main.bundleURL.resolvingSymlinksInPath().deletingLastPathComponent().path
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        return path == applicationsURL.path || path == home
    }

    /// Uygulamayı /Applications'a kopyalar, karantina işaretini kaldırır, oradan
    /// açar ve bu kopyayı kapatır. Aynı adlı eski sürüm varsa Çöp'e gider.
    static func moveToApplicationsAndRelaunch() throws {
        let fileManager = FileManager.default
        let source = Bundle.main.bundleURL
        let destination = applicationsURL.appendingPathComponent(source.lastPathComponent)

        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.trashItem(at: destination, resultingItemURL: nil)
        }
        try fileManager.copyItem(at: source, to: destination)

        // İndirilen sürümde "internetten indirildi" uyarısı ve App Translocation olmasın.
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-dr", "com.apple.quarantine", destination.path]
        try? xattr.run()
        xattr.waitUntilExit()

        // Giriş öğesi bu kopyayı göstermesin; yeni kopya açılınca kendini kaydeder.
        try? SMAppService.mainApp.unregister()

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: destination, configuration: configuration) { _, error in
            Task { @MainActor in
                if error == nil {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
    }
}
