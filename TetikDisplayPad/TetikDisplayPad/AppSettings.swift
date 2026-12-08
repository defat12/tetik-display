//
//  AppSettings.swift
//  TetikDisplayPad (iPad / iPhone)
//
//  Cihaz tarafındaki ayarlar: dokunma modu, kısayol çubuğu, Apple Pencil,
//  ekran yönü, Wi‑Fi görünürlüğü. UserDefaults'ta saklanır.
//

import Foundation
import Observation
import UIKit
import TetikProtocol

enum TouchMode: String, CaseIterable, Identifiable {
    /// Parmak nereye dokunursa imleç oraya gider (dokunmatik ekran gibi).
    case direct
    /// Ekran dev bir trackpad: parmağı kaydırınca imleç kayar. iPhone'da çok rahat.
    case trackpad
    /// Parmak sadece iki parmakla kaydırır, çizim sadece kalemle (avuç içi dokunuşları yok sayılır).
    case pencilOnly

    var id: String { rawValue }
    var title: String {
        switch self {
        case .direct: return "Dokunmatik"
        case .trackpad: return "Trackpad"
        case .pencilOnly: return "Sadece kalem"
        }
    }
    var detail: String {
        switch self {
        case .direct: return "Dokun = tık, basılı tut = sağ tık, sürükle = taşı, iki parmak = kaydır."
        case .trackpad: return "Kaydır = imleci oynat, dokun = tık, iki parmakla dokun = sağ tık, basılı tutup kaydır = sürükle."
        case .pencilOnly: return "Parmaklar sadece iki parmakla kaydırır; tıklama ve çizim Apple Pencil ile."
        }
    }
}

enum SidebarPosition: String, CaseIterable, Identifiable {
    case off
    case left
    case right

    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Kapalı"
        case .left: return "Solda"
        case .right: return "Sağda"
        }
    }
}

enum OrientationLock: String, CaseIterable, Identifiable {
    case automatic
    case landscape
    case portrait

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Otomatik"
        case .landscape: return "Yatay"
        case .portrait: return "Dikey"
        }
    }

    var mask: UIInterfaceOrientationMask {
        switch self {
        case .automatic: return UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
        case .landscape: return .landscape
        case .portrait: return .portrait
        }
    }
}

/// Kısayol çubuğundaki ve Apple Pencil hareketlerindeki hazır kısayollar.
enum Shortcut: String, CaseIterable, Identifiable {
    case undo, redo, cut, copy, paste, save, escape, enter, delete
    case missionControl, spotlight, appSwitch, screenshot

    var id: String { rawValue }

    var title: String {
        switch self {
        case .undo: return "Geri al"
        case .redo: return "Yinele"
        case .cut: return "Kes"
        case .copy: return "Kopyala"
        case .paste: return "Yapıştır"
        case .save: return "Kaydet"
        case .escape: return "Esc"
        case .enter: return "Enter"
        case .delete: return "Sil"
        case .missionControl: return "Mission Control"
        case .spotlight: return "Spotlight"
        case .appSwitch: return "Son uygulama"
        case .screenshot: return "Ekran görüntüsü"
        }
    }

    var symbol: String {
        switch self {
        case .undo: return "arrow.uturn.backward"
        case .redo: return "arrow.uturn.forward"
        case .cut: return "scissors"
        case .copy: return "doc.on.doc"
        case .paste: return "doc.on.clipboard"
        case .save: return "square.and.arrow.down"
        case .escape: return "escape"
        case .enter: return "return"
        case .delete: return "delete.left"
        case .missionControl: return "rectangle.3.group"
        case .spotlight: return "magnifyingglass"
        case .appSwitch: return "arrow.left.arrow.right.square"
        case .screenshot: return "camera.viewfinder"
        }
    }

    /// HID usage kodlarıyla tuş kombinasyonu. Harfin yeri sabit, Mac'teki düzen yorumlar.
    var combo: KeyCombo {
        let cmd = KeyCombo.command, shift = KeyCombo.shift, ctrl = KeyCombo.control
        switch self {
        case .undo: return KeyCombo(modifiers: [cmd], key: 0x1D)              // Z
        case .redo: return KeyCombo(modifiers: [cmd, shift], key: 0x1D)
        case .cut: return KeyCombo(modifiers: [cmd], key: 0x1B)               // X
        case .copy: return KeyCombo(modifiers: [cmd], key: 0x06)              // C
        case .paste: return KeyCombo(modifiers: [cmd], key: 0x19)             // V
        case .save: return KeyCombo(modifiers: [cmd], key: 0x16)              // S
        case .escape: return KeyCombo(key: 0x29)
        case .enter: return KeyCombo(key: 0x28)
        case .delete: return KeyCombo(key: 0x2A)
        case .missionControl: return KeyCombo(modifiers: [ctrl], key: 0x52)   // ⌃↑
        case .spotlight: return KeyCombo(modifiers: [cmd], key: 0x2C)         // ⌘Space
        case .appSwitch: return KeyCombo(modifiers: [cmd], key: 0x2B)         // ⌘Tab
        case .screenshot: return KeyCombo(modifiers: [cmd, shift], key: 0x21) // ⇧⌘4
        }
    }

    /// Kısayol çubuğunda varsayılan olarak görünenler.
    static let sidebarDefaults: [Shortcut] = [.undo, .redo, .copy, .paste, .escape, .missionControl]
}

/// Kısayol çubuğundaki basılı tutulabilen değiştirici tuşlar (⌘-tık vb. için).
enum ModifierKey: String, CaseIterable, Identifiable {
    case command, option, control, shift

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .command: return "command"
        case .option: return "option"
        case .control: return "control"
        case .shift: return "shift"
        }
    }
    var usage: UInt16 {
        switch self {
        case .command: return KeyCombo.command
        case .option: return KeyCombo.option
        case .control: return KeyCombo.control
        case .shift: return KeyCombo.shift
        }
    }
}

@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    var touchMode: TouchMode { didSet { save(touchMode.rawValue, "touchMode") } }
    var sidebar: SidebarPosition { didSet { save(sidebar.rawValue, "sidebar") } }
    var sidebarShortcuts: [Shortcut] { didSet { save(sidebarShortcuts.map(\.rawValue), "sidebarShortcuts") } }
    var showStats: Bool { didSet { save(showStats, "showStats") } }
    var orientation: OrientationLock { didSet { save(orientation.rawValue, "orientation") } }
    /// Apple Pencil çift dokunma / sıkma ile gönderilecek kısayol (nil = kapalı).
    var pencilDoubleTap: Shortcut? { didSet { save(pencilDoubleTap?.rawValue ?? "", "pencilDoubleTap") } }
    var pencilSqueeze: Shortcut? { didSet { save(pencilSqueeze?.rawValue ?? "", "pencilSqueeze") } }
    /// Trackpad modunda imleç hızı.
    var trackpadSpeed: Double { didSet { save(trackpadSpeed, "trackpadSpeed") } }
    /// Aynı Wi‑Fi'deki Mac'lerin bu cihazı bulabilmesi.
    var wifiVisible: Bool { didSet { save(wifiVisible, "wifiVisible") } }
    /// Görüntü gelmezken ekran kararmasın (bağlıyken hep açık kalır).
    var keepAwake: Bool { didSet { save(keepAwake, "keepAwake") } }
    /// Mac'in sesini bu cihazda çal.
    var playAudio: Bool { didSet { save(playAudio, "playAudio") } }

    private init() {
        let d = UserDefaults.standard
        let isPhone = UIDevice.current.userInterfaceIdiom == .phone
        touchMode = TouchMode(rawValue: d.string(forKey: "touchMode") ?? "") ?? (isPhone ? .trackpad : .direct)
        sidebar = SidebarPosition(rawValue: d.string(forKey: "sidebar") ?? "") ?? .off
        let savedShortcuts = (d.stringArray(forKey: "sidebarShortcuts") ?? []).compactMap(Shortcut.init(rawValue:))
        sidebarShortcuts = savedShortcuts.isEmpty ? Shortcut.sidebarDefaults : savedShortcuts
        showStats = d.bool(forKey: "showStats")
        orientation = OrientationLock(rawValue: d.string(forKey: "orientation") ?? "") ?? .automatic
        pencilDoubleTap = d.object(forKey: "pencilDoubleTap") == nil
            ? .undo
            : Shortcut(rawValue: d.string(forKey: "pencilDoubleTap") ?? "")
        pencilSqueeze = Shortcut(rawValue: d.string(forKey: "pencilSqueeze") ?? "")
        trackpadSpeed = d.object(forKey: "trackpadSpeed") as? Double ?? 1.0
        wifiVisible = d.object(forKey: "wifiVisible") as? Bool ?? true
        keepAwake = d.object(forKey: "keepAwake") as? Bool ?? true
        playAudio = d.object(forKey: "playAudio") as? Bool ?? true
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
