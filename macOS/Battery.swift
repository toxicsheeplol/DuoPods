import Foundation

struct Charge: Equatable {
    enum Part: String, CaseIterable {
        case left = "Left", right = "Right", chargingCase = "Case"
    }
    var left: Int?
    var right: Int?
    var chargingCase: Int?
    // A missing flag is never inferred from capacity or from another part.
    var charging: Set<Part> = []
    var known: Bool { left != nil || right != nil || chargingCase != nil }
    subscript(part: Part) -> Int? {
        get {
            switch part {
            case .left: return left
            case .right: return right
            case .chargingCase: return chargingCase
            }
        }
        set {
            switch part {
            case .left: left = newValue
            case .right: right = newValue
            case .chargingCase: chargingCase = newValue
            }
        }
    }

    func fillingGaps(from fallback: Charge?) -> Charge {
        var merged = self
        for part in Part.allCases where self[part] == nil { merged[part] = fallback?[part] }
        return merged
    }
}

enum BluetoothReport {
    struct Entry {
        let name: String
        let address: String?
        let charge: Charge
    }

    // Never use a combined or "main" level as an estimate for two separate cells.
    static func percent(_ value: Any?) -> Int? {
        guard let value else { return nil }
        if let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
        var raw = String(describing: value).trimmingCharacters(in:.whitespacesAndNewlines)
        if raw.hasSuffix("%") { raw.removeLast() }
        raw = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty, let n=Double(raw), n.isFinite, (0...100).contains(n), n.rounded()==n else { return nil }
        return Int(n)
    }
    static func nameKey(_ name:String) -> String {
        name.replacingOccurrences(of:"’",with:"'").trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
    }
    static func address(_ string:String) -> String? {
        let input = string.uppercased()
        let regex = #"(?<![A-F0-9])(?:[A-F0-9]{2}[:-]){5}[A-F0-9]{2}(?![A-F0-9])|(?<![A-F0-9])[A-F0-9]{12}(?![A-F0-9])"#
        guard let range = input.range(of:regex,options:.regularExpression) else {return nil}
        let result=String(input[range].filter { $0.isHexDigit })
        return result=="000000000000" || result=="FFFFFFFFFFFF" ? nil : result
    }
    static func parse(_ data:Data) -> [Entry] {
        typealias Object = [String:Any]
        guard let root = try? JSONSerialization.jsonObject(with:data) as? Object,
              let reports = root["SPBluetoothDataType"] as? [Object] else {return []}
        var entries:[Entry]=[]
        for report in reports {
            var groups=report["device_connected"] as? [Object] ?? []
            if let group=report["device_connected"] as? Object {groups.append(group)}
            for group in groups {
                for (name, raw) in group {
                    guard let info=raw as? Object else {continue}
                    var map:Object=[:]
                    for (key,value) in info {map[key.lowercased().filter(\.isLetter)]=value}
                    func component(_ part:String) -> Int? {
                        for prefix in ["devicebatterylevel","devicebatterypercent","batterypercent","batterylevel"] {
                            if let p=percent(map[prefix+part]) {return p}
                        }
                        return nil
                    }
                    let level=Charge(left:component("left"),right:component("right"),
                                     chargingCase:component("case") ?? component("chargingcase"))
                    entries.append(Entry(name:nameKey(name),address:address(map["deviceaddress"] as? String ?? ""),charge:level))
                }
            }
        }
        return entries
    }

    static func match(_ reports:[Entry], devices:[Output]) -> [String:Charge] {
        let devices=devices.filter { $0.bluetooth || $0.airPods }
        var result:[String:Charge]=[:]
        for output in devices {
            let uid=address(output.id)
            if let uid {
                let hits=reports.filter { $0.address==uid }
                if hits.count==1 {result[output.id]=hits[0].charge;continue}
                if hits.count>1 {continue}
            }
            let key=nameKey(output.name)
            let byName=reports.filter { $0.name==key }
            guard !key.isEmpty, byName.count==1, devices.filter({nameKey($0.name)==key}).count==1 else {continue}
            if let addr=byName[0].address, uid != nil || devices.contains(where:{address($0.id)==addr}) {continue}
            result[output.id]=byName[0].charge
        }
        return result
    }
    static func connected() -> [Entry] {
        let task=Process(), pipe=Pipe()
        task.executableURL=URL(fileURLWithPath:"/usr/sbin/system_profiler")
        task.arguments=["-json","-timeout","6","SPBluetoothDataType"]
        task.standardOutput=pipe
        task.standardError=FileHandle.nullDevice
        do {try task.run()} catch {return []}
        let timeout=DispatchWorkItem { if task.isRunning {task.terminate()} }
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+9,execute:timeout)
        defer {timeout.cancel()}
        let bytes=pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return task.terminationStatus==0 ? parse(bytes) : []
    }
}
