import AppKit
import Combine
import IOBluetooth

struct Selection {
    // Preserve the side assigned to a known pair, even if the other connects first.
    static func matched(_ preferred: [String?], _ outputs: [Output]) -> [String?] {
        var result: [String?] = [nil, nil]
        for i in 0...1 {
            if let uid = preferred[i], !result.contains(uid), outputs.contains(where: { $0.id == uid }) {
                result[i] = uid
            }
        }
        for item in outputs where (item.bluetooth || item.airPods) && !result.contains(item.id) {
            if let index = result.firstIndex(of: nil) { result[index] = item.id }
        }
        return result
    }
}

private final class Choice: NSMenuItem {
    let handler: () -> Void
    init(_ title: String, _ action: @escaping () -> Void) {
        handler = action
        super.init(title: title, action: #selector(invoke), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }
}

final class Mixer: ObservableObject {
    enum Page { case home, paired, help }
    @Published var page: Page = .home
    enum Phase { case idle, preparing, sharing }
    @Published var devices: [Output] = []
    @Published var chosen: [String?] = [nil, nil]
    @Published var levels: [Level?] = [nil, nil]
    @Published var batteries:[String:Charge]=[:]
    @Published private(set) var standby: [Int:AccessoryPower.Pair] = [:]
    @Published private(set) var querying=false
    private var nextBatteryRead=Date.distantPast
    private var nextPowerRead=Date.distantPast
    private var readingPower=false
    private var visibilityGeneration=0
    private var power:[AccessoryPower.Pair]=[]
    private var positions:[String:Int]=[:]
    private var bluetoothLevels:[String:Charge]=[:]
    private var batteryDevices:[Output]=[]
    @Published var phase = Phase.idle
    @Published var message: String?
    @Published var paired: [IOBluetoothDevice] = []
    @Published var connecting: String?
    var onChange: ((Bool) -> Void)?
    var visible = false {
        didSet {
            guard visible != oldValue else { return }
            visibilityGeneration += 1
            nextBatteryRead = .distantPast
            nextPowerRead = .distantPast
            if !visible {
                batteries=[:]
                standby=[:]
                power=[]
                bluetoothLevels=[:]
            }
        }
    }
    var editing: Int?
    var selectedCount: Int { chosen.compactMap { $0 }.count }
    private var preferred: [String?] = [nil, nil]
    private var beforeMute: [String:Float] = [:]
    private var lastEdit = [Date.distantPast, Date.distantPast]
    private let route = Route()
    private let caseMonitor = CaseMonitor()
    private var timer: Timer?
    private var misses = 0
    private let readPower: () -> [AccessoryPower.Pair]

    init(readPower: @escaping () -> [AccessoryPower.Pair] = AccessoryPower.snapshot) {
        self.readPower = readPower
    }

    func launch() {
        preferred = (0...1).map { UserDefaults.standard.string(forKey: "device\($0)") }
        let recovered = route.recover()
        refresh()
        if !recovered { message = "Die alte Ausgabe ist noch aktiv. Prüfe die Toneinstellungen." }
        let t = Timer(timeInterval: 0.7, repeats: true) { [weak self] _ in
            guard let self, self.phase != .preparing, self.visible || self.phase == .sharing else { return }
            self.refresh()
        }
        t.tolerance = 0.10
        RunLoop.main.add(t, forMode: .common)
        timer = t
        caseMonitor.launch()
    }
    func shutdown() { caseMonitor.shutdown(); timer?.invalidate(); route.stop() }

    func device(_ i: Int) -> Output? { devices.first { $0.id == chosen[i] } }
    func refresh() {
        let next = HAL.outputs()
        if phase == .sharing {
            let connected = next.filter { chosen.contains($0.id) }
            let changed = HAL.current != route.aggregate
            let missing = connected.count < 2 || !HAL.ready(route.aggregate)
            misses = changed || missing ? misses + 1 : 0
            if misses >= 2 {
                let survivor = connected.count == 1 ? connected.first?.id : nil
                stop(reason: missing ? "Verbindung verloren. Verbinde beide Paare erneut." : "Die Tonausgabe wurde gewechselt.", survivor: survivor)
            } else if misses > 0 { return }
        }
        let oldDevices = (0...1).map { device($0) }
        if devices != next { devices = next }
        if phase == .idle {
            let selected = Selection.matched(preferred, next)
            if chosen != selected {
                chosen = selected
                if selectedCount == 2, next.count > 1, misses == 0 { message = nil }
            }
        }
        for i in 0...1 {
            if oldDevices[i] != device(i) {
                lastEdit[i] = .distantPast
                if editing == i { editing = nil }
            }
            guard editing != i, Date().timeIntervalSince(lastEdit[i]) > 0.4 else { continue }
            let level = device(i).flatMap { HAL.level($0.device) }
            if levels[i] != level { levels[i] = level }
        }
        updateBatteries()
    }
    private func displayPower() {
        let display = AccessoryPower.display(power, devices: devices, chosen: chosen,
                                             fallback: bluetoothLevels, previous: positions)
        if batteries != display.connected { batteries = display.connected }
        if standby != display.standby { standby = display.standby }
        positions = display.positions
    }

    func updateBatteries(force:Bool=false) {
        guard visible else { return }
        let generation = visibilityGeneration
        let selected = chosen.compactMap { $0 }
        let targets = devices.filter { selected.contains($0.id) && ($0.bluetooth || $0.airPods) }
        if targets != batteryDevices {
            batteryDevices=targets
            bluetoothLevels = bluetoothLevels.filter { key,_ in targets.contains { $0.id == key } }
            nextBatteryRead = .distantPast
            nextPowerRead = .distantPast
            displayPower()
        }
        // The small accessory snapshot is independent of the slower Bluetooth
        // report. It also works when a pair in its case drops the audio link.
        if !readingPower && (force || Date() >= nextPowerRead) {
            readingPower = true
            DispatchQueue.global(qos:.utility).async { [weak self, readPower] in
                let current = readPower()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.readingPower = false
                    guard self.visible, self.visibilityGeneration == generation else { return }
                    self.power = current
                    self.displayPower()
                    self.nextPowerRead = Date().addingTimeInterval(2)
                }
            }
        }
        guard !targets.isEmpty, !querying, force || Date() >= nextBatteryRead else {return}
        querying=true
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let entries=BluetoothReport.connected()
            DispatchQueue.main.async {
                guard let self else {return}
                self.querying=false
                guard self.visible, self.visibilityGeneration == generation, self.batteryDevices == targets else {return}
                let readings=BluetoothReport.match(entries,devices:self.devices)
                self.bluetoothLevels=readings.filter { key,_ in targets.contains { $0.id == key } }
                self.displayPower()
                self.nextBatteryRead=Date().addingTimeInterval(12)
            }
        }
    }
    func options() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let paired = Choice("Gekoppelte Geräte") { [weak self] in
            self?.page = .paired
            self?.loadPaired()
        }
        paired.isEnabled = phase == .idle
        let battery = Choice("Akkustände aktualisieren") { [weak self] in self?.updateBatteries(force:true) }
        battery.isEnabled = !querying
        menu.addItem(battery)
        menu.addItem(Choice("Case-Pop-up anzeigen") { [weak self] in
            guard let self else {return}
            let items: [CaseContent] = (0...1).compactMap { i in
                if let pair = self.standby[i] {return CaseContent(pair)}
                guard let device = self.device(i), device.bluetooth || device.airPods else {return nil}
                return CaseContent(name:device.name,charge:self.batteries[device.id] ?? Charge())
            }
            self.caseMonitor.showNow(fallback:items)
        })
        menu.addItem(Choice("Animation ausprobieren") { [weak self] in self?.caseMonitor.demonstrate() })
        let auto = Choice("Pop-up beim Öffnen des Cases") { [weak self] in self?.caseMonitor.toggle() }
        auto.state = CaseMonitor.enabled ? .on : .off
        menu.addItem(auto)
        menu.addItem(.separator())
        menu.addItem(paired)
        menu.addItem(Choice("Bluetooth-Einstellungen …") { [weak self] in self?.settings() })
        menu.addItem(Choice("Hilfe") { [weak self] in self?.page = .help })
        menu.addItem(.separator())
        let quit = Choice("DuoPods beenden") { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)
        menu.popUp(positioning:nil,at:NSEvent.mouseLocation,in:nil)
    }
    func showMenu(_ i: Int) {
        guard phase == .idle else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in devices {
            let duplicate = devices.filter { $0.name == item.name }.count > 1
            let title = item.name + (duplicate ? " · \(item.device)" : "")
            let choice = Choice(title) { [weak self] in self?.select(i, item.id) }
            choice.state = chosen[i] == item.id ? .on : .off
            choice.isEnabled = chosen[1-i] != item.id
            menu.addItem(choice)
        }
        if !devices.isEmpty { menu.addItem(.separator()) }
        menu.addItem(Choice("Bluetooth öffnen …") { [weak self] in self?.settings() })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
    func select(_ i: Int, _ id: String) {
        guard phase == .idle, chosen[1-i] != id else { return }
        preferred = chosen
        preferred[i] = id
        save(preferred)
        message = nil
        refresh()
    }
    private func save(_ ids: [String?]) {
        for i in 0...1 { UserDefaults.standard.set(ids[i], forKey: "device\(i)") }
    }
    func volume(_ i: Int, _ value: Float) {
        guard let item = device(i), levels[i] != nil else { return }
        if HAL.setVolume(item.device, value) {
            levels[i] = Level(value: max(0, min(1, value)), muted: false)
            lastEdit[i] = Date()
        } else { message = "Lautstärke konnte nicht geändert werden." }
    }
    func toggleMute(_ i: Int) {
        guard let item = device(i), let level = levels[i] else { return }
        if level.value == 0 {
            volume(i, beforeMute[item.id] ?? 0.12)
        } else if HAL.writable(item.device, HAL.mute), HAL.write(item.device, HAL.mute, UInt32(level.muted ? 0 : 1)) {
            levels[i]?.muted = !level.muted
            lastEdit[i] = Date()
        } else {
            beforeMute[item.id] = level.value
            volume(i, 0)
        }
    }
    func start() {
        guard phase == .idle, let a = device(0), let b = device(1) else { return }
        preferred = chosen
        save(preferred)
        phase = .preparing
        message = nil
        misses = 0
        if let error = route.create(a,b) { phase = .idle; message = error; return }
        waitForRoute(route.aggregate, tries: 40, switched: false)
    }
    private func waitForRoute(_ id: UInt32, tries: Int, switched: Bool) {
        guard phase == .preparing, route.aggregate == id else { return }
        if tries == 0 {
            stop(reason: "Beide Ausgänge müssen aktiv sein. Verbinde sie neu und versuche es erneut.")
            return
        }
        var pending = switched
        if HAL.ready(id) {
            if switched && HAL.current == id {
                phase = .sharing
                onChange?(true)
                return
            }
            if !switched { pending = HAL.current == id || HAL.setDefault(id) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now()+0.12) { [weak self] in
            self?.waitForRoute(id, tries: tries-1, switched: pending)
        }
    }
    func stop(reason: String? = nil, survivor: String? = nil) {
        message = route.stop(prefer: survivor) ? reason : "DuoPods konnte die Ausgabe nicht entfernen. Öffne Audio-MIDI-Setup."
        phase = .idle
        misses = 0
        onChange?(false)
    }
    func loadPaired() {
        paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter {
            $0.deviceClassMajor == kBluetoothDeviceClassMajorAudio || $0.name?.localizedCaseInsensitiveContains("AirPods") == true
        }.sorted { ($0.name ?? "") < ($1.name ?? "") }
    }
    func connect(_ device: IOBluetoothDevice) {
        guard connecting == nil, let address = device.addressString else { return }
        connecting = address
        message = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let target = IOBluetoothDevice(addressString: address)
            let success = target?.isConnected() == true || target?.openConnection() == kIOReturnSuccess
            DispatchQueue.main.asyncAfter(deadline: .now()+1.2) {
                guard let self else { return }
                self.connecting = nil
                self.refresh()
                self.loadPaired()
                if self.selectedCount == 2 { self.page = .home }
                if !success || self.selectedCount < 2 {
                    self.message = success ? "Falls ein Paar fehlt, aktiviere es unter Bluetooth." : "Öffne das Ladecase und verbinde das Paar unter Bluetooth."
                }
            }
        }
    }
    func settings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
    }
}
