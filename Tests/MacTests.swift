import Foundation
import SwiftUI
import CoreAudio

@main
struct Tests {
    static func main() {
        checkCharging()
        checkRefresh()
        let a = Output(id:"a",device:10,name:"AirPods Pro von Alex",bluetooth:true)
        let b = Output(id:"b",device:11,name:"AirPods von Lea",bluetooth:true)
        let speaker = Output(id:"c",device:12,name:"Mac",bluetooth:false)
        precondition(Selection.matched([nil,nil],[speaker]) == [nil,nil])
        precondition(Selection.matched([nil,nil],[speaker,a,b]) == ["a","b"])
        precondition(Selection.matched(["a","b"],[b]) == [nil,"b"])
        precondition(Selection.matched(["a","a"],[a,b]) == ["a","b"])
        precondition(Selection.matched(["c","a"],[b,a,speaker]) == ["c","a"])
        let json = #"""
        {"SPBluetoothDataType":[{"device_connected":[
          {"AirPods Pro":{"device_address":"12-33-44-55-66-77","device_batteryLevelLeft":"95 %","device_batteryLevelRight":"72%","device_batteryLevelCase":23}},
          {"AirPods Pro":{"device_address":"AA:BB:CC:DD:EE:FF","device_batteryLevelLeft":5,"device_batteryLevelRight":"100 %","device_batteryLevelCase":"–"}},
          {"AirPods von Lea":{"device_batteryLevelLeft":"37 %","device_batteryLevelMain":"59 %"}}
        ],"device_not_connected":[{"Unused":{"device_batteryLevelCase":"82 %"}}]}]}
        """#
        let entries = BluetoothReport.parse(Data(json.utf8))
        precondition(entries.count == 3)
        let x=Output(id:"AA-BB-CC-DD-EE-FF:output",device:21,name:"AirPods Pro",bluetooth:true)
        let y=Output(id:"12:33:44:55:66:77:output",device:22,name:"AirPods Pro",bluetooth:true)
        let byID=BluetoothReport.match(entries,devices:[x,y,b])
        precondition(byID[x.id] == Charge(left:5,right:100,chargingCase:nil))
        precondition(byID[y.id] == Charge(left:95,right:72,chargingCase:23))
        precondition(byID[b.id] == Charge(left:37,right:nil,chargingCase:nil))
        precondition(BluetoothReport.match(entries,devices:[Output(id:"unknown",device:9,name:"AirPods Pro",bluetooth:true)]).isEmpty)
        precondition(BluetoothReport.parse(Data([0])).isEmpty)
        for bad in ["101 %","unbekannt","-4","3.3 %","255"] {precondition(BluetoothReport.percent(bad)==nil)}
        precondition(BluetoothReport.percent(true)==nil && BluetoothReport.percent("0%")==0)
        print("Battery identities, absent readings, invalid values & side assignment OK")
        let config = HAL.composition("a","b")
        precondition(config["stacked"] as? Int == 1 && config["master"] as? String == "a")
        let devices = config["subdevices"] as! [[String:Any]]
        precondition(devices.count == 2 && devices[1]["drift"] as? Int == 1)
        precondition(devices[0]["uid"] as? String == "a" && devices[1]["uid"] as? String == "b")
        precondition(Route().create(a,a) != nil)
        print("Selection & routing OK")
        if CommandLine.arguments.contains("--hardware") {
            let current = HAL.current
            let all = HAL.outputs()
            print("Outputs:",all.count,"Bluetooth:",all.filter(\.bluetooth).count,
                  "Volume controls:",all.filter{HAL.level($0.device) != nil}.count)
            guard let first = all.first else { fatalError("No outputs") }
            var test = HAL.composition(first.id, "unused")
            test["private"] = 1
            test["uid"] = "de.duopods.private-test." + UUID().uuidString
            test["name"] = "DuoPods Private Test"
            test["subdevices"] = [["uid":first.id,"drift":0]]
            var group: AudioObjectID = 0
            let status = AudioHardwareCreateAggregateDevice(test as CFDictionary,&group)
            precondition(status == 0)
            for _ in 0..<20 where HAL.activeCount(group) < 1 { Thread.sleep(forTimeInterval: 0.1) }
            let active = HAL.activeCount(group)
            let streams = HAL.list(group, HAL.address(kAudioDevicePropertyStreams,HAL.output)).count
            let cleanup = AudioHardwareDestroyAggregateDevice(group)
            print("Private multi-output: active=\(active), streams=\(streams), cleanup=\(cleanup), unchanged default=\(HAL.current == current)")
            precondition(active == 1 && streams > 0 && cleanup == 0 && HAL.current == current)
        }
        if CommandLine.arguments.contains("--preview") {
            _ = NSApplication.shared
            let mixer = Mixer()
            let waiting = standbyTest()
            preview(waiting, "standby")
            preview(waiting, "standby-dark", dark:true)
            preview(mixer, "empty")
            preview(mixer, "empty-dark", dark:true)
            mixer.devices = [a,b]
            mixer.chosen = [a.id,b.id]
            mixer.levels = [Level(value:0.38, muted:false),Level(value:0.57, muted:false)]
            mixer.batteries=[a.id:Charge(left:94,right:88,chargingCase:73, charging:[.left,.chargingCase]),
                              b.id:Charge(left:67,right:61,chargingCase:18, charging:[.right])]
            mixer.phase = .sharing
            preview(mixer, "sharing")
            preview(mixer, "sharing-dark", dark:true)
            mixer.phase = .idle
            preview(mixer, "ready")
            let sharing=Mixer()
            sharing.devices=[a,b]
            sharing.chosen=[a.id,b.id]
            sharing.levels=mixer.levels
            sharing.batteries=mixer.batteries
            sharing.phase = .sharing
            let sample=HStack(spacing:31) {
                Panel(mixer:mixer).environment(\.colorScheme,.light)
                    .background(Color.white).clipShape(RoundedRectangle(cornerRadius:26,style:.continuous))
                Panel(mixer:sharing).environment(\.colorScheme,.dark)
                    .background(Color(white:0.12)).clipShape(RoundedRectangle(cornerRadius:26,style:.continuous))
            }
            .compositingGroup()
            .shadow(color:Color(red:0.13,green:0.2,blue:0.35).opacity(0.18),radius:15,y:9)
            .padding(.horizontal,40).padding(.top,30).padding(.bottom,40)
            .background(LinearGradient(colors:[Color(red:0.8,green:0.89,blue:0.99),Color(red:0.91,green:0.925,blue:0.96),Color(red:0.79,green:0.83,blue:0.92)],startPoint:.topLeading,endPoint:.bottomTrailing))
            let sheet = ImageRenderer(content:sample)
            sheet.scale=2
            let png=NSBitmapImageRep(data:sheet.nsImage!.tiffRepresentation!)!.representation(using:.png,properties:[:])!
            try! png.write(to:URL(fileURLWithPath:"DuoPods-Vorschau.png"))
            mixer.page = .help
            preview(mixer, "help")
            mixer.page = .paired
            preview(mixer,"paired")
            mixer.page = .home
            mixer.chosen[1] = nil
            mixer.levels[1] = nil
            preview(mixer, "partial")
            mixer.message = "Beide Ausgänge müssen aktiv sein. Verbinde sie neu und versuche es erneut."
            preview(mixer, "error")
            let long = Output(id:"c",device:12,name:"AirPods Pro von Alexander Maximilian (mit Ladecase)",bluetooth:true)
            mixer.devices = [long,b]
            mixer.chosen = [long.id,b.id]
            mixer.levels = [Level(value:0.85,muted:true), Level(value:1,muted:false)]
            mixer.batteries[long.id] = Charge(left:100,right:100,chargingCase:100,charging:Set(Charge.Part.allCases))
            mixer.batteries[b.id] = Charge(left:0,right:10,chargingCase:18,charging:Set(Charge.Part.allCases))
            preview(mixer, "overflow")
            preview(mixer, "overflow-dark", dark:true)
        }
    }
    @MainActor static func preview(_ model: Mixer, _ name: String, dark: Bool = false) {
        let renderer = ImageRenderer(content: Panel(mixer:model).background(dark ? Color(white:0.12) : .white).environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = 2
        let image = renderer.nsImage!
        let rep = NSBitmapImageRep(data:image.tiffRepresentation!)!
        try! rep.representation(using: .png, properties: [:])!.write(to:URL(fileURLWithPath: name+".png"))
    }
}

extension Tests {
    static func checkCharging() {
        typealias Source = AccessoryPower.Record
        let first = Output(id:"11:22:33:44:55:66:output",device:10,name:"AirPods Pro von Alex",bluetooth:true)
        let second = Output(id:"FF:AA:BB:CC:DD:EE:output",device:11,name:"AirPods von Lea",bluetooth:true)
        let both = [first,second]
        let selection = [first.id,second.id]
        let partIDs = ["Left","Right","Case"]
        func part(_ p:Int, _ charging:Bool, _ level:Int, _ output:Output = first) -> Source {
            let name = p == 2 ? "Case von " + output.name : output.name
            return ["Group Identifier":"group-\(output.device)","Name":name,
                    "Part Identifier":partIDs[p],"Vendor ID":76,"Product ID":8212,
                    "Current Capacity":level,"Max Capacity":100,"Is Charging":charging,"Is Present":true]
        }
        let fallback = [first.id:Charge(left:94,right:95,chargingCase:88),second.id:Charge(left:88,right:30,chargingCase:86)]
        for flags in 0..<64 {
            var sample:[Source] = []
            for index in 0..<2 {
                let output = both[index]
                let parts = (0..<3).map { side in
                    part(side, flags & (1 << (index*3+side)) != 0, index*10+side, output)
                }
                // The combined status intentionally contradicts the first bud.
                sample.append(["Name":output.name,"Part Identifier":"Combined",
                               "Combined Parts":[parts[1],parts[0]],"Is Charging":flags & (1 << (index*3)) == 0])
                sample.append(parts[2])
            }
            let pairs = AccessoryPower.pairs(from:sample.reversed())
            let view = AccessoryPower.display(pairs,devices:both.reversed(),chosen:selection,
                                              fallback:fallback,previous:[:])
            precondition(view.standby.isEmpty && view.connected.count == 2)
            for i in 0..<2 {
                let c = view.connected[both[i].id]!
                for (p,cell) in Charge.Part.allCases.enumerated() {
                    precondition(c[cell] == i*10+p)
                    precondition(c.charging.contains(cell) == (flags & (1 << (i*3+p)) != 0))
                }
            }
        }
        let live = AccessoryPower.pairs(from:[part(0,true,100),part(2,false,12)])
        let waiting = AccessoryPower.display(live,devices:[],chosen:[nil,nil],
                                             fallback:[:],previous:[live[0].id:1])
        precondition(waiting.connected.isEmpty && waiting.standby[1]?.name == first.name)
        precondition(waiting.standby[1]?.charge == Charge(left:100,right:nil,chargingCase:12,charging:[.left]))
        let awake = AccessoryPower.display(live,devices:[first],chosen:[first.id,nil],
                                           fallback:fallback,previous:waiting.positions)
        precondition(awake.standby.isEmpty && awake.connected[first.id] == Charge(left:100,right:95,chargingCase:12,charging:[.left]))
        let cleared = AccessoryPower.display([],devices:[first],chosen:[first.id,nil],
                                             fallback:fallback,previous:awake.positions)
        precondition(cleared.connected[first.id] == fallback[first.id])
        let unplugged = AccessoryPower.pairs(from:[part(0,false,100),part(1,false,100),part(2,false,25)])
        precondition(unplugged.count == 1 && unplugged[0].charge.charging.isEmpty)

        var stale = part(0,true,83)
        stale["Is Present"] = false
        var unsupported = part(2,true,24)
        unsupported["Vendor ID"] = 123
        var partial = part(0,true,15)
        partial["Is Charging"] = nil
        partial["Is Charged"] = 1
        var paused = part(1,true,23)
        paused["Is Charging"] = 0
        paused["Power Source State"] = "AC Power"
        let safe = AccessoryPower.pairs(from:[stale,unsupported,partial,paused,
            ["Part Identifier":"Combined","Name":first.name,"Is Charging":true,"Current Capacity":48],
            part(2,true,255)])
        precondition(safe.count == 1 && safe[0].charge == Charge(left:15,right:23,chargingCase:nil))

        var left = part(0,true,40)
        left["Group Identifier"] = "only-first"
        var other = part(0,false,30)
        other["Group Identifier"] = "only-second"
        let same = Output(id:second.id,device:11,name:first.name,bluetooth:true)
        let ambiguous = AccessoryPower.display(AccessoryPower.pairs(from:[left,other]),
            devices:[first,same],chosen:selection,fallback:fallback,previous:[:])
        precondition(ambiguous.connected == fallback && ambiguous.standby.isEmpty)
        left["Group Identifier"] = "11-22-33-44-55-66"
        other["Group Identifier"] = "FF:AA:BB:CC:DD:EE"
        let distinct = AccessoryPower.display(AccessoryPower.pairs(from:[other,left]),
            devices:[first,same],chosen:selection,fallback:fallback,previous:[:])
        precondition(distinct.connected[first.id]?.charging == [.left])
        precondition(distinct.connected[second.id]?.charging == [])
        let collision = AccessoryPower.pairs(from:[part(1,false,42),part(1,true,42),part(2,true,19)])
        precondition(collision[0].charge == Charge(left:nil,right:nil,chargingCase:19,charging:[.chargingCase]))

        var caseOnly = part(2,true,33)
        caseOnly["Group Identifier"] = "58888888-0000-AAAA-8B00-112233445566"
        let fromCase = AccessoryPower.pairs(from:[caseOnly])
        precondition(fromCase[0].address == nil && fromCase[0].name == first.name)
        precondition(fromCase[0].charge.charging == [.chargingCase])
        print("All 64 paired charging patterns, case-only, combined, reordered, stale & ambiguous records OK")
    }
}

extension Tests {
    static func eventually(_ condition: () -> Bool) {
        let until = Date().addingTimeInterval(3)
        while !condition() && Date() < until {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(condition())
    }

    static func standbyTest() -> Mixer {
        let first = AccessoryPower.Pair(id:"demo-a", name:"AirPods Pro von Alex",
            charge:Charge(left:100,right:nil,chargingCase:62,charging:[.left]),address:nil)
        let second = AccessoryPower.Pair(id:"demo-b", name:"AirPods Pro von Lea",
            charge:Charge(left:nil,right:nil,chargingCase:17,charging:[.chargingCase]),address:nil)
        let mixer = Mixer(readPower: { [first,second] })
        mixer.visible = true
        mixer.updateBatteries()
        eventually { mixer.standby.count == 2 }
        precondition(mixer.selectedCount == 0 && mixer.batteries.isEmpty)
        return mixer
    }

    static func checkRefresh() {
        let start = AccessoryPower.Pair(id:"one",name:"AirPods Pro",
            charge:Charge(left:29,right:nil,chargingCase:51,charging:[.left,.chargingCase]),address:nil)
        let finish = AccessoryPower.Pair(id:"one",name:start.name,
            charge:Charge(left:30,right:31,chargingCase:52),address:nil)
        var reports = [[start],[finish],[],[start]]
        let m = Mixer(readPower: { reports.removeFirst() })
        m.visible = true
        m.updateBatteries()
        eventually { m.standby[0]?.charge == start.charge }
        m.updateBatteries(force:true)
        eventually { m.standby[0]?.charge == finish.charge }
        m.updateBatteries(force:true)
        eventually { m.standby.isEmpty }
        m.updateBatteries(force:true)
        m.visible = false
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        precondition(m.standby.isEmpty && m.batteries.isEmpty)
        let standby = standbyTest()
        standby.visible = false
        precondition(standby.standby.isEmpty && standby.selectedCount == 0)
        print("Power-only rows, unplug, missing signal, close & stale background callbacks OK")
    }
}
