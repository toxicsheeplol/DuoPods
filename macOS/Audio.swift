import Foundation
import CoreAudio
import AudioToolbox

struct Output: Identifiable, Equatable {
    let id: String
    let device: AudioDeviceID
    let name: String
    let bluetooth: Bool
    var airPods: Bool { name.localizedCaseInsensitiveContains("AirPods") }
}

struct Level: Equatable {
    var value: Float
    var muted: Bool
}

enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let output = kAudioDevicePropertyScopeOutput
    static let global = kAudioObjectPropertyScopeGlobal
    static let uid = "de.duopods.multi-output.v1.\(getuid())"
    typealias Address = AudioObjectPropertyAddress

    static func address(_ key: UInt32, _ scope: UInt32 = global, _ channel: UInt32 = 0) -> Address {
        Address(mSelector: key, mScope: scope, mElement: channel)
    }
    static func read<T>(_ device: UInt32, _ property: Address, _ initial: T) -> T? {
        var address = property, value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let result = withUnsafeMutableBytes(of: &value) { raw in
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw.baseAddress!)
        }
        return result == noErr && size == MemoryLayout<T>.size ? value : nil
    }
    static func writable(_ device: UInt32, _ property: Address) -> Bool {
        var address = property, flag = DarwinBoolean(false)
        return AudioObjectHasProperty(device, &address) &&
            AudioObjectIsPropertySettable(device, &address, &flag) == noErr && flag.boolValue
    }
    static func write<T>(_ device: UInt32, _ property: Address, _ value: T) -> Bool {
        var address = property
        return withUnsafeBytes(of: value) { raw in
            AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(raw.count), raw.baseAddress!) == noErr
        }
    }
    static func string(_ id: UInt32, _ key: UInt32) -> String? {
        guard let ref = read(id, address(key), Optional<Unmanaged<CFString>>.none) ?? nil else { return nil }
        return ref.takeRetainedValue() as String
    }
    static func list(_ id: UInt32, _ property: Address) -> [UInt32] {
        var address = property, size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr,
              size > 0, size % 4 == 0 else { return [] }
        var values = [UInt32](repeating: 0, count: Int(size / 4))
        let status = values.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0.baseAddress!)
        }
        return status == noErr ? Array(values.prefix(Int(size / 4))) : []
    }
    static var ids: [UInt32] { list(system, address(kAudioHardwarePropertyDevices)) }
    static var current: UInt32 { read(system, address(kAudioHardwarePropertyDefaultOutputDevice), UInt32(0)) ?? 0 }
    static func setDefault(_ id: UInt32) -> Bool {
        id != 0 && write(system, address(kAudioHardwarePropertyDefaultOutputDevice), id)
    }
    static func identifier(_ id: UInt32) -> String? { string(id, kAudioDevicePropertyDeviceUID) }
    static func outputs() -> [Output] {
        ids.compactMap { id -> Output? in
            guard let key = identifier(id), key != uid,
                  let name = string(id, kAudioObjectPropertyName),
                  (read(id, address(kAudioDevicePropertyDeviceIsAlive), UInt32(0)) ?? 1) != 0,
                  !list(id, address(kAudioDevicePropertyStreams, output)).isEmpty else { return nil }
            let transport = read(id, address(kAudioDevicePropertyTransportType), UInt32(0))
            guard transport != kAudioDeviceTransportTypeAggregate, transport != kAudioDeviceTransportTypeAutoAggregate else { return nil }
            let wireless = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
            return Output(id: key, device: id, name: name, bluetooth: wireless)
        }.sorted {
            if $0.airPods != $1.airPods { return $0.airPods }
            if $0.bluetooth != $1.bluetooth { return $0.bluetooth }
            return $0.name == $1.name ? $0.id < $1.id : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    // Virtual main preserves a device's stereo balance. Some drivers only expose scalar channels.
    static func controls(_ id: UInt32) -> [Address] {
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            let item = address(selector, output)
            if writable(id, item), read(id, item, Float(0)) != nil { return [item] }
        }
        return [UInt32(1),2].map { address(kAudioDevicePropertyVolumeScalar, output, $0) }
            .filter { writable(id, $0) }
    }
    static let mute = address(kAudioDevicePropertyMute, output)
    static func level(_ id: UInt32) -> Level? {
        let values = controls(id).compactMap { read(id, $0, Float(0)) }.filter { $0.isFinite }
        guard let value = values.max() else { return nil }
        return Level(value: max(0, min(1, value)), muted: (read(id, mute, UInt32(0)) ?? 0) != 0)
    }
    static func setVolume(_ id: UInt32, _ requested: Float) -> Bool {
        let items = controls(id)
        guard !items.isEmpty, requested.isFinite else { return false }
        let value = min(1, max(0, requested))
        let old = items.map { read(id, $0, Float(0)) ?? 0 }
        let peak = old.max() ?? 0
        for (i, prop) in items.enumerated() {
            let factor = items.count > 1 && peak > 0 ? old[i] / peak : 1
            if !write(id, prop, value * factor) {
                for j in 0..<i { _ = write(id, items[j], old[j]) }
                return false
            }
        }
        if value > 0, read(id, mute, UInt32(0)) == 1 { return write(id, mute, UInt32(0)) }
        return true
    }
    static func composition(_ first: String, _ second: String) -> [String:Any] {
        let members: [[String:Any]] = [
            [kAudioSubDeviceUIDKey: first, kAudioSubDeviceDriftCompensationKey: 0],
            [kAudioSubDeviceUIDKey: second, kAudioSubDeviceDriftCompensationKey: 1]
        ]
        return [kAudioAggregateDeviceUIDKey: uid, kAudioAggregateDeviceNameKey: "DuoPods",
                kAudioAggregateDeviceIsPrivateKey: 0, kAudioAggregateDeviceIsStackedKey: 1,
                kAudioAggregateDeviceMainSubDeviceKey: first, kAudioAggregateDeviceSubDeviceListKey: members]
    }
    static func activeCount(_ id: UInt32) -> Int {
        list(id, address(kAudioAggregateDevicePropertyActiveSubDeviceList)).count
    }
    static func ready(_ id: UInt32) -> Bool {
        activeCount(id) == 2 && !list(id, address(kAudioDevicePropertyStreams, output)).isEmpty
    }
}

// One owner per login. Only switch back when DuoPods is still the selected output.
final class Route {
    private(set) var aggregate: UInt32 = 0
    private var previous: String?
    var live: Bool { aggregate != 0 }
    private let store = UserDefaults.standard
    private let savedOutput = "previousOutput"
    private let savedMember = "firstMember"

    func recover() -> Bool {
        if let old = HAL.ids.first(where: { HAL.identifier($0) == HAL.uid }) {
            aggregate = old
            previous = store.string(forKey: savedOutput)
            return stop()
        }
        return true
    }
    func create(_ a: Output, _ b: Output) -> String? {
        guard a.id != b.id, a.device != b.device else { return "Wähle zwei verschiedene Geräte." }
        guard recover(), let original = HAL.identifier(HAL.current), original != HAL.uid else {
            return "Prüfe die aktuelle Ausgabe in den Toneinstellungen."
        }
        previous = original
        store.set(original, forKey: savedOutput)
        store.set(a.id, forKey: savedMember)
        var object: UInt32 = 0
        let status = AudioHardwareCreateAggregateDevice(HAL.composition(a.id, b.id) as CFDictionary, &object)
        guard status == noErr, object != 0 else {
            return "macOS konnte die Geräte nicht kombinieren (\(status)). Verbinde beide erneut."
        }
        aggregate = object
        return nil
    }

    @discardableResult func stop(prefer survivor: String? = nil) -> Bool {
        guard live else { return true }
        let all = HAL.ids
        guard HAL.identifier(aggregate) == HAL.uid else {
            if all.contains(aggregate) { return false }
            aggregate = 0
            return true
        }
        if HAL.current == aggregate {
            let candidates = [survivor, previous, store.string(forKey: savedMember)].compactMap { $0 }
            for key in candidates where key != HAL.uid {
                if let id = all.first(where: { HAL.identifier($0) == key }), HAL.setDefault(id) {
                    for _ in 0..<20 where HAL.current == aggregate { Thread.sleep(forTimeInterval: 0.01) }
                    if HAL.current != aggregate { break }
                }
            }
        }
        guard AudioHardwareDestroyAggregateDevice(aggregate) == noErr else { return false }
        aggregate = 0
        previous = nil
        store.removeObject(forKey: savedOutput)
        store.removeObject(forKey: savedMember)
        return true
    }
}
