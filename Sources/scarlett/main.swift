import Foundation
import ScarlettKit

let usage = """
    usage: scarlett default                  print the default preset as JSON
           scarlett apply <preset.json>      write the whole preset to the device
           scarlett apply <preset.json> --dry-run
                                             print the requests without sending them
           scarlett status                   show clock lock and sample rate
           scarlett save --yes               store the device's settings in its flash
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func loadPreset(_ path: String) -> ScarlettState {
    do {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let state = try JSONDecoder().decode(ScarlettState.self, from: data)
        try state.validate()
        return state
    } catch {
        fail("\(path): \(error)")
    }
}

let args = Array(CommandLine.arguments.dropFirst())

do {
    switch args.first {
    case "default":
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try enc.encode(ScarlettState.default), as: UTF8.self))

    case "apply" where args.count >= 2:
        let state = loadPreset(args[1])
        if args.contains("--dry-run") {
            let requests = try state.requests()
            requests.forEach { print($0) }
            print("\(requests.count) requests")
        } else {
            let sent = try Scarlett(transport: try USBTransport()).apply(state)
            print("wrote \(sent.count) controls")
        }

    case "status":
        let s = Scarlett(transport: try USBTransport())
        print("clock: \(try s.isClockLocked() ? "locked" : "not locked")")
        print("sample rate: \(try s.sampleRate()) Hz")

    case "save":
        guard args.contains("--yes") else {
            fail("save writes the current settings to the device's flash; rerun with --yes")
        }
        try Scarlett(transport: try USBTransport()).saveToHardware()
        print("saved")

    default:
        fail(usage)
    }
} catch {
    fail("error: \(error)")
}
