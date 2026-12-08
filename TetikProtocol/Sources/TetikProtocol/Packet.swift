//
//  Packet.swift
//  TetikProtocol (Mac ve iPad ortak)
//
//  Mac <-> iPad/iPhone arasındaki basit paket biçimi:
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
    /// iPad/iPhone -> Mac: `DeviceHello` (JSON). `deviceInfo`nun yerini alır.
    public static let hello: UInt8 = 6
    /// Mac -> iPad/iPhone: `StreamInfo` (JSON).
    public static let streamInfo: UInt8 = 7
    /// Mac -> iPad/iPhone: HEVC VPS/SPS/PPS, `parameterSets` ile aynı biçimde.
    public static let hevcParameterSets: UInt8 = 8
    /// Her iki yön: gecikme ölçümü. [8 bayt zaman damgası]; alan taraf aynısını `pong` ile geri yollar.
    public static let ping: UInt8 = 9
    public static let pong: UInt8 = 10
    /// Mac -> iPad/iPhone: ses. [4 bayt örnekleme hızı][1 bayt kanal][Int16 PCM, araya girmeli (interleaved), little-endian]
    public static let audio: UInt8 = 11

    /// Bu sürümün protokol numarası (DeviceHello.protocolVersion).
    public static let protocolVersion = 3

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

    // MARK: - JSON mesajlar

    public static func makeJSON<T: Encodable>(type: UInt8, _ value: T) -> Data? {
        guard let payload = try? JSONEncoder().encode(value) else { return nil }
        return make(type: type, payload: payload)
    }

    public static func parseJSON<T: Decodable>(_ type: T.Type, _ payload: Data) -> T? {
        try? JSONDecoder().decode(type, from: Data(payload))
    }

    // MARK: - Ses

    public static func makeAudio(sampleRate: UInt32, channels: UInt8, pcm: Data) -> Data {
        var payload = Data(capacity: pcm.count + 5)
        var rate = sampleRate.bigEndian
        withUnsafeBytes(of: &rate) { payload.append(contentsOf: $0) }
        payload.append(channels)
        payload.append(pcm)
        return make(type: audio, payload: payload)
    }

    /// (örnekleme hızı, kanal sayısı, PCM verisi)
    public static func parseAudio(_ payload: Data) -> (sampleRate: UInt32, channels: UInt8, pcm: Data)? {
        let bytes = Data(payload)
        guard bytes.count >= 5 else { return nil }
        let rate = bytes.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.bigEndian
        let channels = bytes[4]
        guard rate > 0, channels > 0 else { return nil }
        return (rate, channels, bytes.subdata(in: 5..<bytes.count))
    }

    // MARK: - Ping / pong

    public static func makePing(type: UInt8 = ping, timestamp: UInt64) -> Data {
        var payload = Data(capacity: 8)
        var bits = timestamp.bigEndian
        withUnsafeBytes(of: &bits) { payload.append(contentsOf: $0) }
        return make(type: type, payload: payload)
    }

    public static func parseTimestamp(_ payload: Data) -> UInt64? {
        let bytes = Data(payload)
        guard bytes.count >= 8 else { return nil }
        return bytes.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }.bigEndian
    }

    // MARK: - Parametre setleri (SPS/PPS, HEVC'de VPS/SPS/PPS)

    public static func makeParameterSets(_ sets: [Data], codec: VideoCodec) -> Data {
        var payload = Data()
        for set in sets {
            var length = UInt16(set.count).bigEndian
            withUnsafeBytes(of: &length) { payload.append(contentsOf: $0) }
            payload.append(set)
        }
        return make(type: codec == .hevc ? hevcParameterSets : parameterSets, payload: payload)
    }

    public static func parseParameterSets(_ payload: Data) -> [Data] {
        let bytes = Data(payload)
        var sets: [Data] = []
        var index = 0
        while index + 2 <= bytes.count {
            let size = Int(bytes[index]) << 8 | Int(bytes[index + 1])
            index += 2
            guard index + size <= bytes.count else { break }
            sets.append(bytes.subdata(in: index..<(index + size)))
            index += size
        }
        return sets
    }

    public static func parseKey(_ payload: Data) -> KeyEvent? {
        let bytes = Data(payload) // indeksler 0'dan başlasın
        guard bytes.count >= 3 else { return nil }
        let usage = UInt16(bytes[1]) << 8 | UInt16(bytes[2])
        return KeyEvent(usage: usage, isDown: bytes[0] != 0)
    }
}
