//
//  VirtualDisplay.swift
//  TetikDisplay (Mac)
//
//  iPad'in çözünürlüğünde sanal bir monitör oluşturur. Bu nesne yaşadığı
//  sürece macOS'ta gerçek bir ekran takılıymış gibi görünür; nesne silinince
//  ekran da kaybolur ve pencereler diğer ekrana döner.
//

import Foundation
import CoreGraphics

nonisolated enum VirtualDisplayError: LocalizedError {
    case createFailed
    case settingsFailed

    var errorDescription: String? {
        switch self {
        case .createFailed: return "Sanal ekran oluşturulamadı."
        case .settingsFailed: return "Sanal ekran çözünürlüğü ayarlanamadı."
        }
    }
}

@MainActor
final class VirtualDisplay {
    let displayID: CGDirectDisplayID
    private let display: CGVirtualDisplay

    /// - Parameters: iPad ekranının gerçek piksel boyutu (yatay).
    init(pixelWidth: Int, pixelHeight: Int) throws {
        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.setDispatchQueue(DispatchQueue.main)
        descriptor.name = "Tetik Display (iPad)"
        descriptor.maxPixelsWide = UInt32(pixelWidth)
        descriptor.maxPixelsHigh = UInt32(pixelHeight)

        // iPad'ler yaklaşık 264 ppi; fiziksel boyut macOS'un ölçeklemesini etkiler.
        let ppi = 264.0
        descriptor.sizeInMillimeters = CGSize(
            width: Double(pixelWidth) / ppi * 25.4,
            height: Double(pixelHeight) / ppi * 25.4
        )
        // Sabit kimlik: macOS ekran yerleşimini (sağda/solda) hatırlasın.
        descriptor.vendorID = 0x7E7D
        descriptor.productID = 0x7E71
        descriptor.serialNum = 0x0001

        guard let newDisplay = CGVirtualDisplay(descriptor: descriptor) else {
            throw VirtualDisplayError.createFailed
        }

        // Retina (HiDPI): iPad'deki gibi keskin görüntü, yarı boyutta "görünen" alan.
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = 1
        settings.modes = [
            CGVirtualDisplayMode(width: UInt(pixelWidth / 2), height: UInt(pixelHeight / 2), refreshRate: 60),
        ]
        guard newDisplay.apply(settings) else {
            throw VirtualDisplayError.settingsFailed
        }

        display = newDisplay
        displayID = newDisplay.displayID
    }
}

/// Ekran yerleşimi yardımcıları.
@MainActor
enum DisplayArranger {
    /// Verilen ekranı ana ekran yapar (menü çubuğu ve Dock oraya geçer).
    /// Tüm ekranları birlikte kaydırır, böylece aradaki yerleşim bozulmaz.
    static func makeMain(_ displayID: CGDirectDisplayID) {
        let target = CGDisplayBounds(displayID)
        guard target.origin != .zero else { return }

        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &displays, &count)

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return }
        for id in displays.prefix(Int(count)) {
            let bounds = CGDisplayBounds(id)
            CGConfigureDisplayOrigin(
                config, id,
                Int32(bounds.origin.x - target.origin.x),
                Int32(bounds.origin.y - target.origin.y)
            )
        }
        CGCompleteDisplayConfiguration(config, .forSession)
    }

    static func isOnline(_ displayID: CGDirectDisplayID) -> Bool {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &displays, &count)
        return displays.prefix(Int(count)).contains(displayID)
    }
}
