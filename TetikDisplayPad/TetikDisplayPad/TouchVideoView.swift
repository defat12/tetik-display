//
//  TouchVideoView.swift
//  TetikDisplayPad (iPad / iPhone)
//
//  Görüntüyü gösterir; dokunuşları, Apple Pencil'ı ve klavyeyi Mac'e gönderir.
//
//  Dokunmatik modu (varsayılan iPad):
//   - dokun = tık, hızlı iki dokunuş = çift tık
//   - dokun ve sürükle = tutup sürükleme
//   - basılı tut = sağ tık
//   - iki parmakla kaydır = scroll
//  Trackpad modu (varsayılan iPhone):
//   - kaydır = imleci oynat, dokun = tık
//   - iki parmakla dokun = sağ tık, iki parmakla kaydır = scroll
//   - basılı tut, sonra kaydır = sürükle
//  Sadece kalem modu: parmaklar sadece iki parmakla kaydırır.
//  Üç parmakla dokunmak Tetik Display menüsünü açar.
//  Apple Pencil: baskı ve eğim bilgisiyle çizim; havada gezdirme = imleç hareketi;
//  çift dokunma / sıkma = ayarlardaki kısayol.
//  Klavye: bağlı klavyedeki tuşlar fiziksel kodlarıyla Mac'e gider.
//

import UIKit
import AVFoundation
import TetikProtocol

enum PencilGesture {
    case doubleTap
    case squeeze
}

final class TouchVideoView: UIView, UIPencilInteractionDelegate {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

    var displayLayer: AVSampleBufferDisplayLayer {
        // layerClass yukarıda ayarlandığı için bu dönüşüm her zaman başarılı.
        layer as! AVSampleBufferDisplayLayer
    }

    var videoSize: () -> CGSize = { .zero }
    var onInput: ((Data) -> Void)?
    /// Görünümün piksel boyutu değişti (döndürme, kısayol çubuğu açılıp kapanınca).
    var onPixelSizeChange: ((CGSize) -> Void)?
    var onPencilGesture: ((PencilGesture) -> Void)?
    /// Üç parmakla dokunuldu: menüyü aç.
    var onMenuGesture: (() -> Void)?

    var touchMode: TouchMode = .direct {
        didSet {
            if touchMode != oldValue { resetFingers() }
        }
    }
    var trackpadSpeed: Double = 1

    private enum FingerState {
        case idle
        case pending(start: CGPoint, time: TimeInterval) // dokundu, henüz karar verilmedi
        case dragging                  // sol tuş basılı sürükleniyor
        case longPressed               // sağ tık gönderildi
        case scrolling(last: CGPoint, moved: Bool, start: TimeInterval) // iki parmak
        case trackpadMoving(last: CGPoint)   // trackpad: imleç kayıyor
        case trackpadDragging(last: CGPoint) // trackpad: sol tuş basılı kayıyor
        case passive                   // sadece kalem modunda tek parmak: hiçbir şey yapma
        case ignoring                  // diğer parmaklar kalkana kadar bekle
    }

    private var fingerState = FingerState.idle
    private var fingers = Set<UITouch>()
    private var longPressTask: Task<Void, Never>?
    /// Trackpad modunda imlecin 0...1 arası konumu.
    private var cursor = CGPoint(x: 0.5, y: 0.5)
    private var lastPixelSize = CGSize.zero

    /// Mac'e "basıldı" gönderilmiş, henüz bırakılmamış tuşlar (HID usage).
    private var pressedKeys = Set<UInt16>()

    private let dragThreshold: CGFloat = 10
    private let longPressDelay: Duration = .milliseconds(550)
    private let tapMaxDuration: TimeInterval = 0.3

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:))))

        let menuTap = UITapGestureRecognizer(target: self, action: #selector(handleMenuTap))
        menuTap.numberOfTouchesRequired = 3
        menuTap.cancelsTouchesInView = false
        menuTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        addGestureRecognizer(menuTap)

        let pencil = UIPencilInteraction()
        pencil.delegate = self
        addInteraction(pencil)

        // Uygulama arka plana geçerse "bırakıldı" olayları gelmeyebilir; Mac'te tuş takılı kalmasın.
        NotificationCenter.default.addObserver(self, selector: #selector(releaseAllKeys),
                                               name: UIApplication.willResignActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) kullanılmıyor")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.nativeScale ?? contentScaleFactor
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if size != lastPixelSize, size.width > 0, size.height > 0 {
            lastPixelSize = size
            onPixelSizeChange?(size)
        }
    }

    // MARK: - Klavye

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            becomeFirstResponder() // klavye olayları bu görünüme gelsin
            setNeedsLayout()
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            guard let usage = keyUsage(press) else { unhandled.insert(press); continue }
            pressedKeys.insert(usage)
            onInput?(Packet.makeKey(usage: usage, isDown: true))
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let unhandled = releaseKeys(presses)
        if !unhandled.isEmpty { super.pressesEnded(unhandled, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let unhandled = releaseKeys(presses)
        if !unhandled.isEmpty { super.pressesCancelled(unhandled, with: event) }
    }

    override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let unhandled = presses.filter { keyUsage($0) == nil }
        if !unhandled.isEmpty { super.pressesChanged(unhandled, with: event) }
    }

    /// Bırakılan tuşları Mac'e bildirir, klavye dışı basışları geri verir.
    private func releaseKeys(_ presses: Set<UIPress>) -> Set<UIPress> {
        var unhandled = Set<UIPress>()
        for press in presses {
            guard let usage = keyUsage(press) else { unhandled.insert(press); continue }
            if pressedKeys.remove(usage) != nil {
                onInput?(Packet.makeKey(usage: usage, isDown: false))
            }
        }
        return unhandled
    }

    @objc private func releaseAllKeys() {
        for usage in pressedKeys {
            onInput?(Packet.makeKey(usage: usage, isDown: false))
        }
        pressedKeys.removeAll()
    }

    private func keyUsage(_ press: UIPress) -> UInt16? {
        guard let key = press.key else { return nil }
        let raw = key.keyCode.rawValue
        guard raw > 0, raw <= Int(UInt16.max) else { return nil }
        return UInt16(raw)
    }

    // MARK: - Dokunuşlar

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if !isFirstResponder { becomeFirstResponder() }
        for touch in touches where touch.type == .pencil {
            sendPen(.penDown, touch)
        }

        let newFingers = touches.filter { $0.type != .pencil }
        guard !newFingers.isEmpty else { return }
        fingers.formUnion(newFingers)
        let now = ProcessInfo.processInfo.systemUptime

        switch (fingers.count, fingerState) {
        case (1, .idle):
            let point = newFingers.first!.location(in: self)
            switch touchMode {
            case .direct:
                fingerState = .pending(start: point, time: now)
                send(.move, point) // imleci parmağın altına getir
                scheduleLongPress { [weak self] in
                    guard let self, case .pending = self.fingerState else { return }
                    self.send(.rightClick, point)
                    self.fingerState = .longPressed
                }
            case .trackpad:
                fingerState = .pending(start: point, time: now)
                scheduleLongPress { [weak self] in
                    // Basılı tuttu: sürüklemeye hazır (sol tuş basılı).
                    guard let self, case .pending = self.fingerState, let finger = self.fingers.first else { return }
                    self.sendNormalized(.down, self.cursor)
                    self.fingerState = .trackpadDragging(last: finger.location(in: self))
                }
            case .pencilOnly:
                fingerState = .passive
            }

        case (2, .pending), (2, .dragging), (2, .idle), (2, .passive), (2, .trackpadMoving):
            cancelLongPress()
            if case .dragging = fingerState, let any = fingers.first {
                send(.up, any.location(in: self))
            }
            fingerState = .scrolling(last: centroid(), moved: false, start: now)

        default:
            cancelLongPress()
            if case .scrolling = fingerState { break }
            if case .trackpadDragging = fingerState { sendNormalized(.up, cursor) }
            if case .dragging = fingerState, let any = fingers.first { send(.up, any.location(in: self)) }
            fingerState = .ignoring
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches where touch.type == .pencil {
            // Kalem için ara noktalar: daha pürüzsüz çizgi.
            let samples = event?.coalescedTouches(for: touch) ?? [touch]
            for sample in samples {
                sendPen(.penMove, sample)
            }
        }

        guard touches.contains(where: { $0.type != .pencil }) else { return }

        switch fingerState {
        case .pending(let start, _):
            guard let finger = fingers.first else { return }
            let point = finger.location(in: self)
            guard hypot(point.x - start.x, point.y - start.y) > dragThreshold else { return }
            cancelLongPress()
            if touchMode == .trackpad {
                moveCursor(from: start, to: point)
                fingerState = .trackpadMoving(last: point)
            } else {
                send(.down, start)
                send(.move, point)
                fingerState = .dragging
            }

        case .dragging:
            if let finger = fingers.first {
                send(.move, finger.location(in: self))
            }

        case .trackpadMoving(let last):
            guard let finger = fingers.first else { return }
            let point = finger.location(in: self)
            moveCursor(from: last, to: point)
            fingerState = .trackpadMoving(last: point)

        case .trackpadDragging(let last):
            guard let finger = fingers.first else { return }
            let point = finger.location(in: self)
            moveCursor(from: last, to: point)
            fingerState = .trackpadDragging(last: point)

        case .scrolling(let last, let moved, let start):
            guard fingers.count >= 2 else { return }
            let center = centroid()
            let dx = center.x - last.x, dy = center.y - last.y
            sendScroll(dx: dx, dy: dy)
            let nowMoved = moved || hypot(dx, dy) > 2
            fingerState = .scrolling(last: center, moved: nowMoved, start: start)

        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches, cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches, cancelled: true)
    }

    private func finish(_ touches: Set<UITouch>, cancelled: Bool) {
        for touch in touches where touch.type == .pencil {
            sendPen(.penUp, touch)
        }

        let ended = touches.filter { $0.type != .pencil }
        guard let lastFinger = ended.first else { return }
        let point = lastFinger.location(in: self)
        fingers.subtract(ended)
        let now = ProcessInfo.processInfo.systemUptime

        switch fingerState {
        case .pending(let start, _):
            cancelLongPress()
            if !cancelled {
                if touchMode == .trackpad {
                    sendNormalized(.down, cursor) // tık, imlecin olduğu yerde
                    sendNormalized(.up, cursor)
                } else {
                    send(.down, start) // tık
                    send(.up, start)
                }
            }
        case .dragging:
            send(.up, point)
        case .trackpadDragging:
            sendNormalized(.up, cursor)
        case .scrolling(_, let moved, let start):
            // Trackpad'de iki parmakla kısa dokunuş = sağ tık.
            if touchMode == .trackpad, !cancelled, !moved, now - start < tapMaxDuration, fingers.isEmpty {
                sendNormalized(.rightClick, cursor)
            }
        default:
            break
        }

        if fingers.isEmpty {
            fingerState = .idle
        } else if case .scrolling = fingerState, fingers.count >= 2 {
            // hâlâ iki parmak var, kaydırmaya devam
        } else if case .scrolling(let last, _, let start) = fingerState {
            // Bir parmak kaldı: kaydırma bitti, ama hemen sağ tık sayma.
            fingerState = .scrolling(last: last, moved: true, start: start)
        } else {
            fingerState = .ignoring
        }
    }

    private func resetFingers() {
        cancelLongPress()
        switch fingerState {
        case .dragging: sendNormalized(.up, cursor)
        case .trackpadDragging: sendNormalized(.up, cursor)
        default: break
        }
        fingerState = .idle
        fingers.removeAll()
    }

    // MARK: - Basılı tutma

    private func scheduleLongPress(_ action: @escaping @MainActor () -> Void) {
        cancelLongPress()
        let delay = longPressDelay
        longPressTask = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            action()
        }
    }

    private func cancelLongPress() {
        longPressTask?.cancel()
        longPressTask = nil
    }

    private func centroid() -> CGPoint {
        guard !fingers.isEmpty else { return .zero }
        var sum = CGPoint.zero
        for finger in fingers {
            let point = finger.location(in: self)
            sum.x += point.x
            sum.y += point.y
        }
        return CGPoint(x: sum.x / CGFloat(fingers.count), y: sum.y / CGFloat(fingers.count))
    }

    // MARK: - Trackpad

    /// Parmağın hareketini imlece uygular. Ekranın kısa kenarı kadar kaydırmak,
    /// hıza göre Mac ekranının yaklaşık yarısı kadar yol aldırır; hızlı hareket daha uzağa gider.
    private func moveCursor(from: CGPoint, to: CGPoint) {
        let dx = to.x - from.x, dy = to.y - from.y
        let reference = max(min(bounds.width, bounds.height), 1)
        let distance = hypot(dx, dy)
        let acceleration = 1 + min(distance / 12, 2) // küçük hareket hassas, büyük hareket hızlı
        let gain = CGFloat(trackpadSpeed) * 0.6 * acceleration / reference

        let size = videoSize()
        let aspect = size.width > 0 && size.height > 0 ? size.width / size.height : 16 / 10
        // Yatay ve dikey hız aynı hissettirsin diye en-boy oranına göre düzelt.
        cursor.x = min(max(cursor.x + dx * gain / aspect, 0), 1)
        cursor.y = min(max(cursor.y + dy * gain, 0), 1)
        // Sürüklemede Mac tarafı sol tuş basılı olduğu için "dragged" olarak gönderir.
        sendNormalized(.move, cursor)
    }

    // MARK: - Kalem havada (hover) ve kalem hareketleri

    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            send(.hover, recognizer.location(in: self))
        case .ended, .cancelled:
            send(.hoverEnd, recognizer.location(in: self))
        default:
            break
        }
    }

    @objc private func handleMenuTap() {
        resetFingers()
        onMenuGesture?()
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        onPencilGesture?(.doubleTap)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        if squeeze.phase == .ended {
            onPencilGesture?(.squeeze)
        }
    }

    /// iOS 17.0–17.4 için (yenisi yoksa çağrılır).
    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        onPencilGesture?(.doubleTap)
    }

    // MARK: - Gönderme

    private func sendPen(_ kind: InputKind, _ touch: UITouch) {
        let point = touch.preciseLocation(in: self)
        var pressure: Float = 0
        if kind != .penUp {
            pressure = touch.maximumPossibleForce > 0
                ? Float(touch.force / touch.maximumPossibleForce)
                : 0.5
        }
        if let position = normalized(point) {
            cursor = CGPoint(x: CGFloat(position.x), y: CGFloat(position.y))
        }
        send(kind, point,
             pressure: pressure,
             altitude: Float(touch.altitudeAngle),
             azimuth: Float(touch.azimuthAngle(in: self)))
    }

    private func send(_ kind: InputKind, _ point: CGPoint,
                      pressure: Float = 0, altitude: Float = 0, azimuth: Float = 0) {
        guard let position = normalized(point) else { return }
        onInput?(Packet.makeInput(kind: kind, x: position.x, y: position.y,
                                  pressure: pressure, altitude: altitude, azimuth: azimuth))
    }

    private func sendNormalized(_ kind: InputKind, _ point: CGPoint) {
        guard videoSize().width > 0 else { return }
        onInput?(Packet.makeInput(kind: kind, x: Float(point.x), y: Float(point.y)))
    }

    private func sendScroll(dx: CGFloat, dy: CGFloat) {
        guard dx != 0 || dy != 0 else { return }
        onInput?(Packet.makeInput(kind: .scroll, x: Float(dx), y: Float(dy)))
    }

    /// Ekrandaki noktayı, görüntünün içinde 0...1 arası konuma çevirir.
    private func normalized(_ point: CGPoint) -> (x: Float, y: Float)? {
        let size = videoSize()
        guard size.width > 0, size.height > 0, bounds.width > 0 else { return nil }
        let rect = AVMakeRect(aspectRatio: size, insideRect: bounds)
        let x = (point.x - rect.minX) / rect.width
        let y = (point.y - rect.minY) / rect.height
        return (Float(min(max(x, 0), 1)), Float(min(max(y, 0), 1)))
    }
}
