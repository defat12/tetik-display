//
//  StreamSettings.swift
//  TetikDisplay (Mac)
//
//  Kullanıcının seçtiği görüntü / bağlantı ayarları ve kaydedilmesi.
//

import Foundation
import Observation
import TetikProtocol

nonisolated enum DisplayMode: String, CaseIterable, Identifiable, Sendable {
    case extend
    case mirror

    var id: String { rawValue }
    var title: String {
        switch self {
        case .extend: return "İkinci ekran"
        case .mirror: return "Ayna"
        }
    }
}

/// Sanal ekranın ana ekrana göre konumu.
nonisolated enum DisplayPlacement: String, CaseIterable, Identifiable, Sendable {
    case keep
    case right
    case left
    case above
    case below

    var id: String { rawValue }
    var title: String {
        switch self {
        case .keep: return "macOS hatırlasın"
        case .right: return "Sağda"
        case .left: return "Solda"
        case .above: return "Üstte"
        case .below: return "Altta"
        }
    }
}

/// Sanal ekranın "görünen" boyutu. Piksel sayısı hep cihazınki kadar kalır,
/// değişen yazıların ve pencerelerin büyüklüğü.
nonisolated enum ResolutionScale: String, CaseIterable, Identifiable, Sendable {
    case retina      // 2x: cihazdaki gibi keskin, büyük yazı
    case moreSpace   // 1.5x: daha fazla alan
    case mostSpace   // 1x: en fazla alan, küçük yazı

    var id: String { rawValue }
    var title: String {
        switch self {
        case .retina: return "Retina (büyük yazı)"
        case .moreSpace: return "Daha fazla alan"
        case .mostSpace: return "En fazla alan"
        }
    }

    /// Bir "nokta" kaç cihaz pikseline denk gelir.
    var pointsDivisor: Double {
        switch self {
        case .retina: return 2
        case .moreSpace: return 1.5
        case .mostSpace: return 1
        }
    }
}

nonisolated enum FrameRateSetting: Int, CaseIterable, Identifiable, Sendable {
    case fps30 = 30
    case fps60 = 60
    case fps120 = 120

    var id: Int { rawValue }
    var title: String { "\(rawValue) FPS" }
}

nonisolated enum QualityPreset: String, CaseIterable, Identifiable, Sendable {
    case saver
    case balanced
    case high
    case max

    var id: String { rawValue }
    var title: String {
        switch self {
        case .saver: return "Tasarruf"
        case .balanced: return "Dengeli"
        case .high: return "Yüksek"
        case .max: return "En iyi"
        }
    }

    /// 60 FPS için hedef bit hızı (Mbit/s). Kare hızıyla orantılı ölçeklenir.
    var megabitsAt60: Double {
        switch self {
        case .saver: return 8
        case .balanced: return 18
        case .high: return 30
        case .max: return 50
        }
    }
}

nonisolated enum CodecSetting: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case h264
    case hevc

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Otomatik"
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        }
    }
}

/// Bir yayın için hesaplanmış, değişmez ayarlar.
nonisolated struct StreamParameters: Equatable, Sendable {
    var mode: DisplayMode
    var scale: ResolutionScale
    var fps: Int
    var bitRate: Int
    var codec: VideoCodec
    var placement: DisplayPlacement
}

@MainActor
@Observable
final class StreamSettings {
    var mode: DisplayMode { didSet { save(mode.rawValue, Keys.mode) } }
    var placement: DisplayPlacement { didSet { save(placement.rawValue, Keys.placement) } }
    var scale: ResolutionScale { didSet { save(scale.rawValue, Keys.scale) } }
    var frameRate: FrameRateSetting { didSet { save(frameRate.rawValue, Keys.fps) } }
    var quality: QualityPreset { didSet { save(quality.rawValue, Keys.quality) } }
    var codec: CodecSetting { didSet { save(codec.rawValue, Keys.codec) } }
    /// Bağlantı tıkanınca bit hızını kendiliğinden düşür.
    var adaptiveBitRate: Bool { didSet { save(adaptiveBitRate, Keys.adaptive) } }
    var useAsMainDisplay: Bool { didSet { save(useAsMainDisplay, Keys.useAsMain) } }
    var wifiEnabled: Bool { didSet { save(wifiEnabled, Keys.wifi) } }
    /// Mac'in sesini bağlı iPad/iPhone'a gönder.
    var audioEnabled: Bool { didSet { save(audioEnabled, Keys.audio) } }
    /// Cihaz bağlanınca Mac'in ses çıkışını kendiliğinden "Tetik Display" yap.
    var autoSwitchOutput: Bool { didSet { save(autoSwitchOutput, Keys.autoSwitchOutput) } }
    /// Wi‑Fi'de otomatik bağlanılmasına izin verilen cihaz kimlikleri.
    private(set) var trustedDeviceIDs: Set<String>

    /// Bir ayar değişince çağrılır (anahtar adıyla). StreamController dinler.
    @ObservationIgnored var onChange: ((String) -> Void)?

    enum Keys {
        static let mode = "displayMode"
        static let placement = "placement"
        static let scale = "resolutionScale"
        static let fps = "frameRate"
        static let quality = "quality"
        static let codec = "codec"
        static let adaptive = "adaptiveBitRate"
        static let useAsMain = "useAsMainDisplay"
        static let wifi = "wifiEnabled"
        static let trusted = "trustedDeviceIDs"
        static let audio = "audioEnabled"
        static let autoSwitchOutput = "autoSwitchAudioOutput"
    }

    init() {
        let d = UserDefaults.standard
        mode = DisplayMode(rawValue: d.string(forKey: Keys.mode) ?? "") ?? .extend
        placement = DisplayPlacement(rawValue: d.string(forKey: Keys.placement) ?? "") ?? .keep
        scale = ResolutionScale(rawValue: d.string(forKey: Keys.scale) ?? "") ?? .retina
        frameRate = FrameRateSetting(rawValue: d.integer(forKey: Keys.fps)) ?? .fps60
        quality = QualityPreset(rawValue: d.string(forKey: Keys.quality) ?? "") ?? .high
        codec = CodecSetting(rawValue: d.string(forKey: Keys.codec) ?? "") ?? .automatic
        adaptiveBitRate = d.object(forKey: Keys.adaptive) as? Bool ?? true
        useAsMainDisplay = d.bool(forKey: Keys.useAsMain)
        wifiEnabled = d.object(forKey: Keys.wifi) as? Bool ?? true
        audioEnabled = d.object(forKey: Keys.audio) as? Bool ?? true
        autoSwitchOutput = d.object(forKey: Keys.autoSwitchOutput) as? Bool ?? true
        trustedDeviceIDs = Set(d.stringArray(forKey: Keys.trusted) ?? [])
    }

    func trust(_ id: String) {
        trustedDeviceIDs.insert(id)
        save(Array(trustedDeviceIDs), Keys.trusted)
    }

    func forget(_ id: String) {
        trustedDeviceIDs.remove(id)
        save(Array(trustedDeviceIDs), Keys.trusted)
    }

    /// Bu cihaz ve bağlantı için kullanılacak yayın ayarları.
    func parameters(for hello: DeviceHello, transport: TransportKind) -> StreamParameters {
        var fps = min(frameRate.rawValue, max(hello.maxFPS, 30))
        if hello.lowPowerMode { fps = min(fps, 30) } // cihazın pili için

        let wantsHEVC: Bool
        switch codec {
        case .automatic: wantsHEVC = hello.supportsHEVC   // aynı kalitede daha az bant
        case .h264: wantsHEVC = false
        case .hevc: wantsHEVC = hello.supportsHEVC
        }

        var megabits = quality.megabitsAt60 * Double(fps) / 60
        if wantsHEVC { megabits *= 0.7 }
        if transport == .wifi { megabits = min(megabits, 35) } // çoğu ev ağı için güvenli üst sınır

        return StreamParameters(
            mode: mode,
            scale: scale,
            fps: fps,
            bitRate: Int(megabits * 1_000_000),
            codec: wantsHEVC ? .hevc : .h264,
            placement: placement
        )
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
        onChange?(key)
    }
}
