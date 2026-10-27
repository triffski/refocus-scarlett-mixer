import Foundation

/// One channel strip in a stereo mix: what the mixer UI edits.
public struct ChannelStrip: Codable, Equatable, Sendable {
    public var level: Double  // dB; -128 = off
    /// Mono channels: pan, -1 = hard left ... 1 = hard right.
    /// Linked stereo pairs (on the pair's first slot): balance.
    public var pan: Double
    public var mute: Bool
    public var solo: Bool

    public init(level: Double = ScarlettState.gainRange.lowerBound, pan: Double = 0,
                mute: Bool = false, solo: Bool = false) {
        self.level = level
        self.pan = pan
        self.mute = mute
        self.solo = solo
    }
}

/// A stereo mix built from two adjacent mono mix buses (A/B, C/D, ...), as MixControl
/// pairs them. Each mixer input slot has one strip; a linked pair is edited on its first slot.
public struct StereoMix: Codable, Equatable, Sendable {
    public var mute: Bool
    /// Mix master level in dB, added to every channel (MixControl `FFMix::setGain`).
    public var level: Double?
    public var channels: [ChannelStrip]

    public init(mute: Bool = false, level: Double = 0, channels: [ChannelStrip]) {
        self.mute = mute
        self.level = level
        self.channels = channels
    }

    /// Left and right bus gains in dB for one slot, after pan or balance, mute, solo and
    /// the mix level. Mono pan is constant power (centre -3 dB per side); stereo balance
    /// only attenuates the far side.
    /// Whether a slot reaches the mix at all: not muted (itself or the whole mix), not
    /// silenced by another channel's solo, and not faded fully down.
    public func isAudible(slot: Int, linked: [Bool]) -> Bool {
        let pair = slot / 2
        let isLinked = pair < linked.count && linked[pair]
        let strip = channels[isLinked ? 2 * pair : slot]
        // Solo is judged on the strips the user sees: one per linked pair.
        let anySolo = channels.indices.contains { i in
            !(i % 2 == 1 && i / 2 < linked.count && linked[i / 2]) && channels[i].solo
        }
        return !(mute || strip.mute || (anySolo && !strip.solo)
                 || strip.level <= ScarlettState.gainRange.lowerBound)
    }

    /// What a channel meter should show after its fader, as a dB offset to the incoming
    /// level: the fader, plus balance for a linked pair's side; −∞ when the channel can't be
    /// heard in this mix. Mono pan is left out (it moves the signal, it doesn't attenuate
    /// it), as is the mix master level, which the mix's own meters show.
    public func meterGain(slot: Int, linked: [Bool]) -> Double {
        guard isAudible(slot: slot, linked: linked) else { return -.infinity }
        let pair = slot / 2
        let isLinked = pair < linked.count && linked[pair]
        guard isLinked else { return channels[slot].level }
        let g = busGains(slot: slot, linked: linked)
        let side = slot % 2 == 0 ? g.left : g.right
        return side <= ScarlettState.gainRange.lowerBound ? -.infinity : side - (level ?? 0)
    }

    public func busGains(slot: Int, linked: [Bool]) -> (left: Double, right: Double) {
        let off = ScarlettState.gainRange.lowerBound
        let pair = slot / 2
        let isLinked = pair < linked.count && linked[pair]
        let strip = channels[isLinked ? 2 * pair : slot]
        if !isAudible(slot: slot, linked: linked) {
            return (off, off)
        }

        let pan = min(max(strip.pan, -1), 1)
        let base = strip.level + (level ?? 0)
        func gain(_ amplitude: Double) -> Double {
            guard amplitude > 1e-6 else { return off }
            let dB = base + 20 * log10(amplitude)
            return dB < off + 1 ? off : min(dB, ScarlettState.gainRange.upperBound)
        }

        if isLinked {
            let left = pan > 0 ? 1 - pan : 1
            let right = pan < 0 ? 1 + pan : 1
            return slot % 2 == 0 ? (gain(left), off) : (off, gain(right))
        }
        let theta = (pan + 1) * .pi / 4
        return (gain(cos(theta)), gain(sin(theta)))
    }
}

extension ScarlettState {
    /// "Mix A" ... "Mix D". Stereo mix k uses buses 2k (L) and 2k+1 (R).
    public static func stereoMixName(_ k: Int) -> String {
        "Mix " + String(UnicodeScalar(UInt8(65 + k)))
    }

    /// Bus indices (into `Source.mix`) for a stereo mix.
    public static func buses(ofStereoMix k: Int) -> (left: Int, right: Int) { (2 * k, 2 * k + 1) }

    /// Strips for the given mixer inputs: everything off, stereo halves panned apart.
    public static func defaultStereoMixes(for inputs: [Source], count: Int) -> [StereoMix] {
        let strips = inputs.map { source -> ChannelStrip in
            switch source {
            case .pcm(let n), .spdif(let n), .adat(let n): ChannelStrip(level: 0, pan: n % 2 == 1 ? -1 : 1)
            default: ChannelStrip(level: 0)
            }
        }
        return Array(repeating: StereoMix(channels: strips), count: count)
    }

    /// Rewrites `mixer.gains` from `stereoMixes`. No-op when there is no stereo mix design.
    public mutating func applyStereoMixes() {
        guard let stereoMixes else { return }
        for (k, mix) in stereoMixes.enumerated() {
            let (l, r) = Self.buses(ofStereoMix: k)
            guard r < (mixer.gains.first?.count ?? 0) else { continue }
            for slot in 0..<min(mix.channels.count, mixer.gains.count) {
                let g = mix.busGains(slot: slot, linked: linkedPairs)
                mixer.gains[slot][l] = g.left
                mixer.gains[slot][r] = g.right
            }
        }
    }

    /// MixControl "Copy Mix To…": replaces one stereo mix with another's settings.
    public mutating func copyMix(from source: Int, to destination: Int) {
        guard var mixes = stereoMixes, mixes.indices.contains(source), mixes.indices.contains(destination)
        else { return }
        mixes[destination] = mixes[source]
        stereoMixes = mixes
    }

    /// Links or unlinks a mixer slot pair. Linking makes the second slot's source the
    /// stereo partner of the first, as MixControl's stereo strips do.
    public mutating func setLinked(_ pair: Int, _ on: Bool) {
        guard linkedPairs.indices.contains(pair) else { return }
        guard linkedPairs[pair] != on else { return }
        linkedPairs[pair] = on
        if on {
            if let partner = mixer.inputs[2 * pair].stereoPartner, device.mixerInputSources.contains(partner) {
                mixer.inputs[2 * pair + 1] = partner
            }
            centreBalance(pair)
        } else {
            splitPair(pair)
        }
    }

    /// Unlinking keeps what the pair sounded like: both channels take the pair's level, mute
    /// and solo, panned hard left and right with the balance carried over (a balance of L 30
    /// leaves the left channel hard left and the right one at R 40).
    mutating func splitPair(_ pair: Int) {
        guard var mixes = stereoMixes else { return }
        let (l, r) = (2 * pair, 2 * pair + 1)
        for k in mixes.indices where mixes[k].channels.indices.contains(r) {
            let pairStrip = mixes[k].channels[l]
            let balance = min(max(pairStrip.pan, -1), 1)
            mixes[k].channels[r].level = pairStrip.level
            mixes[k].channels[r].mute = pairStrip.mute
            mixes[k].channels[r].solo = pairStrip.solo
            mixes[k].channels[l].pan = balance > 0 ? -1 + 2 * balance : -1
            mixes[k].channels[r].pan = balance < 0 ? 1 + 2 * balance : 1
        }
        stereoMixes = mixes
    }

    /// A linked pair's first strip holds its balance; start it centred in every mix
    /// (a mono pan of -1 would otherwise mean "left only").
    mutating func centreBalance(_ pair: Int) {
        guard var mixes = stereoMixes else { return }
        for k in mixes.indices where mixes[k].channels.indices.contains(2 * pair) {
            mixes[k].channels[2 * pair].pan = 0
        }
        stereoMixes = mixes
    }
}
