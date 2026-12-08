//
//  ScreenCapturer.swift
//  TetikDisplay (Mac)
//
//  ScreenCaptureKit ile seçilen ekranı (sanal cihaz ekranı ya da ana ekran) yakalar.
//

import Foundation
import ScreenCaptureKit
import CoreMedia
import CoreGraphics

nonisolated enum CaptureError: LocalizedError {
    case noDisplay

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "Yakalanacak ekran bulunamadı."
        }
    }
}

nonisolated final class ScreenCapturer: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    /// Her tam kare için çağrılır (yakalama kuyruğunda).
    var onFrame: (@Sendable (CMSampleBuffer) -> Void)?

    private var stream: SCStream?
    private let queue = DispatchQueue(label: "tetik.capture", qos: .userInteractive)

    /// Yakalamayı başlatır ve kodlayıcı için piksel boyutunu döndürür.
    /// - Parameters:
    ///   - fitting: görüntü bu boyuta sığacak şekilde küçültülür (cihazın ekranı).
    ///     Gerekenden büyük kare göndermek sadece bant genişliği harcar.
    ///   - fps: en yüksek kare hızı.
    func start(displayID: CGDirectDisplayID, fitting target: (width: Int, height: Int),
               fps: Int) async throws -> (width: Int, height: Int) {
        await stop()

        // Yeni oluşturulan sanal ekranın listede görünmesi biraz sürebilir.
        var found: SCDisplay?
        for _ in 0..<20 {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            found = content.displays.first { $0.displayID == displayID }
            if found != nil { break }
            try await Task.sleep(for: .milliseconds(250))
        }
        guard let display = found else { throw CaptureError.noDisplay }

        // Ekranın gerçek piksel çözünürlüğü (Retina ise 2x).
        var sourceWidth = display.width
        var sourceHeight = display.height
        if let mode = CGDisplayCopyDisplayMode(display.displayID) {
            sourceWidth = mode.pixelWidth
            sourceHeight = mode.pixelHeight
        }

        // En-boy oranını koruyarak hedefe sığdır (büyütme yok).
        let scale = min(1, min(Double(target.width) / Double(max(sourceWidth, 1)),
                               Double(target.height) / Double(max(sourceHeight, 1))))
        var pixelWidth = Int(Double(sourceWidth) * scale)
        var pixelHeight = Int(Double(sourceHeight) * scale)
        // Kodlayıcılar için çift sayı olmalı.
        pixelWidth -= pixelWidth % 2
        pixelHeight -= pixelHeight % 2

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.width = pixelWidth
        config.height = pixelHeight
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(fps, 1)))
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.queueDepth = 5
        config.showsCursor = true

        let newStream = SCStream(filter: filter, configuration: config, delegate: self)
        try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await newStream.startCapture()
        stream = newStream

        return (pixelWidth, pixelHeight)
    }

    func stop() async {
        guard let current = stream else { return }
        stream = nil
        try? await current.stopCapture()
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }

        // Sadece içeriği değişmiş "tam" kareleri gönder.
        guard
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
            let rawStatus = attachments.first?[.status] as? Int,
            let status = SCFrameStatus(rawValue: rawStatus),
            status == .complete
        else { return }

        onFrame?(sampleBuffer)
    }

    // MARK: - SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("Ekran yakalama durdu: \(error.localizedDescription)")
    }
}
