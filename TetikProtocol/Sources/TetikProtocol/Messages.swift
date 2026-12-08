//
//  Messages.swift
//  TetikProtocol (Mac ve iPad/iPhone ortak)
//
//  JSON ile taşınan, zamanla alan eklenebilecek mesajlar.
//  Yeni alanlar her zaman isteğe bağlı (varsayılanlı) eklenmeli ki
//  eski sürümle konuşurken çözme hatası olmasın.
//

import Foundation

/// Bonjour (Wi‑Fi) hizmet türü. iPad/iPhone bunu yayınlar, Mac arar.
public enum Discovery {
    public static let serviceType = "_tetikdisplay._tcp"
    /// TXT kaydında cihazın kalıcı kimliği.
    public static let idKey = "id"
    /// TXT kaydında cihaz türü ("ipad" / "iphone").
    public static let kindKey = "kind"
}

public enum DeviceKind: String, Codable, Sendable {
    case ipad
    case iphone

    /// Yaklaşık piksel yoğunluğu; macOS ekranın fiziksel boyutunu buradan hesaplar.
    public var approximatePPI: Double {
        switch self {
        case .ipad: return 264
        case .iphone: return 460
        }
    }
}

public enum VideoCodec: String, Codable, CaseIterable, Sendable {
    case h264
    case hevc
}

/// iPad/iPhone -> Mac: "ben buyum" mesajı. Bağlanınca, ekran döndüğünde,
/// düşük güç modu ya da pil durumu değiştiğinde yeniden gönderilir.
public struct DeviceHello: Codable, Equatable, Sendable {
    /// Protokol sürümü (bu yapı ilk kez 2'de geldi; 1 = eski `deviceInfo` paketi).
    public var protocolVersion: Int
    /// Cihazın kalıcı kimliği (identifierForVendor).
    public var id: String
    /// Kullanıcıya gösterilecek ad.
    public var name: String
    public var kind: DeviceKind
    /// Şu anki yönde ekranın piksel boyutu (yatayda genişlik > yükseklik).
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Ekranın en yüksek yenileme hızı (ProMotion = 120).
    public var maxFPS: Int
    /// Donanımsal HEVC (H.265) çözebiliyor mu?
    public var supportsHEVC: Bool
    /// iPad/iPhone düşük güç modunda mı? Mac kare hızını düşürür.
    public var lowPowerMode: Bool
    /// 0...1, bilinmiyorsa nil.
    public var batteryLevel: Float?
    public var isCharging: Bool
    /// Cihaz Mac'in sesini çalmak istiyor mu? (protokol 3+, eski sürümlerde yok = nil)
    public var wantsAudio: Bool?

    public init(protocolVersion: Int = Packet.protocolVersion, id: String, name: String, kind: DeviceKind,
                pixelWidth: Int, pixelHeight: Int, maxFPS: Int = 60, supportsHEVC: Bool = false,
                lowPowerMode: Bool = false, batteryLevel: Float? = nil, isCharging: Bool = false,
                wantsAudio: Bool? = nil) {
        self.protocolVersion = protocolVersion
        self.id = id
        self.name = name
        self.kind = kind
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.maxFPS = maxFPS
        self.supportsHEVC = supportsHEVC
        self.lowPowerMode = lowPowerMode
        self.batteryLevel = batteryLevel
        self.isCharging = isCharging
        self.wantsAudio = wantsAudio
    }

    /// Mac'in sanal ekranı yeniden kurmasını gerektiren alanlar değişti mi?
    public func needsNewStream(comparedTo other: DeviceHello) -> Bool {
        pixelWidth != other.pixelWidth
            || pixelHeight != other.pixelHeight
            || maxFPS != other.maxFPS
            || supportsHEVC != other.supportsHEVC
            || lowPowerMode != other.lowPowerMode
    }
}

/// Mac -> iPad/iPhone: başlayan yayının özellikleri (bilgi ekranı için).
public struct StreamInfo: Codable, Equatable, Sendable {
    public var codec: VideoCodec
    public var width: Int
    public var height: Int
    public var fps: Int
    /// Hedef bit hızı (bit/sn).
    public var bitRate: Int
    /// "extend" / "mirror"
    public var mode: String

    public init(codec: VideoCodec, width: Int, height: Int, fps: Int, bitRate: Int, mode: String) {
        self.codec = codec
        self.width = width
        self.height = height
        self.fps = fps
        self.bitRate = bitRate
        self.mode = mode
    }
}

/// Kısayol çubuğu ve Apple Pencil hareketleri için hazır tuş kombinasyonları.
/// Tuşlar HID usage kodlarıyla gönderilir (bkz. `KeyEvent`).
public struct KeyCombo: Codable, Equatable, Hashable, Sendable {
    public var modifiers: [UInt16]
    public var key: UInt16

    public init(modifiers: [UInt16] = [], key: UInt16) {
        self.modifiers = modifiers
        self.key = key
    }

    // HID değiştirici kodları
    public static let control: UInt16 = 0xE0
    public static let shift: UInt16 = 0xE1
    public static let option: UInt16 = 0xE2
    public static let command: UInt16 = 0xE3

    /// Basma/bırakma sırasıyla gönderilecek paketler:
    /// değiştiriciler ↓, tuş ↓, tuş ↑, değiştiriciler ↑ (ters sırada).
    public func packets() -> [Data] {
        var result: [Data] = []
        for modifier in modifiers { result.append(Packet.makeKey(usage: modifier, isDown: true)) }
        result.append(Packet.makeKey(usage: key, isDown: true))
        result.append(Packet.makeKey(usage: key, isDown: false))
        for modifier in modifiers.reversed() { result.append(Packet.makeKey(usage: modifier, isDown: false)) }
        return result
    }
}
