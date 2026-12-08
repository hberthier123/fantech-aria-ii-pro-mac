import Foundation

public struct MouseSettings: Equatable {
    public static let rates = [125, 250, 500, 1000, 2000, 4000, 8000]
    static let rateCodes: [UInt8] = [8, 4, 2, 1, 16, 32, 64]
    public var pollingRate: Int
    public var stageCount: Int
    public var activeStage: Int
    public var dpi: [Int]
    public var liftOff: Int
    public var debounce: Int
    public var motionSync: Bool
    public var angleSnapping: Bool
    public var rippleControl: Bool

    func validate(maxRate: Int) throws {
        guard Self.rates.contains(pollingRate), pollingRate <= maxRate,
              (1...4).contains(stageCount), (0..<stageCount).contains(activeStage),
              dpi.count == 4, dpi.allSatisfy({ (50...26000).contains($0) && $0 % 50 == 0 }),
              (1...2).contains(liftOff), (0...20).contains(debounce) else {
            throw MouseError("Settings are outside the supported range. Use 50–26,000 DPI in steps of 50.")
        }
    }
}

public struct Snapshot {
    public let settings: MouseSettings
    public let wired: Bool
    public let profile: Int
    public let maxRate: Int
    public let battery: Int?
    public let charging: Bool
    let deviceID: UInt64
    let radioAddress: [UInt8]
}

enum Record {
    static func checked(_ data: [UInt8]) -> [UInt8] { data + [Packet.checksum(data)] }

    static func dpi(_ value: Int) -> [UInt8] {
        let index = value / 50 - 1
        let low = UInt8(truncatingIfNeeded: index)
        let high = UInt8(index >> 8)
        return checked([low, low, (high << 2) | (high << 6)])
    }

    static func decodeDPI(_ bytes: [UInt8]) throws -> Int {
        guard bytes.count == 4, Packet.checksum(bytes) == 0 else { throw invalid }
        let index = Int(bytes[0]) + Int((bytes[2] >> 2) & 3) * 256
        let dpi = (index + 1) * 50
        guard dpi <= 26000, Self.dpi(dpi) == bytes else { throw invalid }
        return dpi
    }

    static var invalid: MouseError { MouseError("The mouse returned an unfamiliar settings record. Refresh to try again.") }
}

public enum Mouse {
    public static func read() throws -> Snapshot { try read(using: Transport()) }

    private static func read(using usb: Transport) throws -> Snapshot {
        let online = try usb.send(3)
        guard online[6] == 1 else { throw MouseError("The receiver is connected. Wake the mouse and refresh.") }
        // Vendor device-info request. The reply includes customer, model and link type.
        let nonce = (0..<4).map { _ in UInt8.random(in: .min ... .max) }
        let identity = try usb.send(1, length: 8, data: nonce)
        guard identity[5] >= 7, identity[10] == 13, identity[11] == 8 else {
            throw MouseError("This receiver did not identify as a Fantech Aria II Pro XD7V2P.")
        }
        let maxRate: Int
        switch identity[12] {
        case 0, 2: maxRate = 1000 // Wireless1K, Wired1K
        case 4: maxRate = 2000    // Wireless2K
        case 1: maxRate = 4000    // Wireless4K
        case 3, 5: maxRate = 8000 // Wired8K, Wireless8K
        default: throw MouseError("The mouse reported an unknown connection type.")
        }
        let profile = try usb.send(14)
        guard profile[5] >= 1, profile[6] < 4 else { throw Record.invalid }
        let basic = try flash(usb, 0, 6)
        let sensitivity = try flash(usb, 10, 10) + flash(usb, 20, 8)
        let advanced = try flash(usb, 169, 10)
        func scalar(_ bytes: [UInt8], _ offset: Int) throws -> Int {
            guard bytes[offset] &+ bytes[offset + 1] == 0x55 else { throw Record.invalid }
            return Int(bytes[offset])
        }
        func toggle(_ offset: Int) throws -> Bool {
            let value = try scalar(advanced, offset)
            guard value <= 1 else { throw Record.invalid }
            return value == 1
        }
        let rateCode = try scalar(basic, 0)
        guard let rate = MouseSettings.rateCodes.firstIndex(of: UInt8(rateCode)) else { throw Record.invalid }
        let values = try (0..<4).map { stage in
            let offset = 2 + stage * 4
            return try Record.decodeDPI(Array(sensitivity[offset..<(offset + 4)]))
        }
        let settings = try MouseSettings(pollingRate: MouseSettings.rates[rate], stageCount: scalar(basic, 2),
                                    activeStage: scalar(basic, 4), dpi: values, liftOff: scalar(sensitivity, 0),
                                    debounce: scalar(advanced, 0), motionSync: toggle(2),
                                    angleSnapping: toggle(6), rippleControl: toggle(8))
        try settings.validate(maxRate: maxRate)
        let battery = try? usb.send(4)
        let percent = battery.flatMap { $0[5] >= 1 && $0[6] <= 100 ? Int($0[6]) : nil }
        return Snapshot(settings: settings, wired: usb.wired, profile: Int(profile[6]), maxRate: maxRate,
                        battery: percent, charging: battery?[7] == 1, deviceID: usb.registryID,
                        radioAddress: Array(online[7...9]))
    }

    private static func flash(_ usb: Transport, _ address: Int, _ length: Int) throws -> [UInt8] {
        Array(try usb.send(8, address: address, length: length)[6..<(6 + length)])
    }

    public static func apply(_ desired: MouseSettings, to previous: Snapshot) throws -> Snapshot {
        let usb = try Transport()
        let current = try read(using: usb)
        guard current.deviceID == previous.deviceID, current.profile == previous.profile,
              current.radioAddress == previous.radioAddress, current.settings == previous.settings else {
            throw MouseError("The device, profile, or settings changed. Refresh before applying edits.")
        }
        try desired.validate(maxRate: current.maxRate)
        for change in changes(from: current.settings, to: desired) {
            _ = try usb.send(7, address: change.address, length: change.bytes.count, data: change.bytes)
            guard try flash(usb, change.address, change.bytes.count) == change.bytes else {
                throw MouseError("The mouse did not confirm a change. Refresh to see which settings it saved.")
            }
        }
        let saved = try read(using: usb)
        guard saved.profile == current.profile, saved.settings == desired else {
            throw MouseError("The mouse settings changed during verification. Refresh to read them again.")
        }
        return saved
    }

    static func changes(from old: MouseSettings, to new: MouseSettings) -> [(address: Int, bytes: [UInt8])] {
        var result: [(Int, [UInt8])] = []
        func scalar(_ address: Int, _ previous: Int, _ next: Int) {
            if previous != next { result.append((address, Record.checked([UInt8(next)]))) }
        }
        for stage in old.dpi.indices where old.dpi[stage] != new.dpi[stage] {
            result.append((12 + stage * 4, Record.dpi(new.dpi[stage])))
        }
        // Store count and active stage together, including when shrinking the stage list.
        if old.stageCount != new.stageCount || old.activeStage != new.activeStage {
            result.append((2, Record.checked([UInt8(new.stageCount)]) + Record.checked([UInt8(new.activeStage)])))
        }
        scalar(10, old.liftOff, new.liftOff)
        scalar(169, old.debounce, new.debounce)
        scalar(171, old.motionSync ? 1 : 0, new.motionSync ? 1 : 0)
        scalar(175, old.angleSnapping ? 1 : 0, new.angleSnapping ? 1 : 0)
        scalar(177, old.rippleControl ? 1 : 0, new.rippleControl ? 1 : 0)
        if old.pollingRate != new.pollingRate, let index = MouseSettings.rates.firstIndex(of: new.pollingRate) {
            result.append((0, Record.checked([MouseSettings.rateCodes[index]])))
        }
        return result
    }
}
