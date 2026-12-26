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
    private final class Entry {
        let key: String
        let panel: BatteryPanel
        let host: NSHostingView<CaseCard>
        var content: CaseContent
        var motion: CaseMotion?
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
    private var screen: NSScreen?
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var count: Int {entries.count}
    var visibleFrames: [NSRect] { entries.map { $0.panel.frame } }
    var activeMotions: [CaseMotion?] {entries.map { $0.motion }}
    var activeCards: [CaseContent] {entries.map { $0.content }}

    func handle(_ action:CaseEvent) {
        switch action {
        case .present(let key,let content): present(key,content)
        case .refresh(let key,let content):
            if let entry = entries.first(where: { $0.key == key }) { update(entry,content) }
        case .close(let key): dismiss(key)
        }
    }

    private func update(_ entry:Entry,_ content:CaseContent) {
        guard entry.content != content else {return}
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
                    context.duration = 0.24
                    context.timingFunction = CAMediaTimingFunction(name:.easeOut)
                    window.animator().setFrame(frame, display:true)
                    window.animator().alphaValue = 1
                }
            }
        }
    }
    func present(_ key:String,_ content:CaseContent, duration:TimeInterval = CaseDetection.duration) {
        let entry: Entry
        let motion=CaseMotion(reduce:reduce)
        if let old = entries.first(where:{ $0.key == key }) {
            entry = old
            entry.content = content
            entry.motion = motion
            redraw(entry)
        } else {
            if entries.count >= 2 {dismiss(entries[0].key,animated:false)}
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
            DispatchQueue.main.asyncAfter(deadline:.now()+CaseMotion.duration) { [weak self,weak entry,weak motion] in
                guard let self,let entry,let motion,entry.motion === motion else {return}
                entry.motion=nil
                self.redraw(entry)
            }
        }
        entry.timeout?.cancel()
        let timeout = DispatchWorkItem { [weak self,weak entry] in
            guard let self,let entry,self.entries.contains(where:{$0 === entry}) else {return}
            self.dismiss(key)
        }
        entry.timeout = timeout
        DispatchQueue.main.asyncAfter(deadline:.now()+duration,execute:timeout)
    }

    func dismiss(_ key:String, animated:Bool = true) {
        guard let i = entries.firstIndex(where:{ $0.key == key }) else {return}
        let entry = entries.remove(at:i)
        entry.timeout?.cancel()
        let panel = entry.panel
        if !animated || reduce {panel.orderOut(nil)}
        else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel.animator().alphaValue = 0
            } completionHandler: {panel.orderOut(nil)}
        }
        if entries.isEmpty {screen = nil} else {layout()}
    }
    func showOnly(_ cards:[(String,CaseContent)]) {
        let ids = Set(cards.map { $0.0 })
        for entry in entries where !ids.contains(entry.key) { dismiss(entry.key,animated:false) }
        for (key,content) in cards {present(key,content)}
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
