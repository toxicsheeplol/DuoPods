import AppKit
import SwiftUI

// Exercise only our own in-process UI. No system-wide accessibility permission
// or changes to VoiceOver settings are needed.
@main struct AccessibilityTest {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let model = Mixer()
        model.devices = [Output(id:"a",device:10,name:"AirPods Pro von Alex",bluetooth:true),
                         Output(id:"b",device:11,name:"AirPods von Lea",bluetooth:true)]
        model.chosen = ["a","b"]
        model.batteries = ["a":Charge(left:94,right:88,chargingCase:73,charging:[.left,.chargingCase]),
                           "b":Charge(left:67,right:61,chargingCase:nil,charging:[.right])]
        let content = NSHostingView(rootView:Panel(mixer:model).environment(\.accessibilityEnabled,true))
        let window = NSWindow(contentRect:NSRect(origin:.zero,size:Panel.size),styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView = content
        content.setFrameSize(Panel.size)
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        content.layoutSubtreeIfNeeded()

        var values: [String] = []
        var cardLabels = Set<String>()
        @MainActor func inspect(_ any:Any,depth:Int) {
            guard depth<10, let x=any as? NSObject else {return}
            // SwiftUI nodes respond to the AppKit accessors without necessarily
            // adopting NSAccessibilityProtocol on all supported macOS versions.
            func value(_ name:String) -> Any? {
                let selector = NSSelectorFromString(name)
                return x.responds(to:selector) ? x.perform(selector)?.takeUnretainedValue() : nil
            }
            for key in ["accessibilityLabel","accessibilityValue"] {
                if let s = value(key) as? String {
                    if s.hasPrefix("Akku ") { values.append(s) }
                    cardLabels.insert(s)
                }
            }
            for child in value("accessibilityChildren") as? [Any] ?? [] { inspect(child,depth:depth+1) }
        }
        let limit = Date().addingTimeInterval(3)
        repeat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            values = []
            inspect(window,depth:0)
        } while values.count < 6 && Date() < limit
        precondition(values.count == 6)
        for expected in ["Links, 94 Prozent · Wird geladen", "Rechts, 88 Prozent",
                         "Ladecase, 73 Prozent · Wird geladen", "Links, 67 Prozent",
                         "Rechts, 61 Prozent · Wird geladen", "Ladecase, Nicht verfügbar"] {
            precondition(values.contains { $0.hasSuffix(expected) })
        }
        print("Six separate accessibility values and three correct charging announcements OK")
        let item = CaseContent(name:"AirPods Pro von Lea",charge:model.batteries["b"]!,approximate:[.left])
        let card = NSHostingView(rootView:CaseCard(content:item,close:{}).environment(\.accessibilityEnabled,true))
        window.setContentSize(CaseCard.size)
        window.contentView = card
        card.setFrameSize(CaseCard.size)
        card.layoutSubtreeIfNeeded()
        let expected = Set(["AirPods Pro von Lea", "Links, Etwa 67 Prozent",
                            "Rechts, 61 Prozent, wird geladen", "Ladecase, Nicht verfügbar", "Pop-up schließen"])
        let deadline = Date().addingTimeInterval(2)
        repeat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            cardLabels = []
            inspect(window,depth:0)
        } while !expected.isSubset(of:cardLabels) && Date() < deadline
        precondition(expected.isSubset(of:cardLabels), "Card labels: \(cardLabels)")
        print("Case card name, approximate, charging and missing levels and close control OK")
    }
}
