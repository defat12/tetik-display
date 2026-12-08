//
//  KeyInjector.swift
//  TetikDisplay (Mac)
//
//  iPad'e bağlı klavyeden gelen tuşları Mac klavye olaylarına (CGEvent) çevirir.
//  iPad tuşun fiziksel kodunu (HID usage) gönderir; harfi Mac'teki etkin
//  klavye düzeni (ör. Türkçe Q) belirler, böylece ⌘C gibi kısayollar da çalışır.
//  Çalışması için InputInjector ile aynı Erişilebilirlik izni yeterli.
//

import Foundation
import CoreGraphics
import Carbon.HIToolbox
import TetikProtocol

nonisolated final class KeyInjector: @unchecked Sendable {
    private let lock = NSLock()
    private var active = false
    /// Basılı tutulan tuşlar (Mac sanal tuş kodu, HID usage).
    private var pressed: [CGKeyCode: UInt16] = [:]
    private var modifiers: CGEventFlags = []
    private var capsLock = false

    // Basılı tutunca tekrar: sanal CGEvent'ler kendiliğinden tekrarlamaz.
    private let repeatQueue = DispatchQueue(label: "tetik.keyrepeat", qos: .userInteractive)
    private var repeatTimer: DispatchSourceTimer?
    private var repeatDelay: TimeInterval = 0.5
    private var repeatInterval: TimeInterval = 0.083

    /// Şu an iPad klavyesinde basılı olan değiştirici tuşlar (⌘-tık, ⇧-tık için).
    var currentModifiers: CGEventFlags {
        lock.withLock { modifiers }
    }

    /// Oturum başlayınca açılır, bitince kapanır. Kapanırken basılı kalan tuşlar bırakılır.
    func setActive(_ isActive: Bool, repeatDelay: TimeInterval = 0.5, repeatInterval: TimeInterval = 0.083) {
        lock.withLock {
            if !isActive { releaseAll() }
            active = isActive
            self.repeatDelay = max(repeatDelay, 0.1)
            self.repeatInterval = max(repeatInterval, 0.015)
        }
    }

    func handle(_ event: KeyEvent) {
        lock.withLock { process(event) }
    }

    // MARK: - Özel (lock tutulurken çağrılır)

    private func process(_ event: KeyEvent) {
        guard active, let keyCode = Self.keyCode(for: event.usage) else { return }

        if let modifier = Self.modifierFlags[keyCode] {
            if event.isDown {
                pressed[keyCode] = event.usage
                modifiers.insert(modifier)
            } else {
                pressed[keyCode] = nil
                // Aynı türden diğer tuş (ör. sağ ⇧) hâlâ basılıysa genel bayrağı koru.
                modifiers.remove(modifier)
                for other in pressed.keys {
                    if let flags = Self.modifierFlags[other] { modifiers.formUnion(flags) }
                }
            }
            postFlagsChanged(keyCode)
            return
        }

        if keyCode == CGKeyCode(kVK_CapsLock) {
            // Caps Lock aç/kapa çalışır, basılı tutmanın anlamı yok.
            if event.isDown {
                capsLock.toggle()
                postFlagsChanged(keyCode)
            }
            return
        }

        if event.isDown {
            pressed[keyCode] = event.usage
            postKey(keyCode, down: true)
            startRepeat(keyCode)
        } else {
            guard pressed.removeValue(forKey: keyCode) != nil else { return }
            stopRepeat()
            postKey(keyCode, down: false)
        }
    }

    private func releaseAll() {
        stopRepeat()
        let held = pressed.keys
        pressed.removeAll()
        modifiers = []
        for keyCode in held {
            if Self.modifierFlags[keyCode] != nil {
                postFlagsChanged(keyCode)
            } else {
                postKey(keyCode, down: false)
            }
        }
    }

    private func currentFlags() -> CGEventFlags {
        var flags = modifiers
        if capsLock { flags.insert(.maskAlphaShift) }
        flags.insert(.maskNonCoalesced)
        return flags
    }

    private func postKey(_ keyCode: CGKeyCode, down: Bool, isRepeat: Bool = false) {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down) else { return }
        var flags = currentFlags()
        flags.formUnion(Self.extraFlags(for: keyCode))
        event.flags = flags
        if isRepeat {
            event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        }
        event.post(tap: .cghidEventTap)
    }

    private func postFlagsChanged(_ keyCode: CGKeyCode) {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true) else { return }
        event.type = .flagsChanged
        event.flags = currentFlags()
        event.post(tap: .cghidEventTap)
    }

    // MARK: - Tekrar

    private func startRepeat(_ keyCode: CGKeyCode) {
        stopRepeat()
        let timer = DispatchSource.makeTimerSource(queue: repeatQueue)
        timer.schedule(deadline: .now() + repeatDelay, repeating: repeatInterval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.withLock {
                guard self.active, self.pressed[keyCode] != nil else {
                    self.stopRepeat()
                    return
                }
                self.postKey(keyCode, down: true, isRepeat: true)
            }
        }
        repeatTimer = timer
        timer.resume()
    }

    private func stopRepeat() {
        repeatTimer?.cancel()
        repeatTimer = nil
    }

    // MARK: - Tablolar

    /// Değiştirici tuşlar: genel bayrak + sol/sağ ayrımı yapan aygıt bayrağı.
    private static let modifierFlags: [CGKeyCode: CGEventFlags] = [
        CGKeyCode(kVK_Control): [.maskControl, CGEventFlags(rawValue: 0x0000_0001)],
        CGKeyCode(kVK_Shift): [.maskShift, CGEventFlags(rawValue: 0x0000_0002)],
        CGKeyCode(kVK_RightShift): [.maskShift, CGEventFlags(rawValue: 0x0000_0004)],
        CGKeyCode(kVK_Command): [.maskCommand, CGEventFlags(rawValue: 0x0000_0008)],
        CGKeyCode(kVK_RightCommand): [.maskCommand, CGEventFlags(rawValue: 0x0000_0010)],
        CGKeyCode(kVK_Option): [.maskAlternate, CGEventFlags(rawValue: 0x0000_0020)],
        CGKeyCode(kVK_RightOption): [.maskAlternate, CGEventFlags(rawValue: 0x0000_0040)],
        CGKeyCode(kVK_RightControl): [.maskControl, CGEventFlags(rawValue: 0x0000_2000)],
    ]

    /// Gerçek Mac klavyesinin bu tuşlara eklediği bayraklar (bazı uygulamalar bakıyor).
    private static func extraFlags(for keyCode: CGKeyCode) -> CGEventFlags {
        switch Int(keyCode) {
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
            return [.maskNumericPad, .maskSecondaryFn]
        case kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete, kVK_Help,
             kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
             kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20:
            return .maskSecondaryFn
        case kVK_ANSI_Keypad0, kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4,
             kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9,
             kVK_ANSI_KeypadDecimal, kVK_ANSI_KeypadMultiply, kVK_ANSI_KeypadPlus, kVK_ANSI_KeypadClear,
             kVK_ANSI_KeypadDivide, kVK_ANSI_KeypadEnter, kVK_ANSI_KeypadMinus, kVK_ANSI_KeypadEquals:
            return .maskNumericPad
        default:
            return []
        }
    }

    /// USB HID Keyboard/Keypad usage -> macOS sanal tuş kodu.
    /// Not: Apple ISO klavyeler sol üst tuşu 0x64, sol ⇧ yanındakini 0x35 olarak bildirir;
    /// tablo bu Apple düzenine göre (macOS'un kendi eşlemesiyle aynı).
    static func keyCode(for usage: UInt16) -> CGKeyCode? {
        hidToKeyCode[usage].map { CGKeyCode($0) }
    }

    private static let hidToKeyCode: [UInt16: Int] = [
        // Harfler
        0x04: kVK_ANSI_A, 0x05: kVK_ANSI_B, 0x06: kVK_ANSI_C, 0x07: kVK_ANSI_D,
        0x08: kVK_ANSI_E, 0x09: kVK_ANSI_F, 0x0A: kVK_ANSI_G, 0x0B: kVK_ANSI_H,
        0x0C: kVK_ANSI_I, 0x0D: kVK_ANSI_J, 0x0E: kVK_ANSI_K, 0x0F: kVK_ANSI_L,
        0x10: kVK_ANSI_M, 0x11: kVK_ANSI_N, 0x12: kVK_ANSI_O, 0x13: kVK_ANSI_P,
        0x14: kVK_ANSI_Q, 0x15: kVK_ANSI_R, 0x16: kVK_ANSI_S, 0x17: kVK_ANSI_T,
        0x18: kVK_ANSI_U, 0x19: kVK_ANSI_V, 0x1A: kVK_ANSI_W, 0x1B: kVK_ANSI_X,
        0x1C: kVK_ANSI_Y, 0x1D: kVK_ANSI_Z,
        // Rakamlar
        0x1E: kVK_ANSI_1, 0x1F: kVK_ANSI_2, 0x20: kVK_ANSI_3, 0x21: kVK_ANSI_4,
        0x22: kVK_ANSI_5, 0x23: kVK_ANSI_6, 0x24: kVK_ANSI_7, 0x25: kVK_ANSI_8,
        0x26: kVK_ANSI_9, 0x27: kVK_ANSI_0,
        // Kontrol ve noktalama
        0x28: kVK_Return, 0x29: kVK_Escape, 0x2A: kVK_Delete, 0x2B: kVK_Tab,
        0x2C: kVK_Space, 0x2D: kVK_ANSI_Minus, 0x2E: kVK_ANSI_Equal,
        0x2F: kVK_ANSI_LeftBracket, 0x30: kVK_ANSI_RightBracket, 0x31: kVK_ANSI_Backslash,
        0x32: kVK_ANSI_Backslash, // ISO: Return yanındaki tuş
        0x33: kVK_ANSI_Semicolon, 0x34: kVK_ANSI_Quote, 0x35: kVK_ANSI_Grave,
        0x36: kVK_ANSI_Comma, 0x37: kVK_ANSI_Period, 0x38: kVK_ANSI_Slash,
        0x39: kVK_CapsLock,
        // F tuşları
        0x3A: kVK_F1, 0x3B: kVK_F2, 0x3C: kVK_F3, 0x3D: kVK_F4, 0x3E: kVK_F5, 0x3F: kVK_F6,
        0x40: kVK_F7, 0x41: kVK_F8, 0x42: kVK_F9, 0x43: kVK_F10, 0x44: kVK_F11, 0x45: kVK_F12,
        0x46: kVK_F13, 0x47: kVK_F14, 0x48: kVK_F15, // Print Screen, Scroll Lock, Pause
        0x68: kVK_F13, 0x69: kVK_F14, 0x6A: kVK_F15, 0x6B: kVK_F16, 0x6C: kVK_F17,
        0x6D: kVK_F18, 0x6E: kVK_F19, 0x6F: kVK_F20,
        // Gezinme
        0x49: kVK_Help, // Insert
        0x4A: kVK_Home, 0x4B: kVK_PageUp, 0x4C: kVK_ForwardDelete, 0x4D: kVK_End, 0x4E: kVK_PageDown,
        0x4F: kVK_RightArrow, 0x50: kVK_LeftArrow, 0x51: kVK_DownArrow, 0x52: kVK_UpArrow,
        // Sayı tuş takımı
        0x53: kVK_ANSI_KeypadClear, 0x54: kVK_ANSI_KeypadDivide, 0x55: kVK_ANSI_KeypadMultiply,
        0x56: kVK_ANSI_KeypadMinus, 0x57: kVK_ANSI_KeypadPlus, 0x58: kVK_ANSI_KeypadEnter,
        0x59: kVK_ANSI_Keypad1, 0x5A: kVK_ANSI_Keypad2, 0x5B: kVK_ANSI_Keypad3,
        0x5C: kVK_ANSI_Keypad4, 0x5D: kVK_ANSI_Keypad5, 0x5E: kVK_ANSI_Keypad6,
        0x5F: kVK_ANSI_Keypad7, 0x60: kVK_ANSI_Keypad8, 0x61: kVK_ANSI_Keypad9,
        0x62: kVK_ANSI_Keypad0, 0x63: kVK_ANSI_KeypadDecimal, 0x67: kVK_ANSI_KeypadEquals,
        0x85: kVK_JIS_KeypadComma,
        // ISO ek tuşu (Apple ISO klavyelerde sol üstteki tuş)
        0x64: kVK_ISO_Section,
        // Japonca
        0x87: kVK_JIS_Underscore, 0x89: kVK_JIS_Yen, 0x90: kVK_JIS_Kana, 0x91: kVK_JIS_Eisu,
        // Değiştiriciler
        0xE0: kVK_Control, 0xE1: kVK_Shift, 0xE2: kVK_Option, 0xE3: kVK_Command,
        0xE4: kVK_RightControl, 0xE5: kVK_RightShift, 0xE6: kVK_RightOption, 0xE7: kVK_RightCommand,
    ]
}
