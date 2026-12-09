import CoreAudio
import Foundation
import Observation
import ReFocusKit
import SwiftUI

/// The app's copy of the device setup. 1st Gen Scarletts cannot report their routing or
/// mixer, so this is the source of truth: it is saved to disk per model and pushed to the
/// device on every change and on every (re)connect.
@MainActor
@Observable
final class MixerModel {
    private(set) var state: ScarlettState
    private(set) var connected = false
    private(set) var status: DeviceStatus?
    private(set) var lastError: String?
    /// Mixer slot being pre-fade listened to on the headphone outputs. Never saved.
    private(set) var listenSlot: Int?
    private(set) var sampleRates: [Double] = []
    /// Firmware and serial number of the connected interface.
    private(set) var info: DeviceInfo?
    /// A model connected for the first time: nothing is written to it until the user agrees
    /// to replace its setup (see `confirmFirstConnect`).
    private(set) var awaitingConfirmation: DeviceModel?

    var device: DeviceModel { state.device }

    /// Live meters, kept in their own observable object so ~15 Hz updates only redraw meters.
    let meters = MeterStore()

    private let controller = DeviceController()
    @ObservationIgnored private var applyTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var monitorTask: Task<Void, Never>?
    @ObservationIgnored private var meterTask: Task<Void, Never>?

    init() {
        let lastModel = UserDefaults.standard.string(forKey: "lastModel").flatMap(DeviceModel.ID.init) ?? .s6i6
        state = Self.loadSaved(.model(lastModel)) ?? .defaultState(for: .model(lastModel))
        // Snapshot runs only render the UI; they leave the device alone.
        if Snapshot.directory == nil {
            monitorTask = Task { [weak self] in await self?.monitor() }
            meterTask = Task { [weak self] in await self?.pollMeters() }
        }
    }

    /// Snapshot runs with REFOCUS_SNAPSHOT_DEMO set: shown as connected at 48 kHz, with
    /// made-up meter levels, for pictures of the app in use. No serial number is shown.
    func showDemo() {
        guard Snapshot.directory != nil else { return }
        connected = true
        status = DeviceStatus(locked: true, sampleRate: 48000)
        info = DeviceInfo(firmware: "1100", serial: nil)
        func dB(_ v: Double) -> Double { pow(10, v / 20) }
        // Guitar and bass playing along with music from the Mac on Playback 1–2.
        var inputs = Array(repeating: 0.0, count: device.analogCount + device.spdifCount + device.adatCount)
        inputs[0] = dB(-15); inputs[1] = dB(-11)
        var playback = Array(repeating: 0.0, count: device.pcmCount)
        playback[0] = dB(-8); playback[1] = dB(-9.5)
        var mixes = Array(repeating: 0.0, count: device.mixCount)
        mixes[0] = dB(-6.5); mixes[1] = dB(-7.5)
        meters.ingest(Meters(inputs: inputs, mixes: mixes, playback: playback), device: device)
    }

    /// A binding into the state that writes through to the device.
    func binding<T>(_ keyPath: WritableKeyPath<ScarlettState, T>) -> Binding<T> {
        Binding(
            get: { self.state[keyPath: keyPath] },
            set: { value in
                self.state[keyPath: keyPath] = value
                self.changed()
            })
    }

    func replaceState(_ new: ScarlettState) {
        state = new
        changed()
    }

    func resetToDefault() { replaceState(.defaultState(for: device)) }

    /// ⌘-click on M or S: this channel alone on in the mix, every other off; or, when it
    /// already was the only one on, off again.
    func setExclusive(_ flag: WritableKeyPath<ChannelStrip, Bool>, slot: Int, mix: Int) {
        guard var channels = state.stereoMixes?[mix].channels else { return }
        let alone = channels[slot][keyPath: flag]
            && !channels.indices.contains { $0 != slot && channels[$0][keyPath: flag] }
        for i in channels.indices { channels[i][keyPath: flag] = !alone && i == slot }
        state.stereoMixes![mix].channels = channels
        changed()
    }

    // MARK: Mixer operations

    func isRouted(mix: Int, to pair: DeviceModel.OutputPair) -> Bool {
        let (l, r) = ScarlettState.buses(ofStereoMix: mix)
        return state.outputs[pair.left].source == .mix(l) && state.outputs[pair.right].source == .mix(r)
    }

    /// Sends a stereo mix to an output pair, or sets the pair to Off (silent), as choosing Off
    /// for an output in MixControl did.
    func route(mix: Int, to pair: DeviceModel.OutputPair, _ on: Bool) {
        let (l, r) = ScarlettState.buses(ofStereoMix: mix)
        state.outputs[pair.left].source = on ? .mix(l) : .off
        state.outputs[pair.right].source = on ? .mix(r) : .off
        changed()
    }

    enum RoutingPreset {
        /// Playback 1–2 on every analogue output pair: monitoring through the DAW.
        case dawTracking
        /// The first mix on every analogue output pair: inputs blended with playback in the
        /// interface, without the computer's latency.
        case directMonitoring
    }

    func routeAnalogOutputs(_ preset: RoutingPreset) {
        for pair in device.outputPairs where pair.isAnalog {
            let (l, r) = ScarlettState.buses(ofStereoMix: 0)
            state.outputs[pair.left].source = preset == .dawTracking ? .pcm(1) : .mix(l)
            state.outputs[pair.right].source = preset == .dawTracking ? .pcm(2) : .mix(r)
        }
        changed()
    }

    func copyMix(from: Int, to: Int) {
        state.copyMix(from: from, to: to)
        changed()
    }

    func setLinked(_ pair: Int, _ on: Bool) {
        state.setLinked(pair, on)
        changed()
    }

    func isLinked(slot: Int) -> Bool { state.linkedPairs[slot / 2] }

    /// Names a mixer channel; an empty name goes back to the source's title.
    func rename(slot: Int, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        state.channelNames[slot] = name.isEmpty ? nil : name
        changed()
    }

    /// Names a stereo mix; an empty name goes back to "Mix A" and so on.
    func renameMix(_ mix: Int, to name: String) {
        state.renameMix(mix, to: name)
        changed()
    }

    /// The analog input behind each side of the strip starting at `slot`, for its switches.
    func switchInputs(slot: Int) -> [Int?] {
        (isLinked(slot: slot) ? [slot, slot + 1] : [slot]).map { s in
            if case .analog(let n) = state.mixer.inputs[s] { n } else { nil }
        }
    }

    /// MixControl PFL: the headphone outputs play this channel directly until cancelled.
    func toggleListen(slot: Int) {
        listenSlot = listenSlot == slot ? nil : slot
        schedulePush()
    }

    /// The output pair PFL takes over: MixControl's "Headphones" (the second pair; on the 6i6,
    /// line outputs 3–4 and Headphones 2).
    var listenPair: DeviceModel.OutputPair? { device.outputPairs.count > 1 ? device.outputPairs[1] : nil }

    func saveToHardware() async {
        do {
            try await controller.saveToHardware()
            lastError = nil
        } catch {
            fail(error)
        }
    }

    // MARK: Sample rate (CoreAudio)

    var currentSampleRate: Double? { SampleRate.device().flatMap(SampleRate.current) }

    func setSampleRate(_ rate: Double) {
        guard let id = SampleRate.device() else { return }
        SampleRate.set(rate, on: id)
    }

    // MARK: Private

    private func changed() {
        schedulePush()
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            Self.save(state)
        }
    }

    private func schedulePush() {
        // Coalesce slider drags: the latest state wins, diffs are taken against what the
        // device last received.
        applyTask?.cancel()
        applyTask = Task {
            try? await Task.sleep(for: .milliseconds(15))
            guard !Task.isCancelled else { return }
            await push()
        }
    }

    /// The state as sent to the device: the saved state plus any PFL override.
    private var effectiveState: ScarlettState {
        var s = state
        s.applyStereoMixes()
        if let slot = listenSlot, let pair = listenPair {
            let pairIndex = slot / 2
            let linked = s.linkedPairs[pairIndex]
            let left = s.mixer.inputs[linked ? 2 * pairIndex : slot]
            let right = s.mixer.inputs[linked ? 2 * pairIndex + 1 : slot]
            s.outputs[pair.left].source = left
            s.outputs[pair.right].source = right
        }
        return s
    }

    /// The user agreed to replace the setup on a newly connected model.
    func confirmFirstConnect() {
        guard let model = awaitingConfirmation else { return }
        var confirmed = UserDefaults.standard.stringArray(forKey: Self.confirmedKey) ?? []
        confirmed.append(model.id.rawValue)
        UserDefaults.standard.set(confirmed, forKey: Self.confirmedKey)
        awaitingConfirmation = nil
        schedulePush()
    }

    private static let confirmedKey = "confirmedModels"

    /// Whether ReFocus has set up this model before: it was confirmed, or a setup is saved
    /// for it (from before the confirmation existed).
    private static func hasSetUp(_ model: DeviceModel) -> Bool {
        (UserDefaults.standard.stringArray(forKey: confirmedKey) ?? []).contains(model.id.rawValue)
            || FileManager.default.fileExists(atPath: stateURL(model).path)
            || FileManager.default.fileExists(atPath: stateURL(model, folder: oldFolder).path)
    }

    private func push() async {
        guard connected, awaitingConfirmation == nil else { return }
        do {
            _ = try await controller.apply(effectiveState)
            lastError = nil
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: Error) {
        lastError = String(describing: error)
        connected = false
        status = nil
        info = nil
    }

    private func monitor() async {
        while !Task.isCancelled {
            let (model, isNew, newInfo) = await controller.connectIfNeeded()
            connected = model != nil
            if model == nil {
                info = nil
                awaitingConfirmation = nil
            }
            if let model, isNew {
                info = newInfo
                if model.id != state.model {
                    Self.save(state)
                    state = Self.loadSaved(model) ?? .defaultState(for: model)
                }
                UserDefaults.standard.set(model.id.rawValue, forKey: "lastModel")
                sampleRates = SampleRate.device().map(SampleRate.available) ?? []
                if Self.hasSetUp(model) {
                    await push()
                } else {
                    awaitingConfirmation = model
                }
            }
            if connected {
                do {
                    status = try await controller.status()
                } catch {
                    fail(error)
                }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func setMonitorPairLinked(_ k: Int, _ linked: Bool) {
        state.setMonitorPairLinked(k, linked)
        changed()
    }

    /// Whether any outputs follow the monitor controls; without them the controls act on nothing.
    var monitorHasOutputs: Bool { !state.monitor.outputs.isEmpty }

    /// Whether the hardware knob drives the monitor (18i20 with Front panel on).
    var knobDrivesMonitor: Bool { device.hasDigitalKnob && state.monitor.knobControl == true }

    private func pollMeters() async {
        var tick = 0
        while !Task.isCancelled {
            if connected {
                if let m = try? await controller.meters() {
                    meters.ingest(m, device: device)
                }
                // The knob changes slowly; read it at a third of the meter rate.
                if knobDrivesMonitor, tick % 3 == 0 {
                    meters.knob = try? await controller.monitorKnob()
                } else if !knobDrivesMonitor, meters.knob != nil {
                    meters.knob = nil
                }
            } else if meters.values != nil {
                meters.clear()
            }
            tick += 1
            try? await Task.sleep(for: .milliseconds(66))
        }
    }

    // MARK: Persistence

    private static let folder = "ReFocus"
    /// Where builds before the rename kept their setups; read if nothing is saved yet.
    private static let oldFolder = "ScarlettMixer"

    private static func stateURL(_ model: DeviceModel, folder: String = folder) -> URL {
        URL.applicationSupportDirectory
            .appending(path: folder, directoryHint: .isDirectory)
            .appending(path: "state-\(model.id.rawValue).json")
    }

    private static func loadSaved(_ model: DeviceModel) -> ScarlettState? {
        var urls = [stateURL(model), stateURL(model, folder: oldFolder)]
        if model.id == .s6i6 {  // before per-model files
            urls.append(stateURL(model, folder: oldFolder).deletingLastPathComponent().appending(path: "state.json"))
        }
        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  var state = try? JSONDecoder().decode(ScarlettState.self, from: data),
                  state.model == model.id
            else { continue }
            // The master gain has no control in the app (MixControl only used it for dim), so a
            // value left by an earlier build would silently cut every output.
            state.masterVolume = 0
            state.masterMute = false
            if state.stereoMixes == nil {
                state.stereoMixes = ScarlettState.defaultStereoMixes(for: state.mixer.inputs,
                                                                     count: model.stereoMixCount)
                for p in state.linkedPairs.indices where state.linkedPairs[p] { state.setLinked(p, true) }
            }
            if (try? state.validate()) != nil { return state }
        }
        return nil
    }

    private static func save(_ state: ScarlettState) {
        // Snapshot runs show the saved setup but never change it: their window is a real one,
        // and a click in it would otherwise be saved.
        guard Snapshot.directory == nil else { return }
        let url = stateURL(state.device)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(state).write(to: url, options: .atomic)
    }
}
