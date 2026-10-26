import Foundation
import Testing
@testable import ScarlettKit

@Suite struct EncodingTests {
    @Test func sourceWireValuesMatchLinuxTable() {
        #expect(Source.off.wireValue == -1)
        #expect(Source.pcm(1).wireValue == 0)
        #expect(Source.pcm(3).wireValue == 2)  // confirmed by ear: silenced HP1 left
        #expect(Source.analog(1).wireValue == 12)
        #expect(Source.spdif(2).wireValue == 17)
        #expect(Source.mix(7).wireValue == 25)
        for v in Int16(-1)...25 {
            #expect(Source(wireValue: v)?.wireValue == v)
        }
        #expect(Source(wireValue: 26) == nil)
    }

    @Test func sourceNamesRoundTrip() {
        for s in [Source.off, .pcm(12), .analog(4), .spdif(1), .mix(0), .mix(7)] {
            #expect(Source(name: s.name) == s)
        }
        #expect(Source(name: "mixA") == .mix(0))
        #expect(Source(name: "pcm13") == nil)
        #expect(Source(name: "mixI") == nil)
    }

    @Test func requestEncoding() {
        let r = Request.s16(unit: 0x0a, control: 0x02, channel: 0, -5120)
        #expect(r.wValue == 0x0200)
        #expect(r.wIndex == 0x0a00)
        #expect(r.data == [0x00, 0xec])  // matches the -20 dB write that worked on the device
    }

    @Test func dBConversion() {
        #expect(ScarlettState.wire(dB: 0) == 0)
        #expect(ScarlettState.wire(dB: -20) == -5120)
        #expect(ScarlettState.wire(dB: 6) == 1536)
        #expect(ScarlettState.wire(dB: -128) == Int16.min)
        #expect(ScarlettState.wire(dB: 50) == 1536)
    }
}

@Suite struct StateTests {
    @Test func defaultStateWritesEveryControl() throws {
        let r = try ScarlettState.default.requests()
        // master 2 + outputs 6×3 + capture 6 + mixer 18×(1+8) + inputs 6 + clock 1
        #expect(r.count == 2 + 18 + 6 + 162 + 6 + 1)
        #expect(!r.contains { $0.kind == .mem })
        #expect(Set(r.map { [$0.kind.rawValue, $0.unit, $0.control, $0.channel] }).count == r.count)
    }

    @Test func outputOneUsesChannelOneForGainAndZeroForSource() throws {
        var s = ScarlettState.default
        s.outputs[0] = .init(source: .pcm(3), volume: -20)
        let r = try s.requests()
        #expect(r.contains(.s16(unit: 0x0a, control: 0x02, channel: 1, -5120)))
        #expect(r.contains(.s16(unit: 0x33, control: 0x00, channel: 0, 2)))
    }

    @Test func matrixGainChannelPacksInputAndMix() throws {
        var s = ScarlettState.default
        s.mixer.gains[17][7] = 0
        #expect(try s.requests().contains(.s16(unit: 0x3c, control: 0x01, channel: 17 << 3 | 7, 0)))
    }

    @Test func knobMaskIsMemoryWriteOfOutputBits() throws {
        var s = ScarlettState.default
        s.knobOutputs = [true, false, true, false, false, true]
        let r = try s.requests()
        #expect(r.first == Request(kind: .mem, unit: 0x3c, control: 0x00, channel: 0x0a,
                                   data: [0b100101, 0, 0, 0]))
    }

    @Test func diffSendsOnlyChanges() throws {
        let a = ScarlettState.default
        var b = a
        b.masterVolume = -10
        b.mixer.gains[0][1] = -6
        b.inputs.pad[1] = true
        let r = try b.requests(changedFrom: a)
        #expect(r == [
            .s16(unit: 0x0a, control: 0x02, channel: 0, -2560),
            .s16(unit: 0x3c, control: 0x01, channel: 1, -1536),
            .s16(unit: 0x01, control: 0x0b, channel: 2, 1),
        ])
        #expect(try a.requests(changedFrom: a).isEmpty)
    }

    @Test func scarlettAppliesFullThenDiff() throws {
        let t = RecordingTransport()
        let dev = Scarlett(transport: t)
        try dev.apply(.default)
        let full = t.writes.count
        var s = ScarlettState.default
        s.outputs[1].mute = true
        try dev.apply(s)
        #expect(t.writes.count == full + 1)
        #expect(t.writes.last == .s16(unit: 0x0a, control: 0x01, channel: 2, 1))
    }

    @Test func validationRejectsBadPresets() {
        var s = ScarlettState.default
        s.outputs.removeLast()
        #expect(throws: ScarlettState.ValidationError.self) { try s.validate() }

        s = .default
        s.mixer.inputs[0] = .mix(0)
        #expect(throws: ScarlettState.ValidationError.self) { try s.validate() }

        s = .default
        s.outputs[0].volume = 10
        #expect(throws: ScarlettState.ValidationError.self) { try s.validate() }
    }

    @Test func jsonRoundTrip() throws {
        var s = ScarlettState.default
        s.outputs[2].source = .mix(1)
        s.inputs.impedance[0] = .hiZ
        let data = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(ScarlettState.self, from: data) == s)
        #expect(String(decoding: data, as: UTF8.self).contains("\"mixB\""))
    }
}
