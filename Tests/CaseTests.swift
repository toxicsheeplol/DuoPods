import AppKit
import SwiftUI

@main struct CaseTests {
    static func sample(_ status:UInt8=0x64, levels:UInt8=0x89, power:UInt8=0xb7, lid:UInt8=0x31) -> Data {
        Data([0x4c,0x00,0x07,0x19,0x01,0x14,0x20,status,levels,power,lid]+[UInt8](repeating:0,count:18))
    }
    static let a = AccessoryPower.Pair(id:"a",name:"AirPods Pro von Alex",charge:Charge(left:94,right:88,chargingCase:73,charging:[.left,.right]),address:nil,product:0x2014)
    static let b = AccessoryPower.Pair(id:"b",name:"AirPods Pro von Lea",charge:Charge(left:100,right:9,chargingCase:18,charging:[.right,.chargingCase]),address:nil,product:0x2014)

    static func signalTests() {
        let open = CaseSignal.decode(sample())!
        precondition(open.open && open.counter == 1 && open.product == 0x2014)
        precondition(open.charge == Charge(left:90,right:80,chargingCase:70,charging:[.left,.right]))
        let closed = CaseSignal.decode(sample(lid:0x39))!
        precondition(!closed.open && closed.counter == 1)
        let next = CaseSignal.decode(sample(0x44,levels:0x98,power:0xd7,lid:0x32))!
        precondition(next.charge == Charge(left:90,right:80,chargingCase:70,charging:[.right,.chargingCase]))
        precondition(CaseSignal.decode(sample(0x0b))?.hasLid == false)
        precondition(CaseSignal.decode(sample(lid:0xff))?.hasLid == false)
        precondition(CaseSignal.decode(sample(0xff)) == nil && CaseSignal.decode(sample(0)) == nil)
        precondition(CaseSignal.decode(sample(levels:0xff,power:0xff)) == nil)
        for size in 0..<29 {precondition(CaseSignal.decode(sample().prefix(size)) == nil)}
        for i in [0,1,2,3,4,5,6] {
            var broken = sample()
            broken[i] = 0xfe
            precondition(CaseSignal.decode(broken) == nil)
        }
        let device = UUID(), other = UUID()
        var logic = CaseDetection(now:0)
        let baseline = logic.system([a,b],now:0.1)
        precondition(!baseline.contains(.present(a.id,CaseContent(a))))
        func accept(_ s:CaseSignal, _ t:Double) -> CaseEvent? {
            logic.radio(s,token:device,name:a.name,strength:-43,pairedNames:[],now:t)
        }
        // Baseline suppression, first opening, unchanged low-level repeats, close and reopen.
        precondition(accept(closed,1) == .close("a"))
        precondition(accept(open,2) == .present("a",CaseContent(a)))
        for i in 1...60 {
            precondition(accept(open,2+Double(i)/5) != .present("a",CaseContent(a)))
        }
        precondition(accept(next,15) == nil)
        precondition(accept(closed,16) == .close("a") && accept(next,17) == .present("a",CaseContent(a)))
        precondition(logic.radio(open,token:other,name:b.name,strength:-44,pairedNames:[],now:17.2) == nil)
        precondition(logic.radio(closed,token:other,name:b.name,strength:-44,pairedNames:[],now:17.5) == .close("b"))
        precondition(logic.radio(open,token:other,name:b.name,strength:-44,pairedNames:[],now:18) == .present("b",CaseContent(b)))
        precondition(logic.radio(closed,token:other,name:nil,strength:-54,pairedNames:[],now:19) == .close("b"))
        precondition(accept(next,20) == .refresh("a",CaseContent(a)))
        var newBoot = CaseDetection(now:0)
        _ = newBoot.system([a],now:0)
        precondition(newBoot.radio(open,token:device,name:a.name,strength:-48,pairedNames:[],now:0.2) == nil)
        precondition(newBoot.radio(open,token:device,name:a.name,strength:-48,pairedNames:[],now:4) == nil)
        var fallback = CaseDetection(now:0)
        _ = fallback.system([],now:0)
        precondition(fallback.system([a],now:3) == [.refresh("a",CaseContent(a))])
        precondition(fallback.radio(open,token:device,name:a.name,strength:-40,pairedNames:[],now:3.2) == nil)
        let charging = AccessoryPower.Pair(id:a.id,name:a.name,charge:Charge(left:95,right:88,chargingCase:74,charging:[.chargingCase]),address:nil,product:0x2014)
        precondition(fallback.system([charging],now:4) == [.refresh("a",CaseContent(charging))])
        precondition(fallback.system([charging],now:20).isEmpty)
        let duplicate = AccessoryPower.Pair(id:"duplicate",name:a.name,charge:a.charge,address:nil,product:a.product)
        var ambiguous = CaseDetection(now:0)
        _ = ambiguous.system([a,duplicate],now:0)
        precondition(ambiguous.radio(open,token:device,name:a.name,strength:-35,pairedNames:[a.name,a.name],now:2) == nil)
        var noMatch = CaseDetection(now:0)
        precondition(noMatch.radio(open,token:device,name:"Unbekannt",strength:-30,pairedNames:[],now:4) == nil)
        precondition(noMatch.radio(open,token:device,name:a.name,strength:-83,pairedNames:[a.name],now:5) == nil)
        precondition(noMatch.radio(closed,token:device,name:a.name,strength:-50,pairedNames:[a.name],now:5.5) != nil)
        let manual = noMatch.radio(open,token:device,name:a.name,strength:-50,pairedNames:[a.name],now:6)
        guard case .present(_,let rough)? = manual else { fatalError("Missing paired-name fallback") }
        precondition(rough.approximate.count == 3 && rough.charge.left == 90)
        let id = "paired:" + BluetoothReport.nameKey(a.name)
        let radioPreview = noMatch.preview([],fallback:[CaseContent(b)],now:6.1)
        precondition(radioPreview.count == 2 && radioPreview[0].0 == id && radioPreview[0].1 == rough)
        precondition(radioPreview[1].1 == CaseContent(b))
        precondition(noMatch.system([a],now:6.25) == [.refresh(id,CaseContent(a))])
        let partial = AccessoryPower.Pair(id:a.id,name:a.name,charge:Charge(left:94),address:nil,product:a.product)
        let manualPair = noMatch.preview([partial],fallback:[CaseContent(a),CaseContent(b)],now:6.5)
        precondition(manualPair.count == 2 && manualPair[0].0 == id && manualPair[0].1.charge.right == 88)
        precondition(manualPair[0].1.approximate.isEmpty && manualPair[1].1 == CaseContent(b))
        let supplemented = noMatch.preview([partial],fallback:[],now:6.75)[0].1
        precondition(supplemented.approximate == [.right, .chargingCase])
        precondition(supplemented.charge.left == 94 && supplemented.charge.right == 80)
        precondition(supplemented.charge.charging == [.right])
        precondition(noMatch.radio(open,token:device,name:nil,strength:-50,pairedNames:[a.name],now:7) == .refresh(id,CaseContent(a)))
        precondition(noMatch.radio(closed,token:device,name:nil,strength:-60,pairedNames:[a.name],now:8) == .close(id))
        precondition(!noMatch.preview([],fallback:[],now:8.1)[0].1.charge.known)
        precondition(noMatch.radio(open,token:other,name:"AirPods Pro von Jules",strength:-36,pairedNames:[a.name],now:9) == nil)
        precondition(noMatch.preview([partial,duplicate],fallback:[CaseContent(a)],now:10)[0].1.charge.right == nil)
        precondition(noMatch.preview([],fallback:[CaseContent(a),CaseContent(duplicate)],now:11).count == 2)
        // A system power record can outlive a Bluetooth episode, including
        // the three-bit lid counter if the Mac missed eight openings.
        precondition(accept(next,111) == nil)
        precondition(accept(closed,111.1) == .close("a"))
        precondition(accept(next,111.2) == .present("a",CaseContent(a)))
        print("Case lid messages, wake baseline, repeated signals, two cases, level updates and ambiguity OK")
    }

    static func triggerTests() {
        let token = UUID(), other = UUID()
        let closed = CaseSignal.decode(sample(lid:0x39))!
        let open = CaseSignal.decode(sample())!
        let outside = CaseSignal.decode(sample(0x0b))!
        var logic = CaseDetection(now:0)
        _ = logic.system([a],now:0)
        func send(_ signal:CaseSignal,_ time:Double,_ id:UUID, strength:Int = -40) -> CaseEvent? {
            logic.radio(signal,token:id,name:a.name,strength:strength,pairedNames:[a.name],now:time)
        }
        // Recreate alternating incomplete three-second system polls, both
        // before any radio report and after a confirmed closure.
        for cycle in 0...1 {
            let start = Double(cycle)*150
            if cycle == 1 {precondition(send(closed,start,token) == .close("a"))}
            for step in 1...40 {
                var charge = a.charge
                switch step%8 {
                case 1: charge.chargingCase = nil
                case 3: charge.left = nil
                case 5: charge.right = nil
                default: break
                }
                let row = AccessoryPower.Pair(id:a.id,name:a.name,charge:charge,address:nil,product:a.product)
                let updates = logic.system(step%8 == 7 ? [] : [row],now:start+Double(step*3))
                for event in updates {
                    guard case .refresh = event else {fatalError("Power report triggered a card")}
                }
            }
        }
        _ = logic.system([],now:900)
        precondition(send(outside,901,token) == nil)
        guard case .present("a",_)? = send(open,902,token) else {fatalError("Lost closed case during idle")}
        _ = logic.system([a],now:903)
        precondition(send(closed,901,token) == nil) // delayed packet
        precondition(send(open,920,token) == nil)
        precondition(send(closed,921,token) == .close("a"))
        precondition(send(open,922,other) == nil) // same name, different transmitter
        precondition(send(open,923,token) == nil)
        precondition(send(closed,924,token) == .close("a"))
        precondition(send(open,925,token,strength:-80) == nil)
        precondition(send(open,926,token) == nil) // returning into range
        precondition(send(closed,927,token) == .close("a"))
        precondition(send(open,928,token) == .present("a",CaseContent(a)))
        var unknown = CaseDetection(now:0)
        _ = unknown.system([a],now:0)
        for (index,signal) in [closed,open].enumerated() {
            precondition(unknown.radio(signal,token:other,name:nil,strength:-45,pairedNames:[],now:Double(index+2)) == nil)
        }
        print("No pop-ups from intermittent power rows, stale events, similar levels or transmitter changes")
    }

    static func positionTests() {
        let cases:[(BudsOut,[UInt8])]=[
            ([],[0x55,0x75,0x44,0x64]),(.left,[0x31,0x33,0x51,0x53,0x22]),
            (.right,[0x11,0x13,0x71,0x73,0x02]),(.both,[0x01,0x03,0x0b,0x21,0x23,0x2b])]
        for (expected,values) in cases {
            for value in values {
                for power:UInt8 in [0x07,0x17,0x27,0x37,0x77,0xff] {
                    let msg=CaseSignal.decode(sample(value,power:power,lid:0x39))!
                    precondition(msg.outside==expected)
                    if expected == .both {precondition(!msg.open && !msg.hasLid)}
                }
            }
        }
        var detector=CaseDetection(now:0)
        let token=UUID()
        _=detector.system([a,b],now:0.1)
        func send(_ status:UInt8,_ time:Double,_ lid:UInt8=0x31)->CaseEvent? {
            detector.radio(CaseSignal.decode(sample(status,lid:lid))!,token:token,name:a.name,
                           strength:-42,pairedNames:[],now:time)
        }
        func card(_ outside:BudsOut)->CaseContent {CaseContent(a,outside:outside)}
        precondition(send(0x75,1,0x39) == .close("a"))
        precondition(send(0x75,2) == .present("a",card([])))
        precondition(send(0x51,2.1) == .moved("a",[],card(.left)))
        precondition(send(0x31,2.2) == .refresh("a",card(.left)))
        precondition(send(0x0b,2.3,0x39) == .moved("a",.left,card(.both)))
        precondition(send(0x21,2.4,0xff) == .refresh("a",card(.both)))
        precondition(detector.preview([a],fallback:[],now:2.5).first?.1.outside == .both)
        precondition(send(0x71,2.6) == .moved("a",.both,card(.right)))
        precondition(send(0x75,2.7) == .moved("a",.right,card([])))
        precondition(send(0x55,12)==nil)
        precondition(send(0x11,13) == nil)
        precondition(send(0x71,13.1,0x39) == .close("a"))
        precondition(send(0x0b,13.2,0x39)==nil)
        precondition(send(0x71,13.3,0x32) == .present("a",card(.right)))
        precondition(send(0x55,13.4,0x3a) == .close("a",outside:[]))
        var baseline=CaseDetection(now:0)
        _=baseline.system([a],now:0.1)
        let outside=CaseSignal.decode(sample(0x23,lid:0x39))!
        for t in [1.5,2,3] {
            precondition(baseline.radio(outside,token:token,name:a.name,strength:-40,pairedNames:[],now:t)==nil)
        }
        let update = AccessoryPower.Pair(id:a.id,name:a.name,charge:Charge(left:93,right:88,chargingCase:73),
                                         address:nil,product:a.product)
        let expected = CaseContent(update,outside:.both)
        precondition(baseline.system([update],now:12) == [.refresh("a",expected)])
        precondition(baseline.preview([update],fallback:[],now:13).first?.1 == expected)
        precondition(baseline.preview([update],fallback:[],now:94).first?.1.outside == [])
        print("Independent placement, transmitter changes, stale lid bytes, reinsertion and duplicate handling OK")
    }

    static func liftTests() {
        for l in 0...CasePose.out {
            for r in 0...CasePose.out {
                let pose=CasePose(left:l,right:r)
                for outside:BudsOut in [[],.left,.right,.both] {
                    let path=CasePose.route(to:.lift,from:pose,outside:outside)
                    precondition(path.first==pose && path.last==CasePose.rest(outside) && path.count<=CaseClip.lift.count+3)
                    for (a,b) in zip(path,path.dropFirst()) {
                        precondition(abs(a.left-b.left)<=1 && abs(a.right-b.right)<=1)
                    }
                    let fold=CasePose.route(to:.closing,from:pose,outside:outside)
                    precondition(fold.count<=CaseClip.lift.count+3+CaseClip.closing.count-1)
                    for (a,b) in zip(fold,fold.dropFirst()) {
                        precondition(abs(a.left-b.left)<=1 && abs(a.right-b.right)<=1)
                    }
                    precondition(fold.last==CasePose(.closing,35,outside:outside))
                    precondition(fold.filter{$0.clip == .closing}.allSatisfy{$0.held==outside})
                }
            }
        }
        let shared=CaseSheet.shared(.lift)!
        let other=CaseSheet.shared(.apart)!
        let both=CaseMotion(reduce:false,target:.lift,from:.rest(.both))!
        precondition(both.contacts == [both.dates[53],both.dates[56]])
        precondition(both.contacts.map {both.pose(at:$0).unseated} == [.left,[]])
        let interrupted=CaseMotion(reduce:false,target:.closing,from:CasePose(left:10,right:32))!
        precondition(interrupted.contacts.map {interrupted.pose(at:$0).unseated} == [.right,[]])
        for outside:BudsOut in [[],.left,.right,.both] {
            let lift=CaseMotion(reduce:false,target:.lift,from:.rest([]),outside:outside)!
            precondition(lift.contacts.isEmpty)
            precondition(lift.sheet === shared)
            let close=CaseMotion(reduce:false,target:.closing,from:.rest(outside),outside:outside)!
            precondition(close.duration==0.6)
            if outside.contains(.left) {precondition(close.sheet===other)}
            if !outside.isEmpty {precondition(CaseSheet.rest(outside)?.width==600)}
            for date in close.dates {
                let image=close.image(at:date)
                precondition(image.width==(outside.isEmpty ? 300 : 600) && image.height==300)
                let pose=close.pose(at:date)
                let opened=CasePose.route(to:.opening,from:pose,outside:outside)
                precondition(opened.allSatisfy{$0.held==outside})
            }
        }
        precondition(CaseMotion(reduce:true,target:.lift,outside:.left)==nil)
        print("Every pair of lift frames, all four destinations, interrupted gestures and wide frame crops OK")
    }

    static func motionTests() {
        precondition(CaseMotion.rate == 60)
        func verifyCadence(_ motion:CaseMotion,frames:Int) {
            let dates=motion.playbackDates
            precondition(dates.count==frames+1 && dates.first==motion.start)
            precondition(abs(dates.last!.timeIntervalSince(motion.start)-Double(frames)/60)<0.000001)
            for i in 0..<frames {
                precondition(abs(dates[i+1].timeIntervalSince(dates[i])-1.0/60)<0.000001)
                precondition(motion.index(at:dates[i])==i)
                precondition(motion.index(at:dates[i].addingTimeInterval(1.0/120))==i)
            }
            precondition(motion.index(at:dates.last!)==frames-1)
        }
        precondition(CaseMotion(reduce:true) == nil)
        guard let clip=CaseMotion(reduce:false) else {fatalError("Missing CaseMotion.png beside test executable")}
        verifyCadence(clip,frames:90)
        verifyCadence(CaseMotion(reduce:false,target:.lift,from:.rest([]),outside:.left)!,frames:54)
        verifyCadence(CaseMotion(reduce:false,target:.lift,from:.rest(.both))!,frames:57)
        verifyCadence(CaseMotion(reduce:false,target:.closing,from:.rest(.right),outside:.right)!,frames:36)
        print("60 fps timing, first and last poses and 120 Hz sampling OK")
        precondition(CaseMotion(reduce:false)?.sheet === clip.sheet)
        precondition(clip.dates.count == 90 && clip.duration == 1.5)
        precondition(clip.index(at:clip.start.addingTimeInterval(-1)) == 0)
        precondition(clip.index(at:clip.start.addingTimeInterval(0.75)) == 45)
        precondition(clip.index(at:clip.start.addingTimeInterval(8)) == 89)
        for (i,date) in clip.dates.enumerated() {
            precondition(clip.index(at:date) == i)
            let frame=clip.sheet.frame(i)
            precondition(frame.width == 300 && frame.height == 300)
        }
        func rgba(_ image:CGImage) -> [UInt8] {
            let ctx=CGContext(data:nil,width:300,height:300,bitsPerComponent:8,bytesPerRow:1200,
                              space:CGColorSpace(name:CGColorSpace.sRGB)!,
                              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image,in:CGRect(x:0,y:0,width:300,height:300))
            return Array(UnsafeBufferPointer(start:ctx.data!.assumingMemoryBound(to:UInt8.self),count:360000))
        }
        let art=Bundle.main.url(forResource:"OpenCase",withExtension:"png")!
        let still=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(art as CFURL,nil)!,0,nil)!
        let poster=rgba(still)
        precondition(poster == rgba(clip.sheet.frame(89)))
        precondition(poster != rgba(clip.sheet.frame(0)))
        precondition(poster != rgba(clip.sheet.frame(49)))
        precondition(CaseMotion(reduce:true,target:.closing) == nil)
        let close=CaseMotion(reduce:false,target:.closing)!
        precondition(close.dates.count == 36 && close.duration == 0.6)
        precondition(CaseMotion(reduce:false,target:.closing)?.sheet === close.sheet)
        precondition(rgba(close.sheet.frame(0)) == poster)
        precondition(rgba(close.sheet.frame(35)) == rgba(clip.sheet.frame(0)))
        for (i,date) in close.dates.enumerated() {
            precondition(close.pose(at:date) == CasePose(.closing,i))
            let frame=close.image(at:date)
            precondition(frame.width == 300 && frame.height == 300)
        }
        for source in [CaseClip.opening,.closing] {
            for n in 0..<source.count {
                let pose=CasePose(source,n)
                for target in [CaseClip.opening,.closing] {
                    let route=CasePose.route(to:target,from:pose)
                    let begin=route.first!, end=route.last!
                    precondition(begin == pose ||
                        (pose == CasePose(.opening,89) && begin == CasePose(.closing,0)) ||
                        (pose == CasePose(.closing,35) && begin == CasePose(.opening,0)))
                    let open=(end == CasePose(.opening,89) || end == CasePose(.closing,0))
                    let shut=(end == CasePose(.opening,0) || end == CasePose(.closing,35))
                    precondition(target == .opening ? open : shut)
                    precondition(route.count <= (target == .opening ? 90 : 75))
                    for (a,b) in zip(route,route.dropFirst()) where a.clip == b.clip {
                        precondition(abs(a.index-b.index)==1)
                    }
                }
            }
        }
        print("Mac shared sheets, 126 frames, matching endpoints and all gesture reversals OK")
    }
    @MainActor static func runUI() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let previous = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let route = HAL.current
        let windows = CaseWindows()
        let one = CaseContent(a), two = CaseContent(b)
        var detector = CaseDetection(now:0)
        for event in detector.system([a,b],now:0.1) {windows.handle(event)}
        precondition(windows.count == 0)
        let signal = CaseSignal.decode(sample())!
        let tokenA = UUID(), tokenB = UUID()
        for (pair,token) in [(a,tokenA),(b,tokenB)] {
            let shut = CaseSignal.decode(sample(lid:0x39))!
            windows.handle(detector.radio(shut,token:token,name:pair.name,strength:-40,pairedNames:[],now:2)!)
            let event = detector.radio(signal,token:token,name:pair.name,strength:-40,pairedNames:[],now:3)!
            windows.handle(event)
        }
        RunLoop.main.run(until:Date().addingTimeInterval(0.5))
        let frames = windows.visibleFrames
        precondition(windows.count == 2 && !frames[0].intersects(frames[1]))
        let motion=windows.activeMotions[0]
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            precondition(motion != nil && motion !== windows.activeMotions[1])
            precondition(motion?.sheet === windows.activeMotions[1]?.sheet)
        } else {precondition(windows.activeMotions.allSatisfy{$0 == nil})}
        precondition(NSApp.keyWindow == nil && NSWorkspace.shared.frontmostApplication?.processIdentifier == previous)
        windows.handle(.refresh("a",two))
        precondition(motion === windows.activeMotions[0])
        precondition(windows.activeCards[0] == two)
        windows.showOnly([("a",one)])
        if let motion {precondition(motion !== windows.activeMotions[0])}
        precondition(windows.activeCards == [one])
        windows.handle(.present("b",two))
        windows.handle(detector.radio(CaseSignal.decode(sample(lid:0x39))!,token:tokenB,name:nil,
                                      strength:-45,pairedNames:[],now:4)!)
        windows.handle(.moved("b",[],CaseContent(b,outside:.left)))
        if motion != nil {precondition(windows.phases == [.visible,.closing])}
        RunLoop.main.run(until:Date().addingTimeInterval(1.9))
        precondition(windows.count == 1 && windows.activeMotions[0]==nil)
        let card = app.windows.first { $0.isVisible && $0.frame.size == CaseCard.size }!
        let point = NSPoint(x:CaseCard.size.width-28,y:CaseCard.size.height-28)
        for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            let click = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                          windowNumber:card.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            card.sendEvent(click)
        }
        RunLoop.main.run(until:Date().addingTimeInterval(0.1))
        if motion != nil {
            precondition(windows.phases == [.closing] && windows.activeMotions[0]?.target == .closing)
        }
        RunLoop.main.run(until:Date().addingTimeInterval(0.95))
        precondition(windows.count == 0, "Close button did not dismiss the non-activating panel")
        windows.handle(detector.radio(signal,token:tokenA,name:nil,strength:-41,pairedNames:[],now:5)!)
        precondition(windows.count == 0)
        windows.present("a",one,duration:0.4)
        RunLoop.main.run(until:Date().addingTimeInterval(0.51))
        windows.handle(.moved("a",[],CaseContent(a,outside:.right)))
        if motion != nil {precondition(windows.phases == [.fading] && windows.activeMotions[0]?.target != .closing)}
        RunLoop.main.run(until:Date().addingTimeInterval(0.4))
        precondition(windows.count == 0 && HAL.current == route)
        let quiet=CaseWindows(reduceMotion:{true})
        quiet.present("a",one)
        precondition(quiet.activeMotions[0]==nil)
        let left=CaseContent(a,outside:.left)
        quiet.handle(.moved("a",[],left))
        precondition(quiet.activeMotions[0]==nil && quiet.activeCards==[left])
        quiet.handle(.close("a"))
        quiet.handle(.moved("a",.left,one))
        precondition(quiet.count==0)
        if motion != nil {
            windows.present("a",one)
            windows.present("b",two)
            RunLoop.main.run(until:Date().addingTimeInterval(1.7))
            windows.handle(.close("a"))
            let first=windows.activeMotions[0]!
            windows.handle(.close("a"))
            windows.handle(.refresh("a",two))
            precondition(first === windows.activeMotions[0] && windows.activeCards == [one,two])
            windows.handle(.close("b"))
            precondition(windows.phases == [.closing,.closing] && first.sheet === windows.activeMotions[1]?.sheet)
            RunLoop.main.run(until:Date().addingTimeInterval(0.24))
            windows.present("a",one)
            precondition(windows.phases == [.visible,.closing])
            precondition(windows.activeMotions[0]?.frames.last == CasePose(.closing,0))
            RunLoop.main.run(until:Date().addingTimeInterval(0.48))
            precondition(windows.phases == [.visible,.fading])
            windows.present("b",two)
            RunLoop.main.run(until:Date().addingTimeInterval(0.36))
            precondition(windows.phases == [.visible,.visible])
            let visible = app.windows.filter { $0.isVisible && $0.frame.size == CaseCard.size }
            precondition(visible.count == 2 && visible.allSatisfy{$0.alphaValue > 0.99 && !$0.ignoresMouseEvents})
            windows.handle(.close("b"))
            precondition(windows.activeMotions[1]?.frames.last == CasePose(.opening,0))
            windows.hideAll()
            windows.present("b",two)
            RunLoop.main.run(until:Date().addingTimeInterval(1.05))
            precondition(windows.activeCards == [two] && HAL.current == route)
            RunLoop.main.run(until:Date().addingTimeInterval(0.65))
            windows.handle(.close("b"))
            windows.present("a",one)
            RunLoop.main.run(until:Date().addingTimeInterval(0.35))
            let duringClose=windows.visibleFrames
            precondition(windows.phases == [.closing,.visible])
            precondition(!duringClose[0].intersects(duringClose[1]))
            RunLoop.main.run(until:Date().addingTimeInterval(0.9))
            precondition(windows.activeCards == [one] && HAL.current == route)
            windows.hideAll()
            windows.handle(.moved("a",[],left))
            precondition(windows.count == 0)
            windows.present("a",one)
            windows.present("b",two)
            RunLoop.main.run(until:Date().addingTimeInterval(1.7))
            windows.handle(.moved("a",[],left))
            windows.handle(.moved("b",[],CaseContent(b,outside:.right)))
            let firstLift=windows.activeMotions[0]!
            precondition(firstLift.target == .lift && firstLift.sheet === windows.activeMotions[1]?.sheet)
            RunLoop.main.run(until:Date().addingTimeInterval(0.35))
            let pos=firstLift.pose(at:Date())
            windows.handle(.moved("a",.left,one))
            let resume=windows.activeMotions[0]!.frames[0]
            precondition(abs(pos.left-resume.left)<=2 && resume.left>0 && resume.right==0)
            let back=windows.activeMotions[0]!
            windows.handle(.refresh("a",one))
            precondition(windows.activeMotions[0] === back)
            RunLoop.main.run(until:Date().addingTimeInterval(0.97))
            precondition(windows.activeMotions.allSatisfy{$0==nil})
            windows.handle(.close("b"))
            precondition(windows.activeMotions[1]?.frames.last?.held == .right)
            windows.handle(.moved("a",[],CaseContent(a,outside:.both)))
            RunLoop.main.run(until:Date().addingTimeInterval(0.18))
            windows.handle(.close("a",outside:.left))
            precondition(windows.activeMotions[0]?.frames.last?.held == .left)
            RunLoop.main.run(until:Date().addingTimeInterval(1.82))
            precondition(windows.count == 0 && HAL.current == route)
        }
        windows.demonstrate()
        RunLoop.main.run(until:Date().addingTimeInterval(2.23))
        precondition(windows.activeCards.first?.outside == .left)
        windows.hideAll()
        RunLoop.main.run(until:Date().addingTimeInterval(1.05))
        precondition(windows.count == 0 && HAL.current == route)
        print("Two independent cards, focus, manual dismissal, timeout and unchanged audio OK")
    }
    // Exercise the same entry point as the manual menu item. No BLE scan or
    // device connection is requested. Keep device names and IDs out of logs.
    @MainActor static func livePreview() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let route = HAL.current
        let monitor = CaseMonitor()
        let baseline = AccessoryPower.snapshot()
        let start = Date()
        monitor.showNow(fallback:[])
        func visible() -> [NSWindow] {
            app.windows.filter { $0.isVisible && $0.frame.size == CaseCard.size }
        }
        RunLoop.main.run(until:start.addingTimeInterval(0.8))
        precondition(visible().count == min(2,max(1,baseline.count)))
        precondition(app.keyWindow == nil)
        RunLoop.main.run(until:start.addingTimeInterval(7.5))
        precondition(!visible().isEmpty)
        RunLoop.main.run(until:start.addingTimeInterval(8.9))
        precondition(visible().isEmpty && route == HAL.current)
        monitor.shutdown()
        print("Manual preview, system reports:",baseline.count,"8 second timer and unchanged audio OK")
    }

    @MainActor static func main() {
        signalTests()
        triggerTests()
        positionTests()
        motionTests()
        liftTests()
        if CommandLine.arguments.contains("--ui") { runUI() }
        if CommandLine.arguments.contains("--live") { livePreview() }
    }
}
