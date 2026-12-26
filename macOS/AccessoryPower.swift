import Foundation
import IOKit.ps

// macOS exposes per-part power state separately from its Bluetooth level report.
// Resolve the optional accessory selector at runtime. On an OS without it the
// existing level report continues to work, with no guessed charging indicators.
enum AccessoryPower {
    typealias Record = [String:Any]
    struct Pair: Equatable {
        let id: String
        let name: String
        let charge: Charge
        let address: String?
        var product: Int? = nil
    }
    private typealias CopySources = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
    private static let copySources: CopySources? = {
        let global = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let symbol = dlsym(global, "IOPSCopyPowerSourcesByType") else { return nil }
        return unsafeBitCast(symbol, to: CopySources.self)
    }()

    static func snapshot() -> [Pair] {
        let accessories: Int32 = 4 // kIOPSSourceForAccessories
        guard let info = copySources?(accessories)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [AnyObject] else { return [] }
        let rows: [Record] = list.compactMap { source in
            IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? Record
        }
        return pairs(from: rows)
    }

    private static func clean(_ any: Any?) -> String {
        (any as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func label(_ name: String, _ part: Charge.Part) -> String {
        // With only the case present, macOS can supply a localized case name.
        guard part == .chargingCase else { return name }
        for prefix in ["Case von ", "Ladecase von ", "Case for ", "Charging Case for "] {
            if name.lowercased().hasPrefix(prefix.lowercased()) { return String(name.dropFirst(prefix.count)) }
        }
        for suffix in [" – Ladecase", " – Case", " Charging Case", " Case"] {
            if name.lowercased().hasSuffix(suffix.lowercased()) { return String(name.dropLast(suffix.count)) }
        }
        return name
    }

    private struct Reading {
        let name: String
        let part: Charge.Part
        let percent: Int
        let charging: Bool
        let product: Int?
    }

    static func pairs(from records: [Record]) -> [Pair] {
        var groups: [String:[Reading]] = [:]
        for outer in records {
            guard (outer[kIOPSIsPresentKey] as? NSNumber)?.boolValue != false else { continue }
            // Only child dictionaries can describe the individual buds. In
            // particular, never propagate a combined "Is Charging" to both.
            let parts = outer["Combined Parts"] as? [Record] ?? [outer]
            for item in parts {
                guard let part = Charge.Part(rawValue: clean(item["Part Identifier"])),
                      (item[kIOPSIsPresentKey] as? NSNumber)?.boolValue != false else { continue }
                let name = label(clean(item[kIOPSNameKey] ?? outer[kIOPSNameKey]), part)
                let product = ((item["Product ID"] ?? outer["Product ID"]) as? NSNumber)?.intValue
                let vendor = ((item["Vendor ID"] ?? outer["Vendor ID"]) as? NSNumber)?.intValue
                let models = [0x2002, 0x200f, 0x2013, 0x2019, 0x201b, 0x200e, 0x2014, 0x2024, 0x2027]
                guard vendor == nil || vendor == 76 || vendor == 0x05ac, !name.isEmpty,
                      name.localizedCaseInsensitiveContains("AirPods") || models.contains(product ?? 0)
                else { continue }
                let group = clean(item["Group Identifier"] ?? outer["Group Identifier"])
                let id = group.isEmpty ? "name:" + BluetoothReport.nameKey(name) : group.lowercased()
                guard let percent = BluetoothReport.percent(item[kIOPSCurrentCapacityKey]),
                      item[kIOPSMaxCapacityKey] == nil || BluetoothReport.percent(item[kIOPSMaxCapacityKey]) == 100
                else { continue }
                let charging = (item[kIOPSIsChargingKey] as? NSNumber) == 1
                groups[id, default: []].append(Reading(name:name, part:part, percent:percent, charging:charging, product:product))
            }
        }
        return groups.compactMap { id, items -> Pair? in
            guard let primary = items.first(where: { $0.part != .chargingCase }) ?? items.first else { return nil }
            var value = Charge()
            for part in Charge.Part.allCases {
                let hits = items.filter { $0.part == part }
                guard let hit = hits.first, hits.allSatisfy({
                    $0.percent == hit.percent && $0.charging == hit.charging
                }) else { continue }
                value[part] = hit.percent
                if hit.charging { value.charging.insert(part) }
            }
            guard value.known else { return nil }
            // A group normally has a UUID. Its last twelve digits are NOT a MAC address.
            let mac = id.count == 12 || id.count == 17 ? BluetoothReport.address(id) : nil
            return Pair(id:id, name:primary.name, charge:value, address:mac, product:primary.product)
        }.sorted { $0.name == $1.name ? $0.id < $1.id : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    struct Display: Equatable {
        var connected: [String:Charge] = [:]
        var standby: [Int:Pair] = [:]
        var positions: [String:Int] = [:]
    }

    // Audio outputs and accessory batteries have different lifetimes. A pair
    // in the case may still report power even when it has no audio endpoint.
    static func display(_ pairs: [Pair], devices: [Output], chosen: [String?],
                        fallback: [String:Charge], previous: [String:Int]) -> Display {
        let wireless = devices.filter { $0.bluetooth || $0.airPods }
        var result = Display()
        var waiting: [Pair] = []
        for output in wireless where chosen.contains(output.id) {
            result.connected[output.id] = fallback[output.id]
        }
        for pair in pairs {
            let name = BluetoothReport.nameKey(pair.name)
            let sameName = wireless.filter { BluetoothReport.nameKey($0.name) == name }
            let matching = wireless.filter { pair.address != nil && pair.address == BluetoothReport.address($0.id) }
            let matches: [Output]
            if !matching.isEmpty {
                matches = matching
            } else if sameName.isEmpty {
                waiting.append(pair)
                continue
            } else {
                guard pairs.filter({ BluetoothReport.nameKey($0.name) == name }).count == 1 else { continue }
                matches = sameName.filter { pair.address == nil || BluetoothReport.address($0.id) == nil }
            }
            guard matches.count == 1, let output = matches.first, let i = chosen.firstIndex(of:output.id) else { continue }
            result.connected[output.id] = pair.charge.fillingGaps(from:fallback[output.id])
            result.positions[pair.id] = i
        }
        // Keep a charging pair in its last free row. Never enable sharing or
        // change a selected output on the basis of battery metadata.
        var vacant = chosen.indices.filter { chosen[$0] == nil }
        for pair in waiting {
            if let i = previous[pair.id], vacant.contains(i) {
                result.standby[i] = pair
                result.positions[pair.id] = i
                vacant.removeAll { $0 == i }
            }
        }
        for pair in waiting where result.positions[pair.id] == nil && !vacant.isEmpty {
            let i = vacant.removeFirst()
            result.standby[i] = pair
            result.positions[pair.id] = i
        }
        return result
    }
}
