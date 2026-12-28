import AppKit
import CoreBluetooth
import IOBluetooth
import notify

// Handle the high-volume scan off the UI thread. Discard unrelated data
// immediately. No peripheral connection, packet logging or pairing requests.
private final class LidRadio: NSObject, CBCentralManagerDelegate {
    private let queue = DispatchQueue(label:"de.duopods.lid",qos:.utility)
    private var central: CBCentralManager?
    private var recent: [UUID:(CaseSignal,TimeInterval)] = [:]
    private let handle: (CaseSignal,UUID,String?,Int) -> Void
    private let ready: () -> Void
    init(ready:@escaping ()->Void, handle:@escaping (CaseSignal,UUID,String?,Int)->Void) {
        self.ready = ready
        self.handle = handle
        super.init()
        queue.async { [weak self] in
            guard let self, CBManager.authorization != .denied && CBManager.authorization != .restricted else {return}
            self.central = CBCentralManager(delegate:self,queue:self.queue,
                options:[CBCentralManagerOptionShowPowerAlertKey:false])
        }
    }
    func stop() {
        queue.async { [self] in
            if central?.isScanning == true { central?.stopScan() }
            central?.delegate = nil
            central = nil
            recent.removeAll()
        }
    }
    func centralManagerDidUpdateState(_ central:CBCentralManager) {
        guard central.state == .poweredOn else {recent.removeAll(); return}
        if !central.isScanning {
            central.scanForPeripherals(withServices:nil,options:[CBCentralManagerScanOptionAllowDuplicatesKey:true])
        }
        DispatchQueue.main.async { [weak self] in self?.ready() }
    }
    func centralManager(_ central:CBCentralManager,didDiscover peripheral:CBPeripheral,
                        advertisementData:[String:Any],rssi RSSI:NSNumber) {
        let strength = RSSI.intValue
        guard strength >= -83, strength < 0,
              let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              let signal = CaseSignal.decode(data) else {return}
        let id = peripheral.identifier
        let now = ProcessInfo.processInfo.systemUptime
        if let prior = recent[id], prior.0 == signal, now-prior.1 < 0.6 {return}
        recent = recent.filter { now-$0.value.1 < 15 }
        guard recent[id] != nil || recent.count < 24 else {return}
        recent[id] = (signal,now)
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
        DispatchQueue.main.async { [weak self] in self?.handle(signal,id,name,strength) }
    }
}

final class CaseMonitor: NSObject {
    private static let preference = "showCasePopup"
    static var enabled: Bool {
        get { (UserDefaults.standard.object(forKey:preference) as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue,forKey:preference) }
    }
    private let cards = CaseWindows()
    private var detector = CaseDetection(now:ProcessInfo.processInfo.systemUptime)
    private var pairedNames: [String] = []
    private var radio: LidRadio?
    private var timer: Timer?
    private var tokens: [Int32] = []
    private var generation = 0
    private var reading = false
    private var readAgain = false
    private var sleeping = false
    private var lastRead: TimeInterval = -.infinity
    private var now:TimeInterval { ProcessInfo.processInfo.systemUptime }
    private let worker = DispatchQueue(label:"de.duopods.accessory",qos:.utility)

    func launch() {
        let center = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.screensDidSleepNotification,NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self,selector:#selector(pause),name:n,object:nil)
        }
        for n in [NSWorkspace.screensDidWakeNotification,NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self,selector:#selector(resume),name:n,object:nil)
        }
        begin()
    }
    @objc private func pause() { sleeping = true; stop() }
    @objc private func resume() { sleeping = false; begin() }
    func shutdown() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        stop()
    }
    func toggle() {
        Self.enabled.toggle()
        if Self.enabled {begin()} else {stop()}
    }
    private func stop() {
        generation += 1
        timer?.invalidate()
        timer = nil
        for token in tokens {notify_cancel(token)}
        tokens.removeAll()
        radio?.stop()
        radio = nil
        cards.hideAll()
        pairedNames = []
        detector = CaseDetection(now:now)
        reading = false
        readAgain = false
        lastRead = -.infinity
    }
    private func begin() {
        guard !sleeping, Self.enabled, radio == nil else { return }
        generation += 1
        let session = generation
        detector = CaseDetection(now:now)
        // Establish a baseline: an already present case should not cause an
        // unsolicited card every time DuoPods launches or the Mac wakes.
        requestPower()
        for key in ["com.apple.system.accpowersources.attach","com.apple.system.accpowersources.timeremaining",
                    "com.apple.system.accpowersources.source"] {
            var token: Int32 = -1
            if notify_register_dispatch(key,&token,.main,{ [weak self] _ in
                guard let self, self.generation == session else {return}
                self.requestPower()
            }) == NOTIFY_STATUS_OK {tokens.append(token)}
        }
        let timer = Timer(timeInterval:3,repeats:true) { [weak self] _ in
            guard let self, self.generation == session else {return}
            if self.now - self.lastRead > 2.4 {self.requestPower()}
        }
        timer.tolerance = 0.4
        RunLoop.main.add(timer,forMode:.common)
        self.timer = timer
        radio = LidRadio(ready:{ [weak self] in
            guard let self, self.generation == session else {return}
            // A Bluetooth restart ends the previous observation session.
            let snapshot = self.detector.pairs
            self.detector = CaseDetection(now:self.now)
            _ = self.detector.system(snapshot,now:self.now)
            self.worker.async { [weak self] in
                let names = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [])
                    .filter { $0.deviceClassMajor == kBluetoothDeviceClassMajorAudio || $0.name?.localizedCaseInsensitiveContains("AirPods") == true }
                    .compactMap { $0.name }
                DispatchQueue.main.async {
                    guard let self, self.generation == session else {return}
                    self.pairedNames = names
                }
            }
        }, handle:{ [weak self] signal,token,name,strength in
            guard let self, self.generation == session else {return}
            if let event = self.detector.radio(signal, token:token, name:name, strength:strength,
                                                pairedNames:self.pairedNames, now:self.now) {
                self.cards.handle(event)
            }
            if signal.open && self.now-self.lastRead > 0.75 {self.requestPower()}
        })
    }

    private func requestPower() {
        guard !reading else { readAgain = true;return }
        reading = true
        let session = generation
        worker.async { [weak self] in
            let snapshot = AccessoryPower.snapshot()
            DispatchQueue.main.async {
                guard let self, self.generation == session else {return}
                self.reading = false
                self.lastRead = self.now
                let events = self.detector.system(snapshot,now:self.now)
                for event in events {self.cards.handle(event)}
                if self.readAgain {self.readAgain = false;self.requestPower()}
            }
        }
    }

    func demonstrate() {if !sleeping {cards.demonstrate()}}

    // Preview is always explicit, even when automatic pop-ups are switched off.
    // Use real readings or dashes rather than generating sample percentages.
    func showNow(fallback:[CaseContent]) {
        let session = generation
        worker.async { [weak self] in
            let snapshot = AccessoryPower.snapshot()
            DispatchQueue.main.async {
                guard let self,self.generation == session,!self.sleeping else {return}
                let values = self.detector.preview(snapshot,fallback:fallback,now:self.now)
                self.cards.showOnly(values)
            }
        }
    }
}
