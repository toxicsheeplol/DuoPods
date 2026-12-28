import SwiftUI
import AppKit

// A borderless panel never becomes key, changes Spaces or activates DuoPods.
private final class BatteryPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override var acceptsFirstResponder: Bool { false }
    override func accessibilityLabel() -> String? { "DuoPods · Akkustände" }
}

private final class CardHost: NSHostingView<CaseCard> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class CaseWindows {
    enum Phase { case visible, closing, fading }
    private final class Entry {
        let key: String
        let panel: BatteryPanel
        let host: NSHostingView<CaseCard>
        var content: CaseContent
        var motion: CaseMotion?
        var phase = Phase.visible
        var revision = 0
        var timeout: DispatchWorkItem?
        init(key:String,content:CaseContent,motion:CaseMotion?,close:@escaping ()->Void) {
            self.key = key
            self.content = content
            self.motion = motion
            let rect = NSRect(origin:.zero,size:CaseCard.size)
            panel = BatteryPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],
                                 backing:.buffered,defer:false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isReleasedWhenClosed = false
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.isFloatingPanel = true
            panel.animationBehavior = .none
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
            host = CardHost(rootView:CaseCard(content:content,motion:motion,close:close))
            host.frame = rect
            panel.contentView = host
        }
        deinit { timeout?.cancel() }
    }
    private var entries: [Entry] = []
    private let demoKey = "DuoPods.Preview"
    private var demoID = UUID()
    private var screen: NSScreen?
    private let reduceMotion: () -> Bool
    init(reduceMotion:@escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        self.reduceMotion=reduceMotion
    }
    private var reduce: Bool { reduceMotion() }
    var count: Int {entries.count}
    var visibleFrames: [NSRect] { entries.map { $0.panel.frame } }
    var activeMotions: [CaseMotion?] {entries.map { $0.motion }}
    var activeCards: [CaseContent] {entries.map { $0.content }}
    var phases: [Phase] {entries.map { $0.phase }}

    func handle(_ action:CaseEvent) {
        switch action {
        case .present(let key,let content): present(key,content)
        case .refresh(let key,let content):
            if let entry = entries.first(where: { $0.key == key }) { update(entry,content) }
        case .moved(let key,let previous,let content):
            // A placement update may arrive after dismissal or during a fade.
            guard entries.contains(where: { $0.key == key && $0.phase == .visible }) else {return}
            present(key,content,movingFrom:previous)
        case .close(let key,let outside): dismiss(key,outside:outside)
        }
    }

    private func update(_ entry:Entry,_ content:CaseContent) {
        guard entry.phase == .visible, entry.content != content else {return}
        if entry.content.outside != content.outside {
            present(entry.key,content,movingFrom:entry.content.outside)
            return
        }
        entry.content = content
        redraw(entry)
    }
    private func redraw(_ entry:Entry) {
        let key = entry.key
        entry.host.rootView = CaseCard(content:entry.content,motion:entry.motion) { [weak self] in self?.dismiss(key) }
    }

    static func positions(count:Int,in area:NSRect) -> [NSRect] {
        let size = CaseCard.size, gap:CGFloat = 14
        let horizontal = area.width >= (size.width*CGFloat(count)+gap+24)
        let margin = min(26,max(6,(area.height-size.height)/2))
        return (0..<count).map { index in
            let delta = CGFloat(index) - CGFloat(count-1)/2
            let x = area.midX - size.width/2 + (horizontal ? delta*(size.width+gap) : 0)
            let y = area.minY + margin + (horizontal ? 0 : CGFloat(index)*(size.height+gap))
            return NSRect(x:x.rounded(),y:min(area.maxY-size.height-4,y).rounded(),width:size.width,height:size.height)
        }
    }
    private func layout(adding:Entry? = nil) {
        guard let visible = screen?.visibleFrame ?? NSScreen.main?.visibleFrame else {return}
        let destinations = Self.positions(count:entries.count,in:visible)
        let instant = reduce
        for (i,entry) in entries.enumerated() {
            // A second pair can arrive while the first lid is still moving.
            // Reflow both cards until the outgoing panel owns its fade.
            guard entry.phase != .fading else {continue}
            let frame = destinations[i], window = entry.panel
            if entry === adding {
                window.setFrame(instant ? frame : frame.offsetBy(dx:0,dy:-14),display:false)
                window.alphaValue = instant ? 1 : 0
                window.orderFrontRegardless()
            }
            if instant {
                window.setFrame(frame,display:true)
                window.alphaValue = 1
            } else {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.32
                    context.timingFunction = CAMediaTimingFunction(controlPoints:0.22,0.12,0.24,1)
                    window.animator().setFrame(frame, display:true)
                    window.animator().alphaValue = 1
                }
            }
        }
    }
    func present(_ key:String,_ content:CaseContent, duration:TimeInterval = CaseDetection.duration,
                 movingFrom:BudsOut? = nil) {
        let entry: Entry
        let old=entries.first(where: { $0.key == key })
        let continuing=movingFrom != nil || old?.motion?.target == .closing
        let interrupted=continuing ? old?.motion?.pose(at:Date()) : nil
        let previous=interrupted ?? movingFrom.map(CasePose.rest)
        let motion=CaseMotion(reduce:reduce,target:movingFrom == nil ? .opening : .lift,
                              from:previous,outside:content.outside)
        if let old {
            entry = old
            let resuming=entry.phase != .visible
            entry.revision += 1
            entry.phase = .visible
            entry.panel.ignoresMouseEvents=false
            entry.content = content
            entry.motion = motion
            redraw(entry)
            if resuming {layout()}
        } else {
            if entries.count >= 2 {
                dismiss(entries.first(where:{$0.key == demoKey})?.key ?? entries[0].key,animated:false)
            }
            if entries.isEmpty {
                screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            }
            guard let area = screen?.visibleFrame else {return}
            if !entries.isEmpty && area.width < 2*CaseCard.size.width+38 && area.height < 2*CaseCard.size.height+48 {
                dismiss(entries[0].key,animated:false)
            }
            entry = Entry(key:key,content:content,motion:motion) { [weak self] in self?.dismiss(key) }
            entries.append(entry)
            layout(adding:entry)
        }
        if let motion {
            DispatchQueue.main.asyncAfter(deadline:.now()+motion.duration) { [weak self,weak entry,weak motion] in
                guard let self,let entry,let motion,entry.phase == .visible,entry.motion === motion else {return}
                entry.motion=nil
                self.redraw(entry)
            }
        }
        entry.timeout?.cancel()
        let revision=entry.revision
        let timeout = DispatchWorkItem { [weak self,weak entry] in
            guard let self,let entry,entry.revision == revision,entry.phase == .visible else {return}
            // A timer says nothing about the lid. Just fade the card.
            self.fade(entry)
        }
        entry.timeout = timeout
        DispatchQueue.main.asyncAfter(deadline:.now()+duration,execute:timeout)
    }

    func dismiss(_ key:String, animated:Bool = true,outside:BudsOut? = nil) {
        guard let entry=entries.first(where:{ $0.key == key }) else {return}
        if !animated || reduce {remove(entry);return}
        guard entry.phase == .visible else {return}
        entry.revision += 1
        entry.timeout?.cancel()
        entry.panel.ignoresMouseEvents=true
        let previous=entry.motion?.pose(at:Date()) ?? CasePose.rest(entry.content.outside)
        if let outside {entry.content.outside=outside}
        guard let motion=CaseMotion(reduce:reduce,target:.closing,from:previous,
                                    outside:entry.content.outside) else {
            fade(entry)
            return
        }
        entry.phase = .closing
        entry.motion=motion
        redraw(entry)
        DispatchQueue.main.asyncAfter(deadline:.now()+motion.duration) { [weak self,weak entry,weak motion] in
            guard let self,let entry,let motion,entry.phase == .closing,entry.motion === motion else {return}
            self.fade(entry)
        }
    }
    private func fade(_ entry:Entry) {
        if reduce {remove(entry);return}
        entry.phase = .fading
        let revision=entry.revision
        let panel = entry.panel
        panel.ignoresMouseEvents=true
        NSAnimationContext.runAnimationGroup { context in
            context.duration=CaseMotion.fadeDuration
            context.timingFunction=CAMediaTimingFunction(controlPoints:0.45,0,0.55,1)
            panel.animator().alphaValue=0
            panel.animator().setFrame(panel.frame.offsetBy(dx:0,dy:-8),display:true)
        } completionHandler: { [weak self,weak entry] in
            guard let self,let entry,entry.revision == revision,entry.phase == .fading else {return}
            self.remove(entry)
        }
    }
    private func remove(_ entry:Entry) {
        guard let index=entries.firstIndex(where:{$0===entry}) else {return}
        entries.remove(at:index)
        entry.timeout?.cancel()
        entry.panel.orderOut(nil)
        if entries.isEmpty {screen = nil} else {layout()}
    }
    func showOnly(_ cards:[(String,CaseContent)]) {
        let ids = Set(cards.map { $0.0 })
        for entry in entries where !ids.contains(entry.key) { dismiss(entry.key,animated:false) }
        for (key,content) in cards {present(key,content)}
    }
    // Sample data stays in the explicitly labelled demo. It never reaches
    // the Bluetooth history, the mixer or the live battery preview.
    func demonstrate() {
        let run=UUID()
        demoID=run
        let key=demoKey
        dismiss(key,animated:false)
        func example(_ outside:BudsOut)->CaseContent {
            CaseContent(name:"AirPods Pro · Vorschau",
                        charge:Charge(left:94,right:88,chargingCase:73,charging:[.left,.right]),
                        outside:outside)
        }
        present(key,example([]))
        guard let entry=entries.first(where:{$0.key == key}) else {return}
        let changes:[(Double,BudsOut?)] = [(1.8,.left),(3.0,.both),(4.5,[]),(6.0,nil)]
        for (delay,outside) in changes {
            DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self,weak entry] in
                guard let self,let entry,self.demoID == run,entry.phase == .visible,
                      self.entries.contains(where:{$0===entry}) else {return}
                if let outside {self.update(entry,example(outside))}
                else {self.dismiss(key)}
            }
        }
    }
    func hideAll() {
        for entry in entries {
            entry.timeout?.cancel()
            entry.panel.orderOut(nil)
        }
        entries.removeAll()
        screen = nil
    }
}
