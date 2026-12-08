//
//  VirtualDisplay.swift
//  TetikDisplay (Mac)
//
//  iPad/iPhone'un çözünürlüğünde sanal bir monitör oluşturur. Bu nesne yaşadığı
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
    /// macOS'un bu ekran için kullandığı piksel boyutu (yakalama bu boyutta yapılır).
    let backingSize: (width: Int, height: Int)
    private let display: CGVirtualDisplay

    /// - Parameters:
    ///   - pixelWidth/pixelHeight: cihaz ekranının şu anki yöndeki piksel boyutu.
    ///   - scale: yazıların büyüklüğü (Retina / daha fazla alan).
    ///   - refreshRate: 30 / 60 / 120.
    ///   - name: Sistem Ayarları → Ekranlar'da görünen ad.
    ///   - serial: cihaza özel sabit numara; macOS her cihazın yerini ayrı hatırlar.
    init(pixelWidth: Int, pixelHeight: Int, scale: ResolutionScale, refreshRate: Int,
         name: String, ppi: Double, serial: UInt32) throws {
        // "Görünen" boyut (nokta). Retina'da piksel / 2.
        let pointsWide = max(640, Int((Double(pixelWidth) / scale.pointsDivisor).rounded()))
        let pointsHigh = max(400, Int((Double(pixelHeight) / scale.pointsDivisor).rounded()))
        let hiDPI = scale != .mostSpace
        let backingWide = hiDPI ? pointsWide * 2 : pointsWide
        let backingHigh = hiDPI ? pointsHigh * 2 : pointsHigh

        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.setDispatchQueue(DispatchQueue.main)
        descriptor.name = name
        descriptor.maxPixelsWide = UInt32(max(backingWide, pixelWidth))
        descriptor.maxPixelsHigh = UInt32(max(backingHigh, pixelHeight))

        // Fiziksel boyut macOS'un ölçeklemesini etkiler.
        descriptor.sizeInMillimeters = CGSize(
            width: Double(pixelWidth) / ppi * 25.4,
            height: Double(pixelHeight) / ppi * 25.4
        )
        // Sabit kimlik: macOS ekran yerleşimini (sağda/solda) hatırlasın.
        descriptor.vendorID = 0x7E7D
        descriptor.productID = 0x7E71
        descriptor.serialNum = serial

        guard let newDisplay = CGVirtualDisplay(descriptor: descriptor) else {
            throw VirtualDisplayError.createFailed
        }

        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = hiDPI ? 1 : 0
        settings.modes = [
            CGVirtualDisplayMode(width: UInt(pointsWide), height: UInt(pointsHigh),
                                 refreshRate: CGFloat(refreshRate)),
        ]
        guard newDisplay.apply(settings) else {
            throw VirtualDisplayError.settingsFailed
        }

        display = newDisplay
        displayID = newDisplay.displayID
        backingSize = (backingWide, backingHigh)
    }

    /// Cihaz kimliğinden sabit bir seri numarası (FNV-1a). `hashValue` her açılışta değişir.
    nonisolated static func serial(for deviceID: String) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        for byte in deviceID.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return max(hash, 1)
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

    /// Ekranı ana ekranın (ve diğer ekranların) sağına / soluna / üstüne / altına koyar.
    static func place(_ displayID: CGDirectDisplayID, _ placement: DisplayPlacement) {
        guard placement != .keep else { return }
        let main = CGDisplayBounds(CGMainDisplayID())
        let size = CGDisplayBounds(displayID).size

        // Diğer ekranların toplam alanı: yeni ekran hepsinin dışına konur.
        var union = CGRect.null
        for id in onlineDisplays() where id != displayID {
            union = union.union(CGDisplayBounds(id))
        }
        if union.isNull { union = main }

        let origin: CGPoint
        switch placement {
        case .right: origin = CGPoint(x: union.maxX, y: main.midY - size.height / 2)
        case .left: origin = CGPoint(x: union.minX - size.width, y: main.midY - size.height / 2)
        case .above: origin = CGPoint(x: main.midX - size.width / 2, y: union.minY - size.height)
        case .below: origin = CGPoint(x: main.midX - size.width / 2, y: union.maxY)
        case .keep: return
        }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return }
        CGConfigureDisplayOrigin(config, displayID, Int32(origin.x.rounded()), Int32(origin.y.rounded()))
        CGCompleteDisplayConfiguration(config, .forSession)
    }

    static func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &displays, &count)
        return Array(displays.prefix(Int(count)))
    }

    static func isOnline(_ displayID: CGDirectDisplayID) -> Bool {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &displays, &count)
        return displays.prefix(Int(count)).contains(displayID)
    }
}
