//
//  PacketTests.swift
//  TetikProtocol
//
//  Çalıştırmak için / To run:  cd TetikProtocol && swift test
//

import Foundation
import Testing
@testable import TetikProtocol

@Suite struct PacketTests {

    @Test func headerIsBigEndianLengthThenType() {
        let payload = Data([0xAA, 0xBB, 0xCC])
        let packet = Packet.make(type: Packet.videoFrame, payload: payload)

        // Uzunluk = veri + 1 bayt tür
        #expect(Array(packet) == [0x00, 0x00, 0x00, 0x04, Packet.videoFrame, 0xAA, 0xBB, 0xCC])
    }

    @Test func emptyPayload() {
        let packet = Packet.make(type: Packet.deviceInfo, payload: Data())
        #expect(Array(packet) == [0x00, 0x00, 0x00, 0x01, Packet.deviceInfo])
    }

    @Test func inputRoundTrip() throws {
        let packet = Packet.makeInput(kind: .penMove, x: 0.25, y: 0.75,
                                      pressure: 0.5, altitude: 1.2, azimuth: -0.3)

        // [4 bayt uzunluk][1 bayt tür][21 bayt veri]
        #expect(packet.count == 4 + 1 + 21)
        #expect(Array(packet.prefix(4)) == [0x00, 0x00, 0x00, 22])
        #expect(packet[4] == Packet.input)

        let event = try #require(Packet.parseInput(packet.dropFirst(5)))
        #expect(event == InputEvent(kind: .penMove, x: 0.25, y: 0.75,
                                    pressure: 0.5, altitude: 1.2, azimuth: -0.3))
    }

    @Test(arguments: [InputKind.down, .move, .up, .rightClick, .scroll,
                      .penDown, .penMove, .penUp, .hover, .hoverEnd])
    func everyKindRoundTrips(kind: InputKind) throws {
        let packet = Packet.makeInput(kind: kind, x: 1, y: 2)
        let event = try #require(Packet.parseInput(packet.dropFirst(5)))
        #expect(event.kind == kind)
        #expect(event.x == 1 && event.y == 2)
    }

    @Test func rejectsShortOrUnknownInput() {
        #expect(Packet.parseInput(Data(count: 20)) == nil)

        var unknownKind = Data(count: 21)
        unknownKind[0] = 0xFF
        #expect(Packet.parseInput(unknownKind) == nil)
    }

    @Test(arguments: [(UInt16(0x04), true), (0x04, false), (0xE7, true), (0x0100, false), (0xFFFF, true)])
    func keyRoundTrip(usage: UInt16, isDown: Bool) throws {
        let packet = Packet.makeKey(usage: usage, isDown: isDown)
        #expect(Array(packet.prefix(5)) == [0x00, 0x00, 0x00, 0x04, Packet.key])
        let event = try #require(Packet.parseKey(packet.dropFirst(5)))
        #expect(event == KeyEvent(usage: usage, isDown: isDown))
    }

    @Test func rejectsShortKey() {
        #expect(Packet.parseKey(Data([0x01, 0x00])) == nil)
    }
}
