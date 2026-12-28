import SwiftUI
import IOBluetooth

// A native popover supplies the backdrop. Keep the same hierarchy for opaque and reduced-motion modes.
private struct Palette {
    let dark: Bool
    var blue: Color { dark ? Color(red:0.31,green:0.7,blue:1) : Color(red:0.0,green:0.36,blue:0.82) }
    var subtle: Color { dark ? Color.white.opacity(0.7) : Color.black.opacity(0.59) }
    var surface: Color { dark ? .white.opacity(0.092) : .white.opacity(0.78) }
    var edge: Color { .white.opacity(dark ? 0.13 : 0.88) }
    var rule: Color { Color.primary.opacity(0.12) }
    var alert: Color { dark ? Color(red:1,green:0.47,blue:0.47) : Color(red:0.79,green:0.11,blue:0.12) }
}

private struct Shelf: ViewModifier {
    let colors: Palette
    var radius: CGFloat = 21
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        content.background(shape.fill(colors.surface)
            .overlay(shape.strokeBorder(colors.edge,lineWidth:0.8))
            .shadow(color:.black.opacity(colors.dark ? 0.09 : 0.052),radius:9,y:3))
    }
}
private struct HoverButton: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduce
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.64 : 1)
            .scaleEffect(configuration.isPressed && !reduce ? 0.977 : 1)
            .animation(reduce ? nil : .easeOut(duration:0.13),value:configuration.isPressed)
    }
}
private struct CircleAction: View {
    let symbol:String
    let label:String
    let colors:Palette
    let action:()->Void
    var body: some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:15,weight:.semibold))
                .frame(width:31,height:31)
                .background(colors.surface,in:Circle())
                .overlay(Circle().strokeBorder(colors.edge,lineWidth:0.75))
                .shadow(color:.black.opacity(0.06),radius:2,y:1)
                .contentShape(Circle())
        }
        .help(label).accessibilityLabel(label)
    }
}

private struct Duet: View {
    @ObservedObject var mixer: Mixer
    let colors: Palette
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    private static let artwork: NSImage? = {
        guard let url = Bundle.main.url(forResource:"Earbuds",withExtension:"png") else { return nil }
        return NSImage(contentsOf:url)
    }()
    func pair(_ index: Int) -> some View {
        let item = mixer.device(index)
        let side:CGFloat = compact ? 106 : 115
        return Group {
            if let image = Self.artwork, item == nil || (item?.airPods == true && item?.name.localizedCaseInsensitiveContains("AirPods Max") == false) {
                Image(nsImage:image).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName:item?.bluetooth == false ? "hifispeaker.2.fill" : "headphones")
                    .resizable().scaledToFit().foregroundStyle(colors.subtle).padding(11)
            }
        }
        .frame(width:side,height:side * 0.76)
        .shadow(color:Color(red:0.06,green:0.18,blue:0.36).opacity(colors.dark ? 0.29 : 0.19),radius:6,y:5)
    }
    var body: some View {
        ZStack {
            // The waveform represents the route, never a microphone or a level meter.
            HStack(spacing:3) {
                ForEach(0..<15,id:\.self) { i in
                    let heights:[CGFloat] = [3,5,11,7,18,31,16,43,24,13,26,12,8,5,3]
                    let fade = Double(min(i,14-i))/7
                    Capsule().fill(colors.blue.opacity(0.23 + 0.77*fade))
                        .frame(width:3,height:heights[i]*(mixer.phase == .sharing ? 1 : 0.76))
                }
            }
            .padding(.bottom,5)
            .animation(reduce ? nil : .easeInOut(duration:0.32),value:mixer.phase)
            HStack(spacing:0) {
                pair(0).frame(width:126)
                Spacer(minLength:0)
                pair(1).frame(width:126)
            }.padding(.horizontal,7)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .accessibilityHidden(true)
    }
}

private struct VolumeBar: View {
    let level:Level
    let title:String
    let colors:Palette
    let change:(Float)->Void
    let edit:(Bool)->Void
    @GestureState private var sliding = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        GeometryReader { geo in
            let length = max(1,geo.size.width - 22)
            let current = CGFloat(level.value) * length
            ZStack(alignment:.leading) {
                Capsule().fill(Color.primary.opacity(colors.dark ? 0.19 : 0.125)).frame(height:7)
                Capsule().fill(level.muted ? Color.gray : Color(nsColor:.systemBlue))
                    .frame(width:current+11,height:7)
                Capsule()
                    .fill(.white)
                    .overlay(Capsule().strokeBorder(.black.opacity(0.06),lineWidth:0.5))
                    .frame(width:22,height:18)
                    .shadow(color:.black.opacity(0.19),radius:2,y:1)
                    .scaleEffect(sliding && !reduce ? 1.14 : 1)
                    .animation(reduce ? nil : .easeInOut(duration:0.14),value:sliding)
                    .offset(x:current)
            }
            // Keep pointer tracking direct. Only ease changes from keys or the device.
            .animation(reduce || sliding ? nil : .easeInOut(duration:0.18),value:level.value)
            .frame(width:geo.size.width,height:geo.size.height,alignment:.leading)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0)
                .updating($sliding) { _,state,_ in state = true }
                .onChanged { event in
                    edit(true)
                    change(Float(min(1,max(0,(event.location.x-11)/length))))
                }.onEnded { _ in edit(false) })
        }
        .frame(height:29).opacity(level.muted ? 0.6 : 1)
        .accessibilityElement(children:.ignore).accessibilityLabel("Lautstärke für " + title)
        .accessibilityValue(level.muted ? "Stumm" : "\(Int((level.value * 100).rounded())) Prozent")
        .accessibilityAdjustableAction { direction in change(min(1,max(0,level.value+(direction == .increment ? 0.02 : -0.02)))) }
    }
}

private struct BatteryLine:View {
    let charge:Charge
    let colors:Palette
    let device:String
    var pending:Bool
    private func cell(_ title:String, _ symbol:String, _ part: Charge.Part) -> some View {
        let percent = charge[part]
        let charging = percent != nil && charge.charging.contains(part)
        let status = charging ? " · Wird geladen" : ""
        let spoken = percent.map { "\($0) Prozent\(status)" } ?? "Nicht verfügbar"
        let amount=percent ?? 0
        let color:Color = amount <= 10 ? Color(nsColor:.systemRed) :
            amount <= 20 ? Color(nsColor:.systemOrange) : Color(nsColor:.systemGreen)
        let text=percent.map { "\($0) %" } ?? "–"
        let hint = percent != nil ? "\(title) · \(text)\(status)" :
            pending ? "Akkustand wird abgefragt …" : title == "Ladecase" ?
                "Öffne das Ladecase in der Nähe des Mac und wähle „Akkustände aktualisieren“ unter „…“." :
                "Für diese Seite liegt kein eigener Akkustand vor."
        return HStack(spacing:7) {
            ZStack {
                Circle().stroke(Color.primary.opacity(colors.dark ? 0.17 : 0.105),lineWidth:2.6)
                if amount > 0 {
                    Circle().trim(from:0,to:CGFloat(amount)/100)
                        .stroke(color,style:StrokeStyle(lineWidth:2.6,lineCap:.round))
                        .rotationEffect(.degrees(-90))
                }
                Image(systemName:symbol).font(.system(size:title == "Ladecase" ? 13 : 15,weight:.medium))
                    .foregroundStyle(percent == nil ? colors.subtle : Color.primary)
            }.frame(width:29,height:29)
            VStack(alignment:.leading,spacing:1) {
                Text(title).font(.system(size:10.5,weight:.medium)).foregroundStyle(colors.subtle)
                HStack(spacing:3) {
                    Text(text).font(.system(size:13,weight:.semibold)).monospacedDigit()
                        .foregroundStyle(percent == nil ? colors.subtle : amount <= 10 ? colors.alert : Color.primary)
                    if charging {
                        Image(systemName:"bolt.fill")
                            .font(.system(size:10.5,weight:.semibold))
                            .foregroundStyle(colors.dark ? Color(red:0.23,green:0.88,blue:0.4) :
                                Color(red:0.05,green:0.54,blue:0.21))
                            .accessibilityHidden(true)
                    }
                }
            }.fixedSize()
        }
        .frame(width:90,alignment:.leading)
        .contentShape(Rectangle()).help(hint)
        .accessibilityRepresentation {
            Text(verbatim:"Akku \(device), \(title), \(spoken)")
        }
    }
    var body:some View {
        HStack(spacing:0) {
            cell("Links","airpodpro.left",.left)
            Spacer(minLength:0)
            cell("Rechts","airpodpro.right",.right)
            Spacer(minLength:0)
            cell("Ladecase",NSImage(systemSymbolName:"airpodspro.chargingcase.wireless.fill",accessibilityDescription:nil) != nil ?
                "airpodspro.chargingcase.wireless.fill" : "airpods.chargingcase.fill",.chargingCase)
        }
        .padding(.leading,4)
        .frame(height:42)
    }
}

private struct PairRow: View {
    @ObservedObject var mixer:Mixer
    let index:Int
    let colors:Palette
    var body: some View {
        let device=mixer.device(index)
        let level=mixer.levels[index]
        let standby = device == nil ? mixer.standby[index] : nil
        let name=device?.name ?? standby?.name ?? (index == 0 ? "Erstes Paar" : "Zweites Paar")
        let canPick=mixer.phase == .idle
        let silent=level?.muted == true || level?.value == 0
        let charge=device.flatMap { mixer.batteries[$0.id] } ?? standby?.charge ?? Charge()
        let withCells=device == nil || charge.known || ((device?.airPods == true || device?.bluetooth == true) && device?.name.localizedCaseInsensitiveContains("AirPods Max") != true)
        VStack(spacing:3) {
            Button { mixer.showMenu(index) } label: {
                HStack(spacing:10) {
                    if device == nil {
                        Image(systemName:"airpodspro").font(.system(size:18,weight:.medium))
                            .foregroundStyle(colors.subtle).frame(width:32,height:32)
                            .background(Color.primary.opacity(0.061),in:Circle())
                    } else {
                        Image(systemName:device?.name.localizedCaseInsensitiveContains("AirPods Max") == true ? "airpodsmax" : device?.airPods == true ? "airpodspro" : "headphones")
                            .font(.system(size:16,weight:.medium)).frame(width:24)
                            .foregroundColor(colors.blue)
                    }
                    Text(name).font(.system(size:14,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                        .layoutPriority(1)
                    if device != nil && canPick {
                        Image(systemName:"chevron.up.chevron.down").font(.system(size:10,weight:.semibold)).foregroundStyle(colors.subtle)
                    }
                    Spacer(minLength:2)
                    if device == nil {
                        HStack(spacing:5) {
                            Text("Auswählen").font(.system(size:13,weight:.medium))
                            Image(systemName:"chevron.up.chevron.down").font(.system(size:10,weight:.semibold))
                        }.foregroundStyle(colors.blue).fixedSize()
                    } else if let level {
                        Text(level.muted ? "Stumm" : "\(Int((level.value*100).rounded())) %")
                            .monospacedDigit().font(.system(size:13,weight:.medium))
                            .foregroundStyle(colors.subtle).fixedSize()
                    }
                }
                .frame(height:device == nil ? 38 : 24)
                .contentShape(Rectangle())
            }
            .allowsHitTesting(canPick)
            .help(standby != nil ? "\(name) · Nur Akkustand verfügbar. Audioausgang auswählen." : device?.name ?? "Audioausgang für Paar \(index+1) auswählen")
            if withCells {
                BatteryLine(charge:charge,colors:colors,device:name,pending:mixer.querying && device != nil)
            }
            if let level, device != nil {
                HStack(spacing:10) {
                    Button { mixer.toggleMute(index) } label: {
                        Image(systemName:silent ? "speaker.slash.fill" : level.value < 0.32 ? "speaker.wave.1.fill" : level.value > 0.72 ? "speaker.wave.3.fill" : "speaker.wave.2.fill")
                            .font(.system(size:14)).frame(width:24,height:28).contentShape(Rectangle())
                            .foregroundStyle(silent ? colors.blue : colors.subtle)
                    }.help(silent ? "Ton einschalten" : "Stummschalten")
                     .accessibilityLabel(name + (silent ? " einschalten" : " stummschalten"))
                    VolumeBar(level:level,title:name,colors:colors,change:{ mixer.volume(index,$0) },edit:{ mixer.editing = $0 ? index : nil })
                }
            } else if device != nil {
                Text("Lautstärke am Gerät ändern").font(.system(size:12)).foregroundStyle(colors.subtle)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.leading,34)
            }
        }
        .padding(.horizontal,16)
        .frame(height:(device == nil ? 59 : 81) + (withCells ? 47 : 0))
    }
}

struct Panel: View {
    static let size=NSSize(width:382,height:531)
    @ObservedObject var mixer:Mixer
    @Environment(\.colorScheme) var mode
    @Environment(\.accessibilityReduceTransparency) var opaque
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.colorSchemeContrast) var contrast
    private var colors:Palette { Palette(dark:mode == .dark) }
    private var ready:Bool { mixer.selectedCount == 2 }
    private var active:Bool { mixer.phase == .sharing }
    private var hint:String {
        if let message=mixer.message {return message}
        if active {return "Audio wird geteilt"}
        if mixer.phase == .preparing {return "Audioausgabe wird eingerichtet …"}
        if ready {return "Beide Paare sind bereit."}
        if mixer.selectedCount == 1 {return "Verbinde noch ein Paar über Bluetooth."}
        return "Verbinde zwei AirPods-Paare über Bluetooth."
    }
    private var backdrop:some View {
        let dark=colors.dark
        let base=dark ? Color(red:0.108,green:0.115,blue:0.14) : Color(red:0.945,green:0.953,blue:0.974)
        let light=Color(red:0.3,green:0.63,blue:1)
        let tint=dark ? 0.21 : 0.22
        return ZStack {
            base.opacity(opaque || contrast == .increased ? 1 : 0.77)
            if !opaque && contrast != .increased {
                RadialGradient(colors:[light.opacity(tint),light.opacity(0)],center:UnitPoint(x:0.42,y:0.23),startRadius:0,endRadius:205)
                RadialGradient(colors:[Color(red:0.58,green:0.59,blue:1).opacity(0.12),.clear],center:.topTrailing,startRadius:0,endRadius:198)
            }
        }
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:11) {
                if mixer.page != .home {
                    CircleAction(symbol:"chevron.left",label:"Zurück",colors:colors) { mixer.page = .home }
                }
                Text(mixer.page == .home ? "DuoPods" : mixer.page == .help ? "Hilfe" : "Gekoppelte Geräte")
                    .font(.system(size:mixer.page == .home ? 21 : 19,weight:.bold)).tracking(-0.4)
                Spacer()
                CircleAction(symbol:"ellipsis",label:"Weitere Optionen",colors:colors) { mixer.options() }
            }
            .padding(.leading,5).padding(.trailing,2).frame(height:33)
            if mixer.page == .home {
                Duet(mixer:mixer,colors:colors,compact:ready || mixer.message != nil)
                    .frame(minHeight:52,maxHeight:.infinity)
                HStack(spacing:7) {
                    if active && mixer.message == nil { Circle().fill(Color(nsColor:.systemGreen)).frame(width:7,height:7) }
                    Text(hint).font(.system(size:13,weight:active ? .medium : .regular))
                        .foregroundStyle(mixer.message != nil ? colors.alert : active ? Color.primary : colors.subtle)
                        .multilineTextAlignment(.center).lineLimit(3).fixedSize(horizontal:false,vertical:true)
                }.frame(minHeight:18).padding(.bottom,16)
                VStack(spacing:0) {
                    PairRow(mixer:mixer,index:0,colors:colors)
                    Rectangle().fill(colors.rule).frame(height:0.6).padding(.leading,16)
                    PairRow(mixer:mixer,index:1,colors:colors)
                }
                .modifier(Shelf(colors:colors))
                .padding(.bottom,16)
                mainAction
                Button {
                    if active { mixer.settings() }
                    else { mixer.page = .paired; mixer.loadPaired() }
                } label: {
                    Text(active ? "Bluetooth-Einstellungen" : "Gekoppelte Geräte")
                        .foregroundStyle(colors.blue).font(.system(size:13,weight:.medium))
                        .frame(height:30).padding(.top,6).contentShape(Rectangle())
                }.disabled(mixer.phase == .preparing)
            } else if mixer.page == .help { helpPage }
            else { pairedPage }
        }
        .padding(.horizontal,16).padding(.top,14).padding(.bottom,10)
        .frame(width:Self.size.width,height:Self.size.height)
        .background(backdrop)
        .buttonStyle(HoverButton())
        .animation(reduce ? nil : .easeInOut(duration:0.22),value:mixer.page)
        .animation(reduce ? nil : .easeInOut(duration:0.22),value:mixer.selectedCount)
        .animation(reduce ? nil : .easeInOut(duration:0.2),value:mixer.phase)
    }
    private var mainAction:some View {
        Button {
            if active {mixer.stop()}
            else if ready {mixer.start()}
            else {mixer.settings()}
        } label: {
            Text(active ? "Teilen beenden" : mixer.phase == .preparing ? "Verbinden …" : ready ? "Gemeinsam hören" : "Bluetooth öffnen")
                .font(.system(size:15,weight:.semibold))
                .foregroundStyle(active ? colors.alert : Color.white)
                .frame(maxWidth:.infinity).frame(height:43)
                .background {
                    if active {Capsule().fill(colors.surface).overlay(Capsule().strokeBorder(colors.edge,lineWidth:0.8))}
                    else {
                        Capsule().fill(LinearGradient(colors:[Color(red:0.04,green:0.51,blue:1),Color(red:0,green:0.395,blue:0.913)],startPoint:.top,endPoint:.bottom))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.24),lineWidth:0.8))
                            .shadow(color:Color.blue.opacity(0.16),radius:6,y:3)
                    }
                }
                .contentShape(Capsule())
        }.disabled(mixer.phase == .preparing)
    }
    private var helpPage:some View {
        VStack(alignment:.leading,spacing:15) {
            tip("airpodspro","AirPods verbinden","Verbinde beide Paare in den Bluetooth-Einstellungen. Klicke auf den Gerätenamen, um die Auswahl zu ändern.")
            tip("waveform","Gemeinsam hören","Wähle in deiner Musik- oder Video-App die Systemausgabe. Prüfe beide Lautstärken und klicke auf „Gemeinsam hören“.")
            tip("battery.75","Akkustände prüfen","Ein Blitz zeigt, welcher Akku lädt. Ein Strich steht für einen fehlenden Wert. Öffne das Case und wähle „…“ → „Akkustände aktualisieren“.")
            tip("rectangle.on.rectangle","Case-Pop-up","Das Case muss erst „geschlossen“, dann „offen“ melden. Unter „…“ kannst du die Karte auch selbst aufrufen.")
            tip("speaker.wave.2.fill","Lautstärke ändern","Ziehe den Regler oder klicke auf den Lautsprecher zum Stummschalten. Bei AirPods Pro 2 und 3 kannst du auch am Stiel wischen, bei Max die Krone drehen.")
        }
        .padding(17).modifier(Shelf(colors:colors)).padding(.top,20)
        .frame(maxHeight:.infinity,alignment:.top)
    }
    private var pairedPage:some View {
        VStack(spacing:16) {
            Text("Wähle ein bekanntes Paar oder verbinde neue Geräte über Bluetooth.")
                .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,5).foregroundStyle(colors.subtle)
            if mixer.paired.isEmpty {
                Spacer()
                Image(systemName:"headphones").font(.system(size:42,weight:.light)).foregroundStyle(colors.subtle)
                Text("Keine Kopfhörer gefunden").font(.system(size:15,weight:.semibold))
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing:0) {
                        ForEach(mixer.paired,id:\.addressString) { device in
                            let connected=device.isConnected()
                            Button { mixer.connect(device) } label: {
                                HStack(spacing:10) {
                                    Image(systemName:"headphones")
                                    Text(device.name ?? "Kopfhörer").fontWeight(.medium).lineLimit(1)
                                    Spacer()
                                    Text(connected ? "Verbunden" : mixer.connecting == device.addressString ? "Verbinde …" : "Verbinden")
                                        .foregroundStyle(connected ? colors.subtle : colors.blue).fixedSize()
                                }.padding(15).contentShape(Rectangle())
                            }.disabled(connected || mixer.connecting != nil)
                        }
                    }.modifier(Shelf(colors:colors))
                }
            }
            if let message=mixer.message {Text(message).foregroundStyle(colors.alert).font(.system(size:12))}
            Button { mixer.settings() } label: {
                Text("Bluetooth öffnen").foregroundStyle(colors.blue).fontWeight(.semibold)
                    .frame(maxWidth:.infinity).frame(height:42).modifier(Shelf(colors:colors))
            }
        }.padding(.top,19).padding(.bottom,10)
    }
    private func tip(_ icon:String,_ title:String,_ text:String)->some View {
        HStack(alignment:.top,spacing:11) {
            Image(systemName:icon).font(.system(size:17,weight:.medium)).foregroundStyle(colors.blue).frame(width:26,height:24)
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.system(size:14,weight:.semibold))
                Text(text).font(.system(size:12.5)).lineSpacing(1).fixedSize(horizontal:false,vertical:true).foregroundStyle(colors.subtle)
            }
        }
    }
}
