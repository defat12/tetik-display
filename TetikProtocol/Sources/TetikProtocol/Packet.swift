//
//  Packet.swift
//  TetikProtocol (Mac ve iPad ortak)
//
//  Mac <-> iPad arasındaki basit paket biçimi:
//  [4 bayt uzunluk (big-endian, tür baytı dahil)] [1 bayt tür] [veri]
//  Bu dosya iki uygulamada da tek kaynak olarak kullanılır.
//

import Foundation

/// iPad'den gelen dokunma / kalem olayının türü.
public enum InputKind: UInt8, Sendable {
    case down = 1       // parmakla basma (sol tık başı)
    case move           // imleç hareketi / sürükleme
    case up             // parmağı kaldırma
    case rightClick     // basılı tutma = sağ tık
    case scroll         // iki parmak kaydırma (x, y = piksel fark)
    case penDown        // kalem değdi
    case penMove        // kalem sürükleniyor
    case penUp          // kalem kalktı
    case hover          // kalem havada / imleç gezdirme
    case hoverEnd       // kalem uzaklaştı
}

public struct InputEvent: Equatable, Sendable {
    public let kind: InputKind
    /// 0...1 arası ekran konumu (scroll'da piksel fark).
    public let x: Float
    public let y: Float
    /// Kalem baskısı 0...1
    public let pressure: Float
    /// Kalem eğimi (radyan): 0 = yatık, π/2 = dik
    public let altitude: Float
    /// Kalem yönü (radyan)
    public let azimuth: Float

    public init(kind: InputKind, x: Float, y: Float,
                pressure: Float = 0, altitude: Float = 0, azimuth: Float = 0) {
        self.kind = kind
        self.x = x
        self.y = y
        self.pressure = pressure
        self.altitude = altitude
        self.azimuth = azimuth
    }
}

/// iPad'e bağlı klavyeden gelen tuş olayı.
public struct KeyEvent: Equatable, Sendable {
    /// Tuşun fiziksel kodu (USB HID Keyboard/Keypad usage, ör. 0x04 = A).
    /// Karakter değil konum gönderilir; harfi Mac'teki klavye düzeni belirler.
    public let usage: UInt16
    /// true = basıldı, false = bırakıldı
    public let isDown: Bool

    public init(usage: UInt16, isDown: Bool) {
        self.usage = usage
        self.isDown = isDown
    }
}

public enum Packet {
    /// iPad uygulamasının dinlediği port.
    public static let port: UInt16 = 7777

    /// Mac -> iPad: H.264 SPS/PPS, her biri [2 bayt uzunluk][bayt] şeklinde arka arkaya.
    public static let parameterSets: UInt8 = 1
    /// Mac -> iPad: AVCC biçiminde (4 bayt uzunluk önekli NAL'lar) bir video karesi.
    public static let videoFrame: UInt8 = 2
    /// iPad -> Mac: ekran boyutu, [4 bayt genişlik][4 bayt yükseklik] piksel (yatay).
    public static let deviceInfo: UInt8 = 3
    /// iPad -> Mac: dokunma / kalem olayı, [1 bayt tür][5 x Float32].
    public static let input: UInt8 = 4
    /// iPad -> Mac: klavye tuşu, [1 bayt: 1 = basıldı, 0 = bırakıldı][2 bayt HID usage].
    public static let key: UInt8 = 5

    public static func make(type: UInt8, payload: Data) -> Data {
        var data = Data(capacity: payload.count + 5)
        var length = UInt32(payload.count + 1).bigEndian
        withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
        data.append(type)
        data.append(payload)
        return data
    }

    public static func makeInput(kind: InputKind, x: Float, y: Float,
                          pressure: Float = 0, altitude: Float = 0, azimuth: Float = 0) -> Data {
        var payload = Data(capacity: 21)
        payload.append(kind.rawValue)
        for value in [x, y, pressure, altitude, azimuth] {
            var bits = value.bitPattern.bigEndian
            withUnsafeBytes(of: &bits) { payload.append(contentsOf: $0) }
        }
        return make(type: input, payload: payload)
    }

    public static func parseInput(_ payload: Data) -> InputEvent? {
        let bytes = Data(payload) // indeksler 0'dan başlasın
        guard bytes.count >= 21, let kind = InputKind(rawValue: bytes[0]) else { return nil }
        func float(_ index: Int) -> Float {
            let bits = bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 1 + index * 4, as: UInt32.self) }.bigEndian
            return Float(bitPattern: bits)
        }
        return InputEvent(kind: kind, x: float(0), y: float(1),
                          pressure: float(2), altitude: float(3), azimuth: float(4))
    }

    public static func makeKey(usage: UInt16, isDown: Bool) -> Data {
        var payload = Data(capacity: 3)
        payload.append(isDown ? 1 : 0)
        var bits = usage.bigEndian
        withUnsafeBytes(of: &bits) { payload.append(contentsOf: $0) }
        return make(type: key, payload: payload)
    }

    public static func parseKey(_ payload: Data) -> KeyEvent? {
        let bytes = Data(payload) // indeksler 0'dan başlasın
        guard bytes.count >= 3 else { return nil }
        let usage = UInt16(bytes[1]) << 8 | UInt16(bytes[2])
        return KeyEvent(usage: usage, isDown: bytes[0] != 0)
    }
}
