import Foundation
import IOKit
import IOKit.usb

public enum ScarlettError: Error, CustomStringConvertible {
    case deviceNotFound
    case pluginFailed(Int32)
    case requestFailed(Request, Int32)

    public var description: String {
        switch self {
        case .deviceNotFound:
            return "No supported 1st Gen Scarlett found on USB"
        case .pluginFailed(let kr):
            return String(format: "could not open IOKit user client (0x%08x)", UInt32(bitPattern: kr))
        case .requestFailed(let r, let kr):
            return String(format: "%@ failed (0x%08x)", r.description, UInt32(bitPattern: kr))
        }
    }
}

// IOKit defines these UUIDs as C macros, which Swift does not import.
private var kIOUSBDeviceUserClientTypeID: CFUUID {
    CFUUIDGetConstantUUIDWithBytes(
        nil, 0x9d, 0xc7, 0xb7, 0x80, 0x9e, 0xc0, 0x11, 0xd4, 0xa5, 0x4f, 0x00, 0x0a, 0x27, 0x05, 0x28, 0x61)
}
private var kIOCFPlugInInterfaceID: CFUUID {
    CFUUIDGetConstantUUIDWithBytes(
        nil, 0xc2, 0x44, 0xe8, 0x58, 0x10, 0x9c, 0x11, 0xd4, 0x91, 0xd4, 0x00, 0x50, 0xe4, 0xc6, 0x42, 0x6f)
}
private var kIOUSBDeviceInterfaceID: CFUUID {
    CFUUIDGetConstantUUIDWithBytes(
        nil, 0x5c, 0x81, 0x87, 0xd0, 0x9e, 0xf3, 0x11, 0xd4, 0x8b, 0x45, 0x00, 0x0a, 0x27, 0x05, 0x28, 0x61)
}

/// Sends control requests to the device. A protocol so tests can record instead of sending.
public protocol Transport {
    func write(_ request: Request) throws
    func read(_ request: Request, length: Int) throws -> [UInt8]
}

/// Collects writes in order without touching hardware. Reads return zeros.
public final class RecordingTransport: Transport {
    public private(set) var writes: [Request] = []
    public private(set) var reads: [Request] = []
    public init() {}
    public func write(_ request: Request) throws { writes.append(request) }
    public func read(_ request: Request, length: Int) throws -> [UInt8] {
        reads.append(request)
        return Array(repeating: 0, count: length)
    }
}

/// Talks to a 1st-generation Scarlett over IOKit device requests on EP0.
///
/// The device is not opened: AppleUSBAudio and MIDIServer hold it, and class requests
/// work without exclusive access.
public final class USBTransport: Transport {
    public static let vendorID = 0x1235

    /// The model found on USB.
    public let model: DeviceModel
    /// Firmware version from the USB device release number (`bcdDevice`), e.g. "11.00".
    public let firmware: String?
    /// The interface's USB serial number.
    public let serial: String?
    private let device: UnsafeMutablePointer<UnsafeMutablePointer<IOUSBDeviceInterface>?>

    /// Connects to the first supported Scarlett on USB.
    public init() throws {
        // USB matching needs vendor and product together (vendor alone matches nothing),
        // so look up each supported model in turn.
        var found: (io_service_t, DeviceModel)?
        for candidate in DeviceModel.all {
            guard let match = IOServiceMatching(kIOUSBDeviceClassName) as NSMutableDictionary? else { continue }
            match[kUSBVendorID] = Self.vendorID
            match[kUSBProductID] = candidate.productID
            let service = IOServiceGetMatchingService(kIOMainPortDefault, match)
            if service != 0 {
                found = (service, candidate)
                break
            }
        }
        guard let (service, model) = found else { throw ScarlettError.deviceNotFound }
        defer { IOObjectRelease(service) }
        self.model = model
        // Registry properties: reading them sends nothing to the device.
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue()
        }
        firmware = (property("bcdDevice") as? Int).map(Self.version(bcd:))
        serial = property(kUSBSerialNumberString) as? String

        var plugin: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
        var score: Int32 = 0
        let kr = IOCreatePlugInInterfaceForService(
            service, kIOUSBDeviceUserClientTypeID, kIOCFPlugInInterfaceID, &plugin, &score)
        guard kr == kIOReturnSuccess, let plugin, let pluginIface = plugin.pointee?.pointee else {
            throw ScarlettError.pluginFailed(kr)
        }
        defer { _ = pluginIface.Release(plugin) }

        var dev: UnsafeMutablePointer<UnsafeMutablePointer<IOUSBDeviceInterface>?>?
        let qr = withUnsafeMutablePointer(to: &dev) {
            $0.withMemoryRebound(to: LPVOID?.self, capacity: 1) {
                pluginIface.QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID), $0)
            }
        }
        guard qr == S_OK, let dev else { throw ScarlettError.pluginFailed(Int32(qr)) }
        device = dev
    }

    /// BCD release number to "major.minor": 0x1100 is "11.00".
    static func version(bcd: Int) -> String {
        func decimal(_ byte: Int) -> Int { (byte >> 4) * 10 + (byte & 0xf) }
        return String(format: "%d.%02d", decimal(bcd >> 8 & 0xff), decimal(bcd & 0xff))
    }

    deinit {
        _ = device.pointee?.pointee.Release(device)
    }

    public func write(_ request: Request) throws {
        var data = request.data
        try send(request, direction: kUSBOut, buffer: &data)
    }

    public func read(_ request: Request, length: Int) throws -> [UInt8] {
        var data = [UInt8](repeating: 0, count: length)
        let done = try send(request, direction: kUSBIn, buffer: &data)
        return Array(data.prefix(done))
    }

    @discardableResult
    private func send(_ request: Request, direction: Int, buffer: inout [UInt8]) throws -> Int {
        guard let iface = device.pointee?.pointee else { throw ScarlettError.deviceNotFound }
        let requestType = UInt8((direction & 1) << 7 | (kUSBClass & 3) << 5 | (kUSBInterface & 0x1f))
        return try buffer.withUnsafeMutableBytes { bytes in
            var r = IOUSBDevRequestTO(
                bmRequestType: requestType,
                bRequest: request.kind.rawValue,
                wValue: request.wValue,
                wIndex: request.wIndex,
                wLength: UInt16(bytes.count),
                pData: bytes.baseAddress,
                wLenDone: 0,
                noDataTimeout: 1000,
                completionTimeout: 1000)
            let kr = iface.DeviceRequestTO(device, &r)
            guard kr == kIOReturnSuccess else { throw ScarlettError.requestFailed(request, kr) }
            return Int(r.wLenDone)
        }
    }
}
