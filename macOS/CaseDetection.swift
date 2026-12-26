import Foundation

// Only public battery and lid fields of the Apple proximity message are read.
// The CoreBluetooth buffer includes the little-endian company ID.
struct CaseSignal: Equatable {
    let product: Int
    let open: Bool
    let counter: Int
    let charge: Charge

    static func decode(_ manufacturer: Data) -> CaseSignal? {
        guard manufacturer.count >= 29 else { return nil }
        let bytes = manufacturer.prefix(11)
        let i = bytes.startIndex
        guard bytes[i] == 0x4c, bytes[i+1] == 0, bytes[i+2] == 7, bytes[i+3] == 25,
              bytes[i+4] == 1, bytes[i+6] == 0x20 else { return nil }
        let product = Int(bytes[i+5]) + 0x2000
        guard [0x2002,0x200f,0x2013,0x2019,0x201b,0x200e,0x2014,0x2024,0x2027].contains(product) else {return nil}
        let status = bytes[i+7], buds = bytes[i+8], flags = bytes[i+9], lid = bytes[i+10]
        // Outside the case the buds can keep advertising an old lid byte.
        guard status & 0x54 != 0, status != 0xff, lid != 0xff else {return nil}
        let leftSends = status & 0x20 != 0
        func level(_ n:UInt8) -> Int? { n <= 10 ? Int(n)*10 : nil }
        let low = level(buds & 15), high = level(buds >> 4)
        var charge = Charge(left:leftSends ? low : high, right:leftSends ? high : low, chargingCase:level(flags & 15))
        if charge.left != nil && flags & (leftSends ? 0x10 : 0x20) != 0 { charge.charging.insert(.left) }
        if charge.right != nil && flags & (leftSends ? 0x20 : 0x10) != 0 { charge.charging.insert(.right) }
        if charge.chargingCase != nil && flags & 0x40 != 0 { charge.charging.insert(.chargingCase) }
        let open = lid & 8 == 0
        guard !open || charge.known else { return nil }
        return CaseSignal(product:product,open:open,counter:Int(lid & 7),charge:charge)
    }

}

enum CaseEvent: Equatable {
    case present(String,CaseContent)
    case refresh(String,CaseContent)
    case close(String)
}

// A physical opening can produce many successive broadcasts plus macOS power
// notifications. Manual dismissal and timeout never re-arm a still-open lid.
struct CaseDetection {
    private struct Lid {
        var counter: Int?
        var closed = false
        var shown: TimeInterval?
        var lastSignal: TimeInterval?
        var lastSeen: TimeInterval = 0
        var supplemental: Charge?
        var radioName: String?
    }
    private var lids: [String:Lid] = [:]
    private var routing: [UUID:String] = [:]
    private(set) var pairs: [AccessoryPower.Pair] = []
    private var initialized = false
    private let boot: TimeInterval
    static let duration: TimeInterval = 8

    init(now:TimeInterval) { boot = now }

    // The radio report can arrive before the first full power report. When
    // that happens keep the on-screen identity and the original timeout.
    private func key(for pair:AccessoryPower.Pair, among snapshot:[AccessoryPower.Pair]? = nil) -> String {
        let name = BluetoothReport.nameKey(pair.name)
        let provisional = "paired:" + name
        if lids[provisional] != nil && (snapshot ?? pairs).filter({ BluetoothReport.nameKey($0.name) == name }).count == 1 {
            return provisional
        }
        return pair.id
    }

    // Keep the live event key so a close or an updated level also reaches a
    // manually opened card. An incomplete system snapshot must not hide the
    // other pair. Never join two sources with ambiguous, identical names.
    func preview(_ current:[AccessoryPower.Pair],fallback:[CaseContent],now:TimeInterval) -> [(String,CaseContent)] {
        var result: [(String,CaseContent)] = []
        func fresh(_ value:Lid) -> Bool {
            !value.closed && now - (value.lastSignal ?? -.infinity) < Self.duration
        }
        func known(_ name:String) -> Bool {
            result.contains { BluetoothReport.nameKey($0.1.name) == BluetoothReport.nameKey(name) }
        }
        for pair in current.prefix(2) {
            let id = key(for:pair,among:current)
            let signal = lids[id].flatMap { fresh($0) ? $0.supplemental : nil }
            let name = BluetoothReport.nameKey(pair.name)
            let menu = fallback.filter { BluetoothReport.nameKey($0.name) == name }
            let unique = menu.count == 1 && current.filter({BluetoothReport.nameKey($0.name) == name}).count == 1
            result.append((id,CaseContent(pair,supplement:signal,menu:unique ? menu[0].charge : nil)))
        }
        for (id,lid) in lids.sorted(by:{$0.value.lastSeen > $1.value.lastSeen}) where result.count < 2 && fresh(lid) {
            guard let name = lid.radioName, let levels = lid.supplemental, !known(name) else { continue }
            result.append((id,CaseContent(name:name,charge:levels,approximate:Set(Charge.Part.allCases))))
        }
        let reported = result
        for (i,item) in fallback.enumerated() where result.count < 2 {
            if reported.contains(where:{BluetoothReport.nameKey($0.1.name) == BluetoothReport.nameKey(item.name)}) {continue}
            result.append(("preview-\(i)",item))
        }
        return result.isEmpty ? [("empty",CaseContent(name:"AirPods",charge:Charge()))] : result
    }

    mutating func system(_ current: [AccessoryPower.Pair], now:TimeInterval) -> [CaseEvent] {
        let old = pairs
        pairs = current
        var events: [CaseEvent] = []
        for pair in current {
            let key = key(for:pair)
            let previous = old.first { $0.id == pair.id }
            var lid = lids[key] ?? Lid()
            let recentlySeen = now - (lid.lastSignal ?? -.infinity) < Self.duration
            let recentCard = now - (lid.shown ?? -.infinity) < Self.duration
            lid.lastSeen = now
            let content = CaseContent(pair, supplement:recentlySeen && !lid.closed ? lid.supplemental : nil)
            // Fallback for macOS versions that withhold manufacturer bytes.
            // Never open a card just for a percentage or charging change.
            let newCase = previous?.charge.chargingCase == nil && pair.charge.chargingCase != nil
            let complete = pair.charge.left != nil && pair.charge.right != nil
            let wasIncomplete = previous?.charge.left == nil || previous?.charge.right == nil
            let newPair = pair.charge.chargingCase != nil && complete && wasIncomplete
            if initialized && now-boot >= 1.2 && !recentlySeen && !recentCard && (newCase || newPair) {
                lid.shown = now
                lid.closed = false
                lid.counter = nil
                events.append(.present(key,content))
            } else if previous != pair {
                events.append(.refresh(key,content))
            }
            lids[key] = lid
        }
        // Keep only short-lived in-memory episode state for disappeared cases.
        lids = lids.filter { now-$0.value.lastSeen < 90 }
        routing = routing.filter { lids[$0.value] != nil }
        initialized = true
        return events
    }

    private func systemPair(for signal: CaseSignal, token: UUID, name:String?) -> AccessoryPower.Pair? {
        let valid = pairs.filter { $0.product == nil || $0.product == signal.product }
        if let direct = valid.first(where:{ $0.id == token.uuidString.lowercased() }) { return direct }
        if let assigned = routing[token], let known = valid.first(where: { key(for:$0) == assigned }) {return known}
        if let name, !name.isEmpty {
            let matches = valid.filter { BluetoothReport.nameKey($0.name) == BluetoothReport.nameKey(name) }
            if matches.count == 1 {return matches[0]}
            // A different advertised name rules out a level-only match.
            if matches.isEmpty {return nil}
        }
        // Do not identify a pair just because another device has the same model.
        let consistent = valid.filter { item in
            var shared = 0
            for part in Charge.Part.allCases {
                guard let a = item.charge[part], let b = signal.charge[part] else {continue}
                if abs(a-b)>10 {return false}
                shared += 1
            }
            return shared >= 2
        }
        return consistent.count == 1 ? consistent.first : nil
    }

    mutating func radio(_ signal:CaseSignal, token:UUID, name:String?, strength:Int,
                        pairedNames:[String], now:TimeInterval) -> CaseEvent? {
        let pair = systemPair(for:signal,token:token,name:name)
        let key: String
        let content: CaseContent
        if let pair {
            key = self.key(for:pair)
            content = CaseContent(pair,supplement:signal.charge)
        } else if let id = routing[token], !signal.open {
            return close(id,now:now)
        } else {
            // If the accessory report is unavailable, require a unique,
            // locally paired name, not merely a nearby AirPods advertisement.
            guard let name, !name.isEmpty, strength >= -65,
                  !pairs.contains(where:{BluetoothReport.nameKey($0.name)==BluetoothReport.nameKey(name)}),
                  pairedNames.filter({ BluetoothReport.nameKey($0) == BluetoothReport.nameKey(name) }).count == 1
            else { return nil }
            key = "paired:" + BluetoothReport.nameKey(name)
            content = CaseContent(name:name,charge:signal.charge,approximate:Set(Charge.Part.allCases))
        }
        guard !signal.open || (strength >= -72 && strength < 0) else {return nil}
        if routing.count >= 24 && routing[token] == nil {routing.removeAll(keepingCapacity:true)}
        routing[token] = key
        if !signal.open { return close(key,now:now) }
        var lid = lids[key] ?? Lid()
        let age = now - (lid.shown ?? -.infinity)
        let first = lid.counter == nil || now - (lid.lastSignal ?? -.infinity) > 90
        let changed = !first && lid.counter != signal.counter
        let newEpisode = lid.closed || changed || (first && age > Self.duration)
        // A confirmed close followed by an open is a real new gesture,
        // including a quick reversal while the card is still on screen.
        let present = newEpisode && now-boot >= 1.2 && (lid.closed || age > 0.65)
        lid.closed = false
        lid.counter = signal.counter
        lid.lastSeen = now
        lid.lastSignal = now
        lid.supplemental = signal.charge
        lid.radioName = content.name
        if present { lid.shown = now }
        lids[key] = lid
        if present { return .present(key,content) }
        if age <= Self.duration { return .refresh(key,content) }
        return nil
    }

    private mutating func close(_ key:String, now:TimeInterval) -> CaseEvent {
        var lid = lids[key] ?? Lid()
        lid.closed = true
        lid.lastSeen = now
        lid.lastSignal = now
        lid.supplemental = nil
        lids[key] = lid
        return .close(key)
    }
}
