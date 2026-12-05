//
//  ContentView.swift
//  TetikDisplayPad (iPad)
//

import SwiftUI
import AVFoundation
import TetikProtocol

struct ContentView: View {
    @State private var model = ReceiverModel()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VideoLayerView(renderer: model.renderer) { packet in
                model.sendInput(packet)
            }
            .ignoresSafeArea()

            if !model.hasVideo {
                VStack(spacing: 14) {
                    Image(systemName: "cable.connector")
                        .font(.system(size: 56))
                    Text("Tetik Display")
                        .font(.largeTitle.bold())
                    Text(model.status)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .foregroundStyle(.white)
                .padding(40)
                .allowsHitTesting(false)
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all) // kenar kaydırmaları önce uygulamaya gelsin
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true // ekran kararmasın
            model.start()
        }
    }
}

@MainActor
@Observable
final class ReceiverModel {
    var status = "iPad'i Mac'e USB-C kabloyla bağla. Mac'te Tetik Display çalışıyorsa görüntü kendiliğinden gelecek."
    var hasVideo = false

    @ObservationIgnored let renderer = H264Renderer()
    @ObservationIgnored private let receiver = StreamReceiver()
    @ObservationIgnored private var started = false

    func sendInput(_ packet: Data) {
        guard hasVideo else { return }
        receiver.send(packet)
    }

    func start() {
        guard !started else { return }
        started = true

        let renderer = self.renderer

        // Ekranın gerçek piksel boyutu, yatay olarak (uzun kenar genişlik).
        let native = UIScreen.main.nativeBounds.size
        receiver.screenWidth = UInt32(max(native.width, native.height))
        receiver.screenHeight = UInt32(min(native.width, native.height))

        receiver.onParameterSets = { sets in
            renderer.updateFormat(parameterSets: sets)
        }
        receiver.onVideoFrame = { frame in
            renderer.enqueue(frame)
        }
        receiver.onConnectionChanged = { [weak self] connected in
            if connected { renderer.reset() }
            Task { @MainActor in
                guard let self else { return }
                if connected {
                    self.status = "Mac'e bağlandı, görüntü bekleniyor..."
                } else {
                    self.hasVideo = false
                    self.status = "Bağlantı koptu. Mac'te Tetik Display çalışıyor mu?"
                }
            }
        }
        renderer.onFirstFrame = { [weak self] in
            Task { @MainActor in self?.hasVideo = true }
        }

        receiver.start()
    }
}

/// Görüntüyü gösterir ve dokunuşları yakalar.
struct VideoLayerView: UIViewRepresentable {
    let renderer: H264Renderer
    let onInput: (Data) -> Void

    func makeUIView(context: Context) -> TouchVideoView {
        let view = TouchVideoView()
        view.backgroundColor = .black
        renderer.attach(view.displayLayer)
        let renderer = self.renderer
        view.videoSize = { renderer.currentVideoSize }
        view.onInput = onInput
        return view
    }

    func updateUIView(_ uiView: TouchVideoView, context: Context) {
        uiView.onInput = onInput
    }
}

/// Parmak:
///  - dokun = tık, hızlı iki dokunuş = çift tık
///  - dokun ve sürükle = tutup sürükleme
///  - basılı tut = sağ tık
///  - iki parmakla kaydır = scroll
/// Apple Pencil: baskı ve eğim bilgisiyle çizim; havada gezdirme = imleç hareketi.
/// Klavye: iPad'e bağlı klavyedeki tuşlar fiziksel kodlarıyla Mac'e gider.
final class TouchVideoView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

    var displayLayer: AVSampleBufferDisplayLayer {
        // layerClass yukarıda ayarlandığı için bu dönüşüm her zaman başarılı.
        layer as! AVSampleBufferDisplayLayer
    }

    var videoSize: () -> CGSize = { .zero }
    var onInput: ((Data) -> Void)?

    private enum FingerState {
        case idle
        case pending(start: CGPoint)   // dokundu, henüz karar verilmedi
        case dragging                  // sol tuş basılı sürükleniyor
        case longPressed               // sağ tık gönderildi
        case scrolling(last: CGPoint)  // iki parmak kaydırma
        case ignoring                  // diğer parmaklar kalkana kadar bekle
    }

    private var fingerState = FingerState.idle
    private var fingers = Set<UITouch>()
    private var longPressTask: Task<Void, Never>?

    /// Mac'e "basıldı" gönderilmiş, henüz bırakılmamış tuşlar (HID usage).
    private var pressedKeys = Set<UInt16>()

    private let dragThreshold: CGFloat = 10
    private let longPressDelay: Duration = .milliseconds(550)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:))))
        // Uygulama arka plana geçerse "bırakıldı" olayları gelmeyebilir; Mac'te tuş takılı kalmasın.
        NotificationCenter.default.addObserver(self, selector: #selector(releaseAllKeys),
                                               name: UIApplication.willResignActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) kullanılmıyor")
    }

    // MARK: - Klavye

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { becomeFirstResponder() } // klavye olayları bu görünüme gelsin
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

        switch (fingers.count, fingerState) {
        case (1, .idle):
            let point = newFingers.first!.location(in: self)
            fingerState = .pending(start: point)
            send(.move, point) // imleci parmağın altına getir
            scheduleLongPress(at: point)

        case (2, .pending), (2, .dragging), (2, .idle):
            cancelLongPress()
            if case .dragging = fingerState, let any = fingers.first {
                send(.up, any.location(in: self))
            }
            fingerState = .scrolling(last: centroid())

        default:
            cancelLongPress()
            if case .scrolling = fingerState { break }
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
        case .pending(let start):
            guard let finger = fingers.first else { return }
            let point = finger.location(in: self)
            if hypot(point.x - start.x, point.y - start.y) > dragThreshold {
                cancelLongPress()
                send(.down, start)
                send(.move, point)
                fingerState = .dragging
            }

        case .dragging:
            if let finger = fingers.first {
                send(.move, finger.location(in: self))
            }

        case .scrolling(let last):
            guard fingers.count >= 2 else { return }
            let center = centroid()
            sendScroll(dx: center.x - last.x, dy: center.y - last.y)
            fingerState = .scrolling(last: center)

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

        switch fingerState {
        case .pending(let start):
            cancelLongPress()
            if !cancelled {
                send(.down, start) // tık
                send(.up, start)
            }
        case .dragging:
            send(.up, point)
        default:
            break
        }

        if fingers.isEmpty {
            fingerState = .idle
        } else if case .scrolling = fingerState, fingers.count >= 2 {
            // hâlâ iki parmak var, kaydırmaya devam
        } else {
            fingerState = .ignoring
        }
    }

    // MARK: - Basılı tutma = sağ tık

    private func scheduleLongPress(at point: CGPoint) {
        cancelLongPress()
        let delay = longPressDelay
        longPressTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, case .pending = self.fingerState else { return }
            self.send(.rightClick, point)
            self.fingerState = .longPressed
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

    // MARK: - Kalem havada (hover)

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

    // MARK: - Gönderme

    private func sendPen(_ kind: InputKind, _ touch: UITouch) {
        let point = touch.preciseLocation(in: self)
        var pressure: Float = 0
        if kind != .penUp {
            pressure = touch.maximumPossibleForce > 0
                ? Float(touch.force / touch.maximumPossibleForce)
                : 0.5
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
