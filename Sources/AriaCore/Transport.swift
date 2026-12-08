import Foundation
import IOKit.hid

public struct MouseError: LocalizedError {
    public let errorDescription: String?
    public let needsInputMonitoring: Bool

    init(_ message: String, needsInputMonitoring: Bool = false) {
        errorDescription = message
        self.needsInputMonitoring = needsInputMonitoring
    }
}

// Each session, its input callback and its run loop live on the calling thread.
final class Transport {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private let device: IOHIDDevice
    private let input: UnsafeMutablePointer<UInt8>
    private let mode = "AriaControl.configuration" as CFString
    private var pending: [UInt8] = []
    private var reply: [UInt8]?
    let registryID: UInt64
    let wired: Bool

    init() throws {
        let matches = [0xf5a5, 0xf523].map { pid in
            [kIOHIDVendorIDKey: 0x3554, kIOHIDProductIDKey: pid,
             kIOHIDDeviceUsagePageKey: 0xff02, kIOHIDDeviceUsageKey: 2]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        guard let first = devices.first, devices.count == 1 else {
            throw MouseError(devices.isEmpty ? "Connect the Aria II Pro by USB cable or StrikeSpeed Pro receiver, then refresh." : "Connect one mouse or receiver at a time, then refresh.")
        }
        device = first
        var identifier: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(first), &identifier)
        registryID = identifier
        wired = (IOHIDDeviceGetProperty(first, kIOHIDProductIDKey as CFString) as? Int) == 0xf5a5
        let result = IOHIDDeviceOpen(first, 0)
        guard result == kIOReturnSuccess else {
            if result == kIOReturnNotPermitted {
                throw MouseError("Allow Aria Control in Input Monitoring so it can read replies from the mouse. Then quit and reopen the app.", needsInputMonitoring: true)
            }
            throw MouseError("macOS could not open the mouse (\(result)). Reconnect it and refresh.")
        }
        input = .allocate(capacity: 64)
        IOHIDDeviceRegisterInputReportCallback(first, input, 64, { context, result, _, _, id, data, count in
            guard let context, result == kIOReturnSuccess, id == 8 else { return }
            let session = Unmanaged<Transport>.fromOpaque(context).takeUnretainedValue()
            var bytes = Array(UnsafeBufferPointer(start: data, count: count))
            if count == 16 { bytes.insert(8, at: 0) }
            if Packet.matches(bytes, request: session.pending) { session.reply = bytes }
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(first, CFRunLoopGetCurrent(), mode)
    }

    deinit {
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), mode)
        IOHIDDeviceRegisterInputReportCallback(device, input, 64, nil, nil)
        IOHIDDeviceClose(device, 0)
        input.deallocate()
    }

    func send(_ command: UInt8, address: Int = 0, length: Int = 0, data: [UInt8] = []) throws -> [UInt8] {
        pending = Packet.request(command, address: address, length: length, data: data)
        reply = nil
        // Sleeping receivers occasionally drop the first query. Only replay reads.
        for _ in 0..<(command == 7 ? 1 : 2) {
            let result = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 8, pending, pending.count)
            guard result == kIOReturnSuccess else { throw MouseError("USB transfer failed (\(result)). Reconnect the mouse and refresh.") }
            let deadline = ProcessInfo.processInfo.systemUptime + 1.2
            while reply == nil && ProcessInfo.processInfo.systemUptime < deadline {
                CFRunLoopRunInMode(CFRunLoopMode(rawValue: mode), 0.025, true)
            }
            if reply != nil { break }
        }
        guard let reply else { throw MouseError("The mouse did not answer. Move it to wake it, then refresh.") }
        guard reply[2] == 0 else { throw MouseError("The mouse rejected the request (status \(reply[2])). Refresh to read its current settings.") }
        return reply
    }
}

enum Packet {
    static func checksum<S: Sequence>(_ bytes: S) -> UInt8 where S.Element == UInt8 {
        bytes.reduce(0x55, &-)
    }

    static func request(_ command: UInt8, address: Int, length: Int, data: [UInt8]) -> [UInt8] {
        precondition((0...10).contains(length) && data.count <= length)
        var frame: [UInt8] = [8, command, 0, UInt8(address >> 8), UInt8(truncatingIfNeeded: address), UInt8(length)]
        frame += data + Array(repeating: 0, count: 10 - data.count)
        return frame + [checksum(frame)]
    }

    static func matches(_ response: [UInt8], request: [UInt8]) -> Bool {
        guard request.count == 17, response.count == 17, response[0...1] == request[0...1],
              checksum(response) == 0 else { return false }
        if request[1] == 7 || request[1] == 8 {
            return response[3...4] == request[3...4] && (response[2] != 0 || request[1] == 7 || response[5] == request[5])
        }
        return true
    }
}
