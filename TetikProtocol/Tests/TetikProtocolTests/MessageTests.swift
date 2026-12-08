//
//  MessageTests.swift
//  TetikProtocolTests
//

import Foundation
import Testing
@testable import TetikProtocol

struct MessageTests {
    @Test func helloRoundTrip() throws {
        let hello = DeviceHello(id: "ABC", name: "iPhone", kind: .iphone,
                                pixelWidth: 2556, pixelHeight: 1179, maxFPS: 120,
                                supportsHEVC: true, lowPowerMode: false,
                                batteryLevel: 0.8, isCharging: true)
        let packet = try #require(Packet.makeJSON(type: Packet.hello, hello))
        #expect(packet[4] == Packet.hello)
        let decoded = try #require(Packet.parseJSON(DeviceHello.self, packet.dropFirst(5)))
        #expect(decoded == hello)
        #expect(decoded.protocolVersion == Packet.protocolVersion)
    }

    @Test func helloNeedsNewStreamOnlyForStreamFields() {
        let base = DeviceHello(id: "A", name: "iPad", kind: .ipad, pixelWidth: 2360, pixelHeight: 1640)
        var battery = base
        battery.batteryLevel = 0.1
        #expect(!battery.needsNewStream(comparedTo: base))

        var rotated = base
        rotated.pixelWidth = 1640
        rotated.pixelHeight = 2360
        #expect(rotated.needsNewStream(comparedTo: base))
    }

    @Test func streamInfoRoundTrip() throws {
        let info = StreamInfo(codec: .hevc, width: 2732, height: 2048, fps: 120, bitRate: 30_000_000, mode: "extend")
        let packet = try #require(Packet.makeJSON(type: Packet.streamInfo, info))
        #expect(Packet.parseJSON(StreamInfo.self, packet.dropFirst(5)) == info)
    }

    @Test func pingRoundTrip() throws {
        let packet = Packet.makePing(timestamp: 0x0102_0304_0506_0708)
        #expect(packet.count == 4 + 1 + 8)
        #expect(packet[4] == Packet.ping)
        #expect(Packet.parseTimestamp(packet.dropFirst(5)) == 0x0102_0304_0506_0708)
        #expect(Packet.parseTimestamp(Data([1, 2, 3])) == nil)
    }

    @Test(arguments: [VideoCodec.h264, .hevc])
    func parameterSetsRoundTrip(codec: VideoCodec) throws {
        let sets = [Data([0x67, 1, 2, 3]), Data([0x68, 9]), Data()]
        let packet = Packet.makeParameterSets(sets, codec: codec)
        #expect(packet[4] == (codec == .hevc ? Packet.hevcParameterSets : Packet.parameterSets))
        #expect(Packet.parseParameterSets(packet.dropFirst(5)) == sets)
    }

    @Test func keyComboOrder() throws {
        let combo = KeyCombo(modifiers: [KeyCombo.command, KeyCombo.shift], key: 0x1D)
        let events = try combo.packets().map { try #require(Packet.parseKey($0.dropFirst(5))) }
        #expect(events == [
            KeyEvent(usage: KeyCombo.command, isDown: true),
            KeyEvent(usage: KeyCombo.shift, isDown: true),
            KeyEvent(usage: 0x1D, isDown: true),
            KeyEvent(usage: 0x1D, isDown: false),
            KeyEvent(usage: KeyCombo.shift, isDown: false),
            KeyEvent(usage: KeyCombo.command, isDown: false),
        ])
    }

    @Test func audioRoundTrip() throws {
        let pcm = Data([1, 0, 2, 0, 3, 0, 4, 0])
        let packet = Packet.makeAudio(sampleRate: 48_000, channels: 2, pcm: pcm)
        #expect(packet[4] == Packet.audio)
        let parsed = try #require(Packet.parseAudio(packet.dropFirst(5)))
        #expect(parsed.sampleRate == 48_000)
        #expect(parsed.channels == 2)
        #expect(parsed.pcm == pcm)
        #expect(Packet.parseAudio(Data([0, 0, 0, 0, 2])) == nil)
    }

    @Test func oldHelloWithoutAudioStillDecodes() throws {
        let json = #"{"protocolVersion":2,"id":"A","name":"iPad","kind":"ipad","pixelWidth":10,"pixelHeight":20,"maxFPS":60,"supportsHEVC":false,"lowPowerMode":false,"isCharging":false}"#
        let hello = try #require(Packet.parseJSON(DeviceHello.self, Data(json.utf8)))
        #expect(hello.wantsAudio == nil)
    }
}
