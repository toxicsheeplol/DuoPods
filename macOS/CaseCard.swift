import AppKit
import SwiftUI

struct CaseContent: Equatable {
    let name: String
    let charge: Charge
    var approximate: Set<Charge.Part> = []
    var outside:BudsOut

    init(name: String, charge: Charge, approximate: Set<Charge.Part> = [],outside:BudsOut = []) {
        self.name = name
        self.charge = charge
        self.approximate = approximate
        self.outside = outside
    }

    init(_ pair: AccessoryPower.Pair, supplement: Charge? = nil, menu: Charge? = nil,outside:BudsOut = []) {
        name = pair.name
        self.outside=outside
        var reading = pair.charge.fillingGaps(from:menu)
        for part in Charge.Part.allCases where reading[part] == nil && supplement?[part] != nil {
            reading[part] = supplement?[part]
            approximate.insert(part)
            if supplement?.charging.contains(part) == true { reading.charging.insert(part) }
        }
        charge = reading
    }
}

// The preview, live radio events and the native accessory notification path
// all use the same view. No device connection or playback controls live here.
struct CaseCard: View {
    static let size = CGSize(width:336,height:286)
    let content: CaseContent
    var motion: CaseMotion? = nil
    var stillFrame: CGImage? = nil
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceTransparency) var opaque
    @Environment(\.colorSchemeContrast) var contrast
    private var hovering = State<Bool>(initialValue:false)

    private var dark: Bool { scheme == .dark }
    private var secondary: Color { Color.primary.opacity(contrast == .increased ? 0.85 : (dark ? 0.72 : 0.63)) }
    private static let artwork: NSImage? = {
        guard let url = Bundle.main.url(forResource:"OpenCase",withExtension:"png") else { return nil }
        return NSImage(contentsOf:url)
    }()

    @ViewBuilder private var product: some View {
        if let stillFrame {
            Image(decorative:stillFrame,scale:2).resizable().interpolation(.high).scaledToFit()
        } else if let motion, !reduceMotion {
            MovingCase(motion:motion)
        } else if let still=CaseSheet.rest(content.outside) {
            Image(decorative:still,scale:2).resizable().interpolation(.high).scaledToFit()
        } else if let art = Self.artwork {
            Image(nsImage:art).resizable().interpolation(.high).scaledToFit()
        } else {
            Image(systemName:"airpodspro").resizable().scaledToFit().padding(23)
                .foregroundStyle(secondary)
        }
    }

    private func meter(_ part:Charge.Part, _ label:String, _ symbol:String, waiting:BudsOut=[]) -> some View {
        let n = content.charge[part]
        let out = (part == .left && content.outside.contains(.left)) ||
                  (part == .right && content.outside.contains(.right))
        // A charge report can arrive before the onscreen stem has landed.
        let returning = (part == .left && waiting.contains(.left)) ||
                        (part == .right && waiting.contains(.right))
        let charging = !out && !returning && n != nil && content.charge.charging.contains(part)
        let approx = n != nil && content.approximate.contains(part)
        let description = n.map { (approx ? "Etwa " : "") + "\($0) Prozent" + (charging ? ", wird geladen" : "") } ?? "Nicht verfügbar"
        let color:Color = (n ?? 0) <= 10 ? Color(nsColor:.systemRed) :
            (n ?? 0) <= 20 ? Color(nsColor:.systemOrange) : Color(nsColor:.systemGreen)
        return VStack(spacing:4) {
            ZStack {
                Circle().stroke(Color.primary.opacity(dark ? 0.17 : 0.10),lineWidth:3)
                if let n, n>0 {
                    Circle().trim(from:0,to:CGFloat(n)/100)
                        .stroke(color,style:StrokeStyle(lineWidth:3,lineCap:.round))
                        .rotationEffect(.degrees(-90))
                }
                Image(systemName:symbol).font(.system(size:part == .chargingCase ? 15 : 17,weight:.medium))
                    .foregroundStyle(n == nil ? secondary : Color.primary)
            }.frame(width:33,height:33).padding(.bottom,1)
            HStack(spacing:3) {
                Text(n.map { (approx ? "≈ " : "") + "\($0) %" } ?? "–")
                    .font(.system(size:14,weight:.semibold)).monospacedDigit()
                    .foregroundStyle(n == nil ? secondary : Color.primary)
                if charging {
                    Image(systemName:"bolt.fill").font(.system(size:11,weight:.semibold))
                        .foregroundStyle(dark ? Color(red:0.23,green:0.88,blue:0.4) : Color(red:0.05,green:0.54,blue:0.21))
                }
            }.frame(height:16)
            Text(label).font(.system(size:11,weight:.medium)).foregroundStyle(secondary)
        }.frame(maxWidth:.infinity)
         .accessibilityRepresentation { Text(verbatim:"\(label), \(description)" + (out ? ", außerhalb des Ladecases" : "")) }
    }

    private func meters(waiting:BudsOut = []) -> some View {
        HStack(spacing:0) {
            meter(.left,"Links","airpodpro.left",waiting:waiting)
            meter(.right,"Rechts","airpodpro.right",waiting:waiting)
            meter(.chargingCase,"Ladecase",
                  NSImage(systemSymbolName:"airpodspro.chargingcase.wireless.fill",accessibilityDescription:nil) != nil ?
                      "airpodspro.chargingcase.wireless.fill" : "airpods.chargingcase.fill")
        }.padding(.horizontal,21)
    }

    var body: some View {
        let shell = RoundedRectangle(cornerRadius:27,style:.continuous)
        let base = dark ? Color(red:0.124,green:0.131,blue:0.159) : Color(red:0.985,green:0.989,blue:1)
        let shapeColor = Color(red:0.45,green:0.69,blue:1)
        return VStack(spacing:0) {
            Text(content.name).font(.system(size:18,weight:.semibold)).tracking(-0.3)
                .lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.82)
                .frame(width:240,height:26).accessibilityAddTraits(.isHeader)
            product.frame(width:292,height:146)
                .shadow(color:.black.opacity(dark ? 0.32 : 0.14),radius:7,x:0,y:6)
                .accessibilityHidden(true)
            Spacer(minLength:0)
            if let motion, !reduceMotion, !motion.contacts.isEmpty {
                TimelineView(.explicit([motion.start]+motion.contacts)) { context in
                    meters(waiting:motion.pose(at:context.date).unseated)
                }.id(motion.start)
            } else {
                meters()
            }
        }
        .padding(.top,16).padding(.bottom,19)
        .frame(width:Self.size.width,height:Self.size.height)
        .background {
            ZStack {
                if !opaque { shell.fill(.regularMaterial) }
                shell.fill(base.opacity(opaque || contrast == .increased ? 1 : 0.89))
                if !opaque {
                    RadialGradient(colors:[shapeColor.opacity(dark ? 0.19 : 0.22),.clear],
                                   center:UnitPoint(x:0.5,y:0.35),startRadius:0,endRadius:156)
                }
            }
        }
        .overlay(alignment:.topTrailing) {
            Button(action:close) {
                Image(systemName:"xmark").font(.system(size:10.5,weight:.bold))
                    .frame(width:24,height:24).foregroundStyle(secondary)
                    .background(Color.primary.opacity(hovering.wrappedValue ? 0.16 : (dark ? 0.10 : 0.065)),in:Circle())
                    .contentShape(Circle())
            }.buttonStyle(.plain).onHover { hovering.wrappedValue = $0 }
                .help("Schließen").accessibilityLabel("Pop-up schließen")
                .padding(.top,16).padding(.trailing,16)
        }
        .clipShape(shell)
        .overlay(shell.strokeBorder(Color.white.opacity(dark ? 0.13 : 0.78),lineWidth:0.9))
    }
}
