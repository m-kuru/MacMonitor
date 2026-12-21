import Foundation
import IOKit

final class TemperatureReader {
    private static let floatType = fourCharacterCode("flt ")
    private static let floatSize = UInt32(MemoryLayout<Float>.size)

    private var cpuKeys: [UInt32]
    private var connection: io_connect_t = IO_OBJECT_NULL
    private var floatKeys: [UInt32] = []
    private lazy var dieSensors = DieTemperatureSensors()

    init(chip: String = CPUSensorKeys.currentChip) {
        cpuKeys = CPUSensorKeys.forChip(chip).map(Self.fourCharacterCode)
    }

    deinit {
        disconnect()
    }

    // Core sensors when we know the chip, the general die sensors otherwise.
    func readCelsius() -> Double? {
        if !cpuKeys.isEmpty, connectIfNeeded() {
            if let hottest = floatKeys.compactMap(readProbe).max() {
                return hottest
            }
            disconnect()
        }
        return dieSensors?.hottestCelsius()
    }

    private func connectIfNeeded() -> Bool {
        guard connection == IO_OBJECT_NULL else { return true }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(service) }

        var client: io_connect_t = IO_OBJECT_NULL
        guard IOServiceOpen(service, mach_task_self_, 0, &client) == kIOReturnSuccess else {
            return false
        }
        connection = client
        floatKeys = cpuKeys.filter { key in
            guard let info = call(.readKeyInfo, key: key) else { return false }
            return info.word(at: SMCMessage.dataSize) == Self.floatSize
                && info.word(at: SMCMessage.dataType) == Self.floatType
        }
        if floatKeys.isEmpty {
            // None of the expected keys exist, so stop trying the SMC.
            cpuKeys = []
            disconnect()
            return false
        }
        return true
    }

    private func disconnect() {
        if connection != IO_OBJECT_NULL {
            IOServiceClose(connection)
            connection = IO_OBJECT_NULL
        }
        floatKeys.removeAll()
    }

    private func readProbe(_ key: UInt32) -> Double? {
        guard let reply = call(.readKey, key: key, dataSize: Self.floatSize) else {
            return nil
        }
        let reading = Float(bitPattern: reply.word(at: SMCMessage.payload))
        guard reading > 0, reading <= 130 else { return nil }
        return Double(reading)
    }

    private func call(_ command: SMCMessage.Command, key: UInt32, dataSize: UInt32 = 0) -> SMCMessage? {
        var request = SMCMessage()
        request.setWord(key, at: SMCMessage.key)
        request.setWord(dataSize, at: SMCMessage.dataSize)
        request.bytes[SMCMessage.command] = command.rawValue

        var response = SMCMessage()
        var size = SMCMessage.size
        let result = request.bytes.withUnsafeBytes { input in
            response.bytes.withUnsafeMutableBytes { output in
                IOConnectCallStructMethod(
                    connection, SMCMessage.selector, input.baseAddress, input.count,
                    output.baseAddress, &size
                )
            }
        }
        guard result == kIOReturnSuccess,
              size == SMCMessage.size,
              response.bytes[SMCMessage.result] == 0 else {
            return nil
        }
        return response
    }

    private static func fourCharacterCode(_ key: String) -> UInt32 {
        key.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

// Byte offsets inside the 80-byte AppleSMC message.
private struct SMCMessage {
    enum Command: UInt8 {
        case readKey = 5
        case readKeyInfo = 9
    }

    static let selector: UInt32 = 2
    static let size = 80
    static let key = 0
    static let dataSize = 28
    static let dataType = 32
    static let result = 40
    static let command = 42
    static let payload = 48

    var bytes = [UInt8](repeating: 0, count: size)

    func word(at offset: Int) -> UInt32 {
        bytes.withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
        }
    }

    mutating func setWord(_ value: UInt32, at offset: Int) {
        bytes.withUnsafeMutableBytes {
            $0.storeBytes(of: value.littleEndian, toByteOffset: offset, as: UInt32.self)
        }
    }
}

// Reads the "PMU tdie" sensors that every Apple silicon chip has.
// These are private APIs, so they're looked up at runtime and skipped if missing.
private final class DieTemperatureSensors {
    private typealias CreateClient = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatching = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias CopyServices = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEvent = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias FloatValue = @convention(c) (AnyObject, UInt32) -> Double

    private static let temperatureEvent: Int64 = 15
    private static let temperatureField = UInt32(temperatureEvent << 16)
    private static let refreshInterval = 60

    private let createClient: CreateClient
    private let setMatching: SetMatching
    private let copyServices: CopyServices
    private let copyProperty: CopyProperty
    private let copyEvent: CopyEvent
    private let floatValue: FloatValue
    private var client: AnyObject?
    private var sensors: [AnyObject] = []
    private var readsUntilRefresh = 0

    init?() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
            return nil
        }
        func load<T>(_ name: String, as _: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard let createClient = load("IOHIDEventSystemClientCreate", as: CreateClient.self),
              let setMatching = load("IOHIDEventSystemClientSetMatching", as: SetMatching.self),
              let copyServices = load("IOHIDEventSystemClientCopyServices", as: CopyServices.self),
              let copyProperty = load("IOHIDServiceClientCopyProperty", as: CopyProperty.self),
              let copyEvent = load("IOHIDServiceClientCopyEvent", as: CopyEvent.self),
              let floatValue = load("IOHIDEventGetFloatValue", as: FloatValue.self) else {
            return nil
        }
        self.createClient = createClient
        self.setMatching = setMatching
        self.copyServices = copyServices
        self.copyProperty = copyProperty
        self.copyEvent = copyEvent
        self.floatValue = floatValue
    }

    func hottestCelsius() -> Double? {
        if readsUntilRefresh <= 0 || sensors.isEmpty {
            sensors = discoverSensors()
            readsUntilRefresh = Self.refreshInterval
        }
        readsUntilRefresh -= 1

        return sensors.compactMap { sensor -> Double? in
            guard let event = copyEvent(sensor, Self.temperatureEvent, 0, 0)?.takeRetainedValue() else {
                return nil
            }
            let celsius = floatValue(event, Self.temperatureField)
            return celsius.isFinite && celsius > 0 && celsius <= 130 ? celsius : nil
        }.max()
    }

    private func discoverSensors() -> [AnyObject] {
        // Keep the client alive, the services depend on it.
        guard let client = client ?? createClient(kCFAllocatorDefault)?.takeRetainedValue() else { return [] }
        self.client = client
        // 0xFF00 / 5 = Apple's temperature sensors.
        _ = setMatching(client, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary)
        guard let services = copyServices(client)?.takeRetainedValue() as? [AnyObject] else { return [] }
        return services.filter { service in
            let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String
            return name?.contains("tdie") == true
        }
    }
}
