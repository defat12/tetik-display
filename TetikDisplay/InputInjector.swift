//
//  InputInjector.swift
//  TetikDisplay (Mac)
//
//  iPad'den gelen dokunuşları fare tıklamasına, Apple Pencil'ı ise
//  baskı ve eğim bilgili çizim tableti olaylarına çevirir.
//  Çalışması için: Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik → Tetik Display açık.
//

import Foundation
import CoreGraphics
import ApplicationServices
import TetikProtocol

nonisolated final class InputInjector: @unchecked Sendable {
    private let lock = NSLock()
    private var displayID: CGDirectDisplayID?
    private var leftButtonDown = false
    private var clickCount = 1
    private var lastClickTime: TimeInterval = 0
    private var lastClickPoint = CGPoint.zero
    private var penInProximity = false
    private var scrollRemainder = CGPoint.zero

    /// iPad klavyesinde basılı değiştirici tuşlar (KeyInjector verir); ⌘-tık, ⇧-tık için.
    var modifierFlags: (@Sendable () -> CGEventFlags)?

    /// Erişilebilirlik izni var mı? `prompt` true ise yoksa sistem iznini ister.
    static func hasPermission(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    /// Dokunuşların hangi ekrana gideceği (sanal iPad ekranı ya da ayna modunda ana ekran).
    func setTarget(_ id: CGDirectDisplayID?) {
        lock.withLock {
            if id == nil, leftButtonDown, let old = displayID {
                // Basılı kalan tuşu bırak.
                let bounds = CGDisplayBounds(old)
                post(.leftMouseUp, CGPoint(x: bounds.midX, y: bounds.midY), .left)
            }
            displayID = id
            leftButtonDown = false
        }
    }

    func handle(_ event: InputEvent) {
        lock.withLock { process(event) }
    }

    // MARK: - Özel

    private func process(_ event: InputEvent) {
        guard let displayID else { return }

        if event.kind == .scroll {
            scroll(dx: CGFloat(event.x), dy: CGFloat(event.y))
            return
        }

        let bounds = CGDisplayBounds(displayID)
        let point = CGPoint(
            x: bounds.minX + CGFloat(event.x) * (bounds.width - 1),
            y: bounds.minY + CGFloat(event.y) * (bounds.height - 1)
        )

        switch event.kind {
        case .move, .hover:
            post(leftButtonDown ? .leftMouseDragged : .mouseMoved, point, .left)

        case .down:
            updateClickCount(at: point)
            leftButtonDown = true
            post(.leftMouseDown, point, .left)

        case .up:
            leftButtonDown = false
            post(.leftMouseUp, point, .left)

        case .rightClick:
            post(.rightMouseDown, point, .right)
            post(.rightMouseUp, point, .right)

        case .penDown:
            setProximity(true)
            updateClickCount(at: point)
            leftButtonDown = true
            post(.leftMouseDown, point, .left, pen: event)

        case .penMove:
            post(leftButtonDown ? .leftMouseDragged : .mouseMoved, point, .left, pen: event)

        case .penUp:
            leftButtonDown = false
            post(.leftMouseUp, point, .left, pen: event)

        case .hoverEnd:
            setProximity(false)

        case .scroll:
            break
        }
    }

    /// Hızlı art arda dokunuşları çift tık olarak say.
    private func updateClickCount(at point: CGPoint) {
        let now = ProcessInfo.processInfo.systemUptime
        let distance = hypot(point.x - lastClickPoint.x, point.y - lastClickPoint.y)
        if now - lastClickTime < 0.4 && distance < 15 {
            clickCount += 1
        } else {
            clickCount = 1
        }
        lastClickTime = now
        lastClickPoint = point
    }

    private func post(_ type: CGEventType, _ point: CGPoint, _ button: CGMouseButton, pen: InputEvent? = nil) {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: type,
                                  mouseCursorPosition: point, mouseButton: button) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
        if let modifiers = modifierFlags?(), !modifiers.isEmpty {
            event.flags = event.flags.union(modifiers)
        }

        if let pen {
            // Çizim tableti noktası: baskı + eğim.
            event.setIntegerValueField(.mouseEventSubtype, value: Int64(CGEventMouseSubtype.tabletPoint.rawValue))
            let pressure = Double(min(max(pen.pressure, 0), 1))
            event.setDoubleValueField(.mouseEventPressure, value: pressure)
            event.setDoubleValueField(.tabletEventPointPressure, value: pressure)

            let tilt = max(0, 1 - Double(pen.altitude) / (Double.pi / 2)) // 0 = dik, 1 = yatık
            event.setDoubleValueField(.tabletEventTiltX, value: cos(Double(pen.azimuth)) * tilt)
            event.setDoubleValueField(.tabletEventTiltY, value: sin(Double(pen.azimuth)) * tilt)
            event.setIntegerValueField(.tabletEventDeviceID, value: 1)
        }

        event.post(tap: .cghidEventTap)
    }

    /// Çizim programları kalemi tanısın diye "kalem yaklaştı / uzaklaştı" bildirimi.
    private func setProximity(_ entering: Bool) {
        guard penInProximity != entering, let event = CGEvent(source: nil) else { return }
        event.type = .tabletProximity
        event.setIntegerValueField(.tabletProximityEventEnterProximity, value: entering ? 1 : 0)
        event.setIntegerValueField(.tabletProximityEventPointerType, value: 1) // 1 = kalem
        event.setIntegerValueField(.tabletProximityEventDeviceID, value: 1)
        event.setIntegerValueField(.tabletProximityEventPointerID, value: 1)
        event.post(tap: .cghidEventTap)
        penInProximity = entering
    }

    private func scroll(dx: CGFloat, dy: CGFloat) {
        // Küçük hareketler kaybolmasın diye artıkları biriktir.
        scrollRemainder.x += dx
        scrollRemainder.y += dy
        let wheelX = scrollRemainder.x.rounded(.towardZero)
        let wheelY = scrollRemainder.y.rounded(.towardZero)
        guard wheelX != 0 || wheelY != 0 else { return }
        scrollRemainder.x -= wheelX
        scrollRemainder.y -= wheelY

        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: Int32(wheelY), wheel2: Int32(wheelX), wheel3: 0) else { return }
        event.post(tap: .cghidEventTap)
    }
}
