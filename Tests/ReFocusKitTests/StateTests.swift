import Foundation
import Testing
@testable import ReFocusKit

@Suite struct EncodingTests {
    @Test func sixISixWireValuesMatchLinuxTable() {
        let d = DeviceModel.s6i6
        #expect(d.wireValue(.off) == -1)
        #expect(d.wireValue(.pcm(1)) == 0)
        #expect(d.wireValue(.pcm(3)) == 2)  // confirmed by ear: silenced HP1 left
        #expect(d.wireValue(.analog(1)) == 12)
        #expect(d.wireValue(.spdif(2)) == 17)
        #expect(d.wireValue(.mix(0)) == 18)  // confirmed by ear: Mix A on output 1
        #expect(d.wireValue(.mix(7)) == 25)
        for v in Int16(-1)...25 {
            #expect(d.source(wireValue: v).map(d.wireValue) == v)
        }
        #expect(d.source(wireValue: 26) == nil)
    }

    @Test func otherModelsFollowLinuxOffsets() {
        // opt_master offsets {pcm, analog, spdif, adat, mix} from mixer_scarlett.c
        let expected: [(DeviceModel, [Int16])] = [
            (.s8i6, [0, 12, 16, 18, 18]),
            (.s18i6, [0, 6, 14, 16, 24]),
            (.s18i8, [0, 8, 16, 18, 26]),
            (.s18i20, [0, 20, 28, 30, 38]),
        ]
        for (d, o) in expected {
            #expect(d.wireValue(.pcm(1)) == o[0])
            #expect(d.wireValue(.analog(1)) == o[1])
            #expect(d.wireValue(.spdif(1)) == o[2])
            if d.adatCount > 0 { #expect(d.wireValue(.adat(1)) == o[3]) }
            #expect(d.wireValue(.mix(0)) == o[4])
            #expect(d.sources.count == Int(o[4]) + d.mixCount + 1)  // Linux opt_master.len
        }
    }

    @Test func defaultMixerInputsMatchLinuxMatrixMuxInit() {
        #expect(DeviceModel.s6i6.defaultMixerInputs.prefix(6) ==
                [.analog(1), .analog(2), .analog(3), .analog(4), .spdif(1), .spdif(2)])
        #expect(DeviceModel.s18i8.defaultMixerInputs.suffix(2) == [.pcm(1), .pcm(2)])
        for d in DeviceModel.all {
            #expect(d.defaultMixerInputs.count == 18)
        }
    }

    @Test func sourceNamesRoundTrip() {
        for s in [Source.off, .pcm(12), .analog(4), .spdif(1), .adat(8), .mix(0), .mix(7)] {
            #expect(Source(name: s.name) == s)
        }
        #expect(Source(name: "mixA") == .mix(0))
        #expect(Source(name: "pcm0") == nil)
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
    @Test func everyModelsDefaultIsValid() throws {
        for d in DeviceModel.all {
            let s = ScarlettState.defaultState(for: d)
            #expect(throws: Never.self) { try s.validate() }
            let r = try s.requests()
            // master 2 + outputs ×3 + capture + mixer 18×(1+buses) + switches + clock
            #expect(r.count == 2 + 3 * d.outputCount + d.captureCount + 18 * (1 + d.mixCount)
                    + d.switches.count + 1)
            #expect(Set(r.map { [$0.kind.rawValue, $0.unit, $0.control, $0.channel] }).count == r.count)
            #expect(!r.contains { $0.kind == .mem })
        }
    }

    @Test func outputOneUsesChannelOneForGainAndZeroForSource() throws {
        var s = ScarlettState.default
        s.monitor.outputs = []
        s.outputs[0] = .init(source: .pcm(3), volume: -20)
        let r = try s.requests()
        #expect(r.contains(.s16(unit: 0x0a, control: 0x02, channel: 1, -5120)))
        #expect(r.contains(.s16(unit: 0x33, control: 0x00, channel: 0, 2)))
    }

    @Test func matrixGainChannelPacksInputAndBus() throws {
        var s = ScarlettState.default
        s.stereoMixes = nil  // raw bus gains
        s.mixer.gains[17][7] = 0
        #expect(try s.requests().contains(.s16(unit: 0x3c, control: 0x01, channel: 17 << 3 | 7, 0)))
    }

    @Test func switchesFollowTheModel() throws {
        var s = ScarlettState.default
        s.switches = [true, false, false, true, true, false]  // inst 1, pad 2, hi 3
        let r = try s.requests()
        #expect(r.contains(.s16(unit: 0x01, control: 0x09, channel: 1, 1)))
        #expect(r.contains(.s16(unit: 0x01, control: 0x0b, channel: 2, 1)))
        #expect(r.contains(.s16(unit: 0x01, control: 0x08, channel: 3, 1)))
        #expect(r.contains(.s16(unit: 0x01, control: 0x08, channel: 4, 0)))
    }

    @Test func monitorDrivesItsOutputs() throws {
        var s = ScarlettState.default
        s.monitor = .init(outputs: [0, 1], level: -10, dim: true, muteRight: true)
        s.outputs[0].volume = 0  // overridden by the monitor
        let r = try s.requests()
        #expect(r.contains(.s16(unit: 0x0a, control: 0x02, channel: 1, -30 * 256)))
        #expect(r.contains(.s16(unit: 0x0a, control: 0x01, channel: 1, 0)))
        #expect(r.contains(.s16(unit: 0x0a, control: 0x01, channel: 2, 1)))
        #expect(r.contains(.s16(unit: 0x0a, control: 0x02, channel: 3, 0)))  // not monitored
    }

    @Test func knobMaskIsMemoryWriteOfMonitorOutputs() throws {
        var s = ScarlettState.defaultState(for: .s18i20)
        s.monitor = .init(outputs: [0, 1, 3], knobControl: true)
        #expect(try s.requests().first == Request(kind: .mem, unit: 0x3c, control: 0x00, channel: 0x0a,
                                                   data: [0b1011, 0, 0, 0]))
        s.monitor.knobControl = false
        #expect(try s.requests().first?.data == [0, 0, 0, 0])
    }

    @Test func sixISixNeverSendsKnobMask() throws {
        // Its Monitor knob is hardwired to the main outputs; the mask did nothing (tested).
        var s = ScarlettState.default
        s.monitor.knobControl = true
        #expect(!(try s.requests()).contains { $0.kind == .mem })
    }

    @Test func diffSendsOnlyChanges() throws {
        var a = ScarlettState.default
        a.stereoMixes = nil  // raw bus gains
        var b = a
        b.masterVolume = -10
        b.mixer.gains[0][1] = -6
        b.switches[3] = true  // pad 2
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
        s.outputs[3].mute = true
        try dev.apply(s)
        #expect(t.writes.count == full + 1)
        #expect(t.writes.last == .s16(unit: 0x0a, control: 0x01, channel: 4, 1))
    }

    @Test func validationRejectsBadPresets() {
        var s = ScarlettState.default
        s.outputs.removeLast()
        #expect(throws: ScarlettState.ValidationError.self) { try s.validate() }

        s = .default
        s.mixer.inputs[0] = .mix(0)
        #expect(throws: ScarlettState.ValidationError.self) { try s.validate() }

        s = .default
        s.capture[0] = .adat(1)  // no ADAT on a 6i6
        #expect(throws: ScarlettState.ValidationError.self) { try s.validate() }

        s = .default
        s.monitor.outputs = [4]  // S/PDIF can't follow the monitor
        #expect(throws: ScarlettState.ValidationError.self) { try s.validate() }
    }

    @Test func jsonRoundTripAndOldPresetsLoad() throws {
        var s = ScarlettState.default
        s.outputs[2].source = .mix(1)
        s.switches[0] = true
        let data = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(ScarlettState.self, from: data) == s)
        #expect(String(decoding: data, as: UTF8.self).contains("\"mixB\""))

        // A preset from before models, links and the monitor section existed.
        var old = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        for key in ["model", "switches", "linkedPairs", "monitor", "stereoMixes"] { old[key] = nil }
        let loaded = try JSONDecoder().decode(ScarlettState.self,
                                              from: try JSONSerialization.data(withJSONObject: old))
        #expect(loaded.model == .s6i6)
        #expect(throws: Never.self) { try loaded.validate() }
    }
}

@Suite struct StereoMixTests {
    private let unlinked = Array(repeating: false, count: 9)

    private func mix(_ strips: [ChannelStrip], level: Double = 0) -> StereoMix {
        StereoMix(level: level, channels: strips + Array(repeating: ChannelStrip(), count: 18 - strips.count))
    }

    @Test func centrePanIsMinusThreeOnBothSides() {
        let g = mix([ChannelStrip(level: 0, pan: 0)]).busGains(slot: 0, linked: unlinked)
        #expect(abs(g.left - -3.0103) < 0.001)
        #expect(abs(g.right - -3.0103) < 0.001)
    }

    @Test func hardPanSilencesOtherSide() {
        let l = mix([ChannelStrip(level: -6, pan: -1)]).busGains(slot: 0, linked: unlinked)
        #expect(abs(l.left - -6) < 0.001)
        #expect(l.right == -128)
    }

    @Test func muteSoloAndMixMute() {
        var m = mix([ChannelStrip(level: 0, pan: -1), ChannelStrip(level: 0, pan: -1, solo: true),
                     ChannelStrip(level: 0, pan: -1, mute: true)])
        #expect(m.busGains(slot: 0, linked: unlinked).left == -128)  // not soloed while another is
        #expect(m.busGains(slot: 1, linked: unlinked).left == 0)
        #expect(m.busGains(slot: 2, linked: unlinked).left == -128)  // muted
        m.mute = true
        #expect(m.busGains(slot: 1, linked: unlinked).left == -128)
    }

    @Test func mixLevelOffsetsEveryChannel() {
        let g = mix([ChannelStrip(level: -6, pan: -1)], level: -10).busGains(slot: 0, linked: unlinked)
        #expect(abs(g.left - -16) < 0.001)
    }

    @Test func linkedPairUsesFirstStripWithBalance() {
        var links = unlinked
        links[0] = true
        // Second slot's own settings are ignored; the first strip drives both.
        let m = mix([ChannelStrip(level: -6, pan: 0.5), ChannelStrip(level: 0, pan: -1, mute: true)])
        let l = m.busGains(slot: 0, linked: links)
        let r = m.busGains(slot: 1, linked: links)
        #expect(abs(l.left - (-6 + 20 * log10(0.5))) < 0.001)
        #expect(l.right == -128)
        #expect(r.left == -128)
        #expect(abs(r.right - -6) < 0.001)
    }

    @Test func requestsDeriveGainsFromStereoMixes() throws {
        var s = ScarlettState.default
        s.linkedPairs[0] = false
        s.stereoMixes![1].channels[0] = ChannelStrip(level: 0, pan: 1)  // Mix B = buses C/D
        let r = try s.requests()
        #expect(r.contains(.s16(unit: 0x3c, control: 0x01, channel: 0 << 3 | 3, 0)))
        #expect(r.contains(.s16(unit: 0x3c, control: 0x01, channel: 0 << 3 | 2, Int16.min)))
    }

    @Test func copyMixAndLinking() {
        var s = ScarlettState.default
        s.stereoMixes![0].channels[0].level = -3
        s.copyMix(from: 0, to: 2)
        #expect(s.stereoMixes![2] == s.stereoMixes![0])

        s.mixer.inputs[0] = .analog(1)
        s.setLinked(0, true)
        #expect(s.mixer.inputs[1] == .analog(2))
    }

    @Test func defaultLinksStereoSources() {
        let s = ScarlettState.default
        // 6i6 slots: analog 1-4, S/PDIF L/R, playback 1-12
        #expect(s.linkedPairs == [false, false, true, true, true, true, true, true, true])
    }
}

@Suite struct LinkedBalanceTests {
    @Test func linkedPairsStartCentred() throws {
        let s = ScarlettState.default
        for p in s.linkedPairs.indices where s.linkedPairs[p] {
            #expect(s.stereoMixes!.allSatisfy { $0.channels[2 * p].pan == 0 })
        }
        // Playback 1-2 (slots 6+7) at 0 dB reaches both sides equally.
        var t = s
        t.stereoMixes![0].channels[6].level = 0
        t.applyStereoMixes()
        #expect(t.mixer.gains[6][0] == 0 && t.mixer.gains[7][1] == 0)
    }

    @Test func oldStateGetsCentredDefaultLinks() throws {
        var s = ScarlettState.default
        s.stereoMixes![0].channels[6].pan = -1  // as saved before links existed
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
        json["linkedPairs"] = nil
        let loaded = try JSONDecoder().decode(ScarlettState.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(loaded.linkedPairs[3])
        #expect(loaded.stereoMixes![0].channels[6].pan == 0)
    }

    @Test func channelNamesSaveAndOlderFilesLoadWithout() throws {
        var s = ScarlettState.default
        s.channelNames[2] = "Vocal"
        let loaded = try JSONDecoder().decode(ScarlettState.self, from: JSONEncoder().encode(s))
        #expect(loaded.channelNames[2] == "Vocal")
        let sent = try loaded.requests(), before = try s.requests()
        #expect(sent == before)  // names never reach the device

        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
        json["channelNames"] = nil
        let old = try JSONDecoder().decode(ScarlettState.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.channelNames.count == ScarlettState.mixerInputCount)
        #expect(old.channelNames.allSatisfy { $0 == nil })
    }

    @Test func unlinkingKeepsThePairsSettings() {
        var s = ScarlettState.default
        s.setLinked(3, true)                       // slots 6 + 7
        s.stereoMixes![0].channels[6].level = -9
        s.stereoMixes![0].channels[6].mute = true
        s.stereoMixes![0].channels[6].pan = -0.3   // balance L 30
        s.stereoMixes![0].channels[7].level = -40  // left over from before linking
        s.setLinked(3, false)
        let left = s.stereoMixes![0].channels[6], right = s.stereoMixes![0].channels[7]
        #expect(right.level == -9 && right.mute)
        #expect(left.pan == -1 && abs(right.pan - 0.4) < 1e-9)
    }

    @Test func mixNamesFallBackToLetters() throws {
        var s = ScarlettState.default
        s.renameMix(1, to: " Drums ")
        #expect(s.mixName(0) == "Mix A" && s.mixName(1) == "Drums" && s.mixName(3) == "Mix D")
        #expect(Source.mix(3).displayName(in: s) == "Drums: (R)")
        let loaded = try JSONDecoder().decode(ScarlettState.self, from: JSONEncoder().encode(s))
        #expect(loaded.mixName(1) == "Drums")
        s.renameMix(1, to: "")
        #expect(s.mixName(1) == "Mix B")
    }

    @Test func linkedStateWithCarriedPansIsCentred() throws {
        var s = ScarlettState.default
        s.stereoMixes![1].channels[6].pan = -1
        s.stereoMixes![1].channels[7].pan = 1
        let loaded = try JSONDecoder().decode(ScarlettState.self, from: JSONEncoder().encode(s))
        #expect(loaded.stereoMixes![1].channels[6].pan == 0)

        s.stereoMixes![1].channels[6].pan = -0.5  // a deliberate balance stays
        let kept = try JSONDecoder().decode(ScarlettState.self, from: JSONEncoder().encode(s))
        #expect(kept.stereoMixes![1].channels[6].pan == -0.5)
    }
}

@Suite struct MeterTests {
    @Test func decodesLittleEndianFullScale() {
        // Bytes as the 6i6 returned them: input 1 live, input 2 clipping, 3-4 quiet.
        let m = Meters.decode([0x40, 0x61, 0xfe, 0xff, 0x4c, 0x00, 0x5a, 0x00, 0, 0, 0, 0])
        #expect(m.count == 6)
        #expect(abs(m[0] - Double(0x6140) / 65535) < 1e-9)
        #expect(m[1] > 0.9999)
        #expect(m[4] == 0)
    }

    @Test func sourcesMapToTheirMeters() {
        let m = Meters(inputs: [0.1, 0.2, 0.3, 0.4, 0.5, 0.6], mixes: [0.7, 0.8], playback: [0.9])
        let d = DeviceModel.s6i6
        #expect(m.level(of: .analog(2), on: d) == 0.2)
        #expect(m.level(of: .spdif(2), on: d) == 0.6)
        #expect(m.level(of: .mix(1), on: d) == 0.8)
        #expect(m.level(of: .pcm(1), on: d) == 0.9)
        #expect(m.level(of: .pcm(7), on: d) == nil)
        #expect(m.level(of: .off, on: d) == nil)
    }

    @Test func readsAllThreeGroups() throws {
        let t = RecordingTransport()
        _ = try Scarlett(transport: t).readMeters(for: .s6i6)
        #expect(t.reads.map(\.wValue) == [0x0000, 0x0001, 0x0003])
        #expect(t.reads.allSatisfy { $0.kind == .mem && $0.unit == 0x3c })
    }
}

@Suite struct MonitorKnobTests {
    @Test func decodesMixControlLayout() {
        #expect(MonitorKnob.decode([12, 0, 1, 0]) == MonitorKnob(level: -12, mute: true, dim: false))
        #expect(MonitorKnob.decode([0, 0, 0, 1]) == MonitorKnob(level: 0, mute: false, dim: true))
        #expect(MonitorKnob.decode([3]) == nil)
    }

    @Test func neverSentToModelsWithAnalogKnobs() throws {
        for d in DeviceModel.all where d.id != .s18i20 {
            let t = RecordingTransport()
            #expect(try Scarlett(transport: t).readMonitorKnob(for: d) == nil)
            #expect(t.reads.isEmpty)
        }
        let t = RecordingTransport()
        _ = try Scarlett(transport: t).readMonitorKnob(for: .s18i20)
        #expect(t.reads.map(\.wValue) == [0x0004])
    }
}

@Suite struct MonitorPairLinkTests {
    @Test func pairsStartLinkedUnlessOneSideIsMonitored() {
        var s = ScarlettState.default
        s.monitor.outputs = [0, 1]
        #expect(s.isMonitorPairLinked(0) && s.isMonitorPairLinked(1))
        s.monitor.outputs = [0]
        #expect(!s.isMonitorPairLinked(0))
    }

    @Test func linkingAPairWithOneSideOnTheMonitorAddsTheOther() {
        var s = ScarlettState.default
        s.monitor.outputs = [2]
        s.setMonitorPairLinked(1, true)
        #expect(s.monitor.outputs == [2, 3])
        #expect(s.monitor.linkedPairs == [true, true])
    }

    @Test func unlinkingKeepsTheOutputsAndIsSaved() throws {
        var s = ScarlettState.default
        s.monitor.outputs = [0, 1]
        s.setMonitorPairLinked(0, false)
        #expect(s.monitor.outputs == [0, 1] && !s.isMonitorPairLinked(0))
        let decoded = try JSONDecoder().decode(ScarlettState.self, from: JSONEncoder().encode(s))
        #expect(decoded.monitor.linkedPairs == [false, true])
    }
}

@Suite struct MonitorMonoTests {
    @Test func sumsMixesOnMonitoredOutputs() {
        var s = ScarlettState.default
        s.outputs[0].source = .mix(0)
        s.outputs[1].source = .mix(1)
        s.outputs[2].source = .mix(2)  // Mix B, not monitored
        s.outputs[3].source = .mix(3)
        s.monitor = .init(outputs: [0, 1], mono: true)
        s.mixer.gains[0][0] = 0; s.mixer.gains[0][1] = -128  // hard left
        s.mixer.gains[0][2] = 0; s.mixer.gains[0][3] = -128
        s.applyMono()
        #expect(abs(s.mixer.gains[0][0] - 20 * log10(0.5)) < 0.001)
        #expect(s.mixer.gains[0][0] == s.mixer.gains[0][1])
        #expect(s.mixer.gains[0][2] == 0 && s.mixer.gains[0][3] == -128)
    }

    @Test func playbackOnTheMonitorIsLeftAlone() {
        var s = ScarlettState.default
        s.monitor.mono = true
        #expect(s.monitoredMixes.isEmpty)
        let before = s.mixer.gains
        s.applyMono()
        #expect(s.mixer.gains == before)
    }

    @Test func olderFilesLoadWithMonoOff() throws {
        let json = #"{"outputs":[0,1],"level":-10,"dim":false,"mute":false,"muteLeft":false,"muteRight":false}"#
        let m = try JSONDecoder().decode(ScarlettState.Monitor.self, from: Data(json.utf8))
        #expect(!m.mono && m.level == -10)
    }

    @Test func outputGainFollowsMonitorLevelDimAndMutes() {
        var s = ScarlettState.default
        s.monitor = .init(outputs: [0, 1], level: -10)
        s.outputs[2].volume = -6
        #expect(s.outputGain(0) == -10)
        #expect(s.outputGain(2) == -6)
        s.monitor.dim = true
        #expect(s.outputGain(1) == -10 - ScarlettState.dimAmount)
        s.monitor.muteLeft = true
        #expect(s.outputGain(0) == -.infinity)
        #expect(s.outputGain(1).isFinite)
        s.masterMute = true
        #expect(s.outputGain(2) == -.infinity)
    }
}
