// Presenter: Menüleisten-App, die Kopfhörer-Drücke und angelernte Tasten in Folienwechsel übersetzt.
import Cocoa
import SwiftUI
import MediaPlayer
import AVFoundation
import IOKit.hid
import ServiceManagement
import CoreAudio

// Namen der verbundenen Bluetooth-Kopfhörer, über Core Audio (braucht keine Bluetooth-Freigabe).
func bluetoothHeadphones() -> [String] {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
    var names: [String] = []
    for id in ids {
        var transport: UInt32 = 0
        var tSize = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyTransportType
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &tSize, &transport) == noErr,
              transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else { continue }
        var name: Unmanaged<CFString>?
        var nSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        addr.mSelector = kAudioObjectPropertyName
        let status = withUnsafeMutablePointer(to: &name) { AudioObjectGetPropertyData(id, &addr, 0, nil, &nSize, $0) }
        if status == noErr, let n = name?.takeRetainedValue() as String?, !names.contains(n) { names.append(n) } // Ein- und Ausgang tragen denselben Namen
    }
    return names
}

// (Titel, Taste vor, Taste zurück)
// Erstes Bluetooth-Gerät mit Tonausgang (die AirPods melden Ein- und Ausgang als zwei Geräte).
func bluetoothOutput() -> AudioDeviceID? {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return nil }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return nil }
    for id in ids {
        var transport: UInt32 = 0
        var tSize = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyTransportType
        addr.mScope = kAudioObjectPropertyScopeGlobal
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &tSize, &transport) == noErr,
              transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else { continue }
        addr.mSelector = kAudioDevicePropertyStreams
        addr.mScope = kAudioObjectPropertyScopeOutput
        var sSize: UInt32 = 0
        if AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &sSize) == noErr, sSize > 0 { return id }
    }
    return nil
}

let layouts: [(String, CGKeyCode, CGKeyCode)] = [("Bild ↓ / Bild ↑", 121, 116), ("Pfeil rechts / links", 124, 123), ("Leertaste / Rücktaste", 49, 51)]

// Tasten, die PowerPoint schon selbst versteht: anlernen würde doppelt blättern.
func alreadyWorks(page: Int, usage: Int) -> Bool {
    page == 7 && [0x28, 0x2A, 0x2C, 0x4B, 0x4E, 0x4F, 0x50, 0x51, 0x52, 0x58].contains(usage)
}
// Anlernbar: Tastatur-, Medien- und Knopf-Eingaben, aber nie die linke Maustaste.
func learnable(page: Int, usage: Int) -> Bool {
    (page == 7 && usage >= 4 && usage <= 0xE7) || (page == 12 && usage > 0) || (page == 9 && usage > 1)
}
// Lesbarer Name einer HID-Taste für die Liste im Fenster.
func keyLabel(page: Int, usage: Int) -> String {
    switch page {
    case 7 where (4...29).contains(usage): return "Taste " + String(UnicodeScalar(UInt8(usage - 4 + 65)))
    case 7 where (30...39).contains(usage): return "Taste \((usage - 29) % 10)"
    case 7 where (58...69).contains(usage): return "Taste F\(usage - 57)"
    case 9: return "Knopf \(usage)"
    case 12: return String(format: "Medientaste 0x%X", usage)
    default: return String(format: "Taste 0x%X", usage)
    }
}

if CommandLine.arguments.contains("--selftest") {
    precondition(alreadyWorks(page: 7, usage: 0x28) && !alreadyWorks(page: 12, usage: 0xE9))
    precondition(learnable(page: 12, usage: 0xE9) && learnable(page: 9, usage: 2) && !learnable(page: 9, usage: 1) && !learnable(page: 1, usage: 0x30))
    precondition(keyLabel(page: 7, usage: 4) == "Taste A" && keyLabel(page: 7, usage: 30) == "Taste 1" && keyLabel(page: 7, usage: 39) == "Taste 0")
    precondition(keyLabel(page: 7, usage: 58) == "Taste F1" && keyLabel(page: 9, usage: 3) == "Knopf 3")
    precondition(elapsed(5) == "5 s" && elapsed(125) == "2 min 5 s" && elapsed(3725) == "1 h 2 min")
    precondition(shortcutLabel(code: 35, flags: [.command, .shift], chars: "p") == "⇧⌘P" && shortcutLabel(code: 96, flags: [], chars: nil) == "F5")
    precondition(cgFlags([.command, .option]) == [.maskCommand, .maskAlternate] && Action.start.key!.0 == 36)
    print("selftest ok"); exit(0)
}

// Menüleisten-Logo: ein P mit Schatten, rot wenn an, weiß wenn aus.
func logo(on: Bool) -> NSImage {
    let img = NSImage(size: NSSize(width: 16, height: 18), flipped: false) { _ in
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowOffset = NSSize(width: 0.8, height: -0.8)
        shadow.shadowBlurRadius = 1.2
        NSAttributedString(string: "P", attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .heavy),
            .foregroundColor: on ? NSColor.systemRed : NSColor.white,
            .shadow: shadow,
        ]).draw(at: NSPoint(x: 2, y: 0))
        return true
    }
    img.isTemplate = false // eigene Farben statt Systemfarbe
    return img
}

// Was 1×, 2× und 3× Drücken auslösen kann.
enum Action: String, CaseIterable, Identifiable {
    case forward, back, black, white, start, end, none, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .forward: return "Vor"
        case .back: return "Zurück"
        case .black: return "Bildschirm schwarz (B)"
        case .white: return "Bildschirm weiß (W)"
        case .start: return "Präsentation starten (⌘⇧↩)"
        case .end: return "Präsentation beenden (Esc)"
        case .none: return "Nichts"
        case .custom: return "Eigene Taste …"
        }
    }
    // Feste Tasten (Code, Umschalttasten) für die Aktionen ohne Vor/Zurück/Eigene.
    var key: (CGKeyCode, CGEventFlags)? {
        switch self {
        case .black: return (11, [])
        case .white: return (13, [])
        case .start: return (36, [.maskCommand, .maskShift])
        case .end: return (53, [])
        default: return nil
        }
    }
}

// Lesbarer Name eines Tastenkürzels, z. B. "⌘⇧P".
func shortcutLabel(code: Int, flags: NSEvent.ModifierFlags, chars: String?) -> String {
    var t = ""
    if flags.contains(.control) { t += "⌃" }
    if flags.contains(.option) { t += "⌥" }
    if flags.contains(.shift) { t += "⇧" }
    if flags.contains(.command) { t += "⌘" }
    let special: [Int: String] = [36: "↩", 48: "⇥", 49: "Leertaste", 51: "⌫", 53: "Esc", 115: "Pos1", 119: "Ende", 116: "Bild ↑", 121: "Bild ↓",
                                  123: "←", 124: "→", 125: "↓", 126: "↑", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
    return t + (special[code] ?? (chars ?? "?").uppercased())
}

func cgFlags(_ f: NSEvent.ModifierFlags) -> CGEventFlags {
    var c: CGEventFlags = []
    if f.contains(.command) { c.insert(.maskCommand) }
    if f.contains(.shift) { c.insert(.maskShift) }
    if f.contains(.option) { c.insert(.maskAlternate) }
    if f.contains(.control) { c.insert(.maskControl) }
    return c
}

func elapsed(_ s: Int) -> String {
    s < 60 ? "\(s) s" : s < 3600 ? "\(s / 60) min \(s % 60) s" : "\(s / 3600) h \(s % 3600 / 60) min"
}

struct Learned: Identifiable { let id: String; let name: String; let forward: Bool }

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, ObservableObject {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let toggleItem = NSMenuItem(title: "Aktiv", action: #selector(flip), keyEquivalent: "")
    let headphonesItem = NSMenuItem(title: "Kopfhörer: …", action: nil, keyEquivalent: "")
    let lastItem = NSMenuItem(title: "Zuletzt: noch nichts", action: nil, keyEquivalent: "")
    let rc = MPRemoteCommandCenter.shared()
    let defaults = UserDefaults.standard
    var toneDevice: AudioDeviceID? // Gerät, auf dem der stille Ton gerade läuft
    var engine: AVAudioEngine? // nur vorhanden, solange der stille Ton läuft
    let player = AVAudioPlayerNode()
    let silence: AVAudioPCMBuffer = {
        let b = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!, frameCapacity: 44100)!
        b.frameLength = 44100 // Nullen = Stille
        return b
    }()
    var hid: IOHIDManager?
    var window: NSWindow?
    var lastPress = Date.distantPast
    var lastEvent: String?
    var lastOtherApp: pid_t? // zuletzt aktive fremde App, z. B. PowerPoint
    var lastDate = Date()

    @Published var active = false
    @Published var lastText = "noch nichts"
    @Published var headphoneText = "…"
    @Published var learning: Bool? // true = vor, false = zurück
    @Published var axOK = false
    @Published var recordingSlot: Int? // 1, 2 oder 3, während eine eigene Taste aufgenommen wird
    var keyMonitor: Any?
    @Published var inputOK = false

    var tone: Bool {
        get { defaults.bool(forKey: "tone") }
        set { objectWillChange.send(); defaults.set(newValue, forKey: "tone"); updateTone(); updatePlaybackState() }
    }
    var double: Bool {
        get { defaults.bool(forKey: "double") }
        set { objectWillChange.send(); defaults.set(newValue, forKey: "double") }
    }
    var layout: Int {
        get { let n = defaults.integer(forKey: "layout"); return layouts.indices.contains(n) ? n : 0 }
        set { objectWillChange.send(); defaults.set(newValue, forKey: "layout") }
    }
    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { note("Autostart ging nicht: \(error.localizedDescription)") }
        }
    }

    // Angelernt: "hersteller:produkt:seite:taste" -> "vor"/"zurück", dazu ein lesbarer Name pro Eintrag.
    var bindings: [String: String] { defaults.dictionary(forKey: "bindings") as? [String: String] ?? [:] }
    var bindingNames: [String: String] { defaults.dictionary(forKey: "bindingNames") as? [String: String] ?? [:] }
    var learned: [Learned] {
        bindings.map { Learned(id: $0.key, name: bindingNames[$0.key] ?? "Gerät (\($0.key))", forward: $0.value == "vor") }.sorted { $0.name < $1.name }
    }

    var commands: [(MPRemoteCommand, Bool)] { // true = vor
        [(rc.playCommand, true), (rc.pauseCommand, true), (rc.togglePlayPauseCommand, true), (rc.nextTrackCommand, false), (rc.previousTrackCommand, false)] // AirPods: 2× = Next, 3× = Previous
    }

    func applicationDidFinishLaunching(_: Notification) {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        for (c, forward) in commands { c.addTarget { [unowned self] _ in
            if c === rc.nextTrackCommand { perform(2, from: "2×, \(headphoneName())") }
            else if c === rc.previousTrackCommand { perform(3, from: "3×, \(headphoneName())") }
            else { press() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.reclaim() }
            return .success
        } }

        let menu = NSMenu()
        menu.delegate = self
        toggleItem.target = self
        menu.addItem(toggleItem)
        menu.addItem(headphonesItem)
        menu.addItem(lastItem)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Einstellungen …", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu

        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() { lastOtherApp = front.processIdentifier }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.processIdentifier != getpid() { self?.lastOtherApp = a.processIdentifier }
        }
        setActive(true)
        if !bindings.isEmpty { startHID() } // Eingabeüberwachung nur fragen, wenn gebraucht
        refresh()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh(); self?.tick() }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.reclaim() }
    }

    func menuWillOpen(_: NSMenu) { refresh() }

    // App erneut geöffnet (Spotlight, Finder, Dock), während sie schon läuft: Einstellungen zeigen.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        openSettings()
        return false
    }

    func refresh() {
        _ = headphoneName()
        let ax = AXIsProcessTrusted(), input = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        if axOK != ax { axOK = ax }
        if inputOK != input { inputOK = input }
        if active && tone && toneDevice != bluetoothOutput() {
            let wanted = active
            active = false; updateTone() // abbauen
            active = wanted; updateTone() // neu aufs aktuelle Gerät
        }
    }

    // Aktualisiert Anzeige und Tooltip; liefert den Namen für "Zuletzt".
    func headphoneName() -> String {
        let names = bluetoothHeadphones()
        let text = names.isEmpty ? "keine verbunden" : names.joined(separator: ", ")
        if headphoneText != text { headphoneText = text }
        headphonesItem.title = "Kopfhörer: \(text)"
        item.button?.toolTip = "Presenter – \(text)"
        return names.isEmpty ? "Kopfhörer" : text
    }

    func note(_ text: String) {
        lastEvent = text
        lastDate = Date()
        tick()
    }

    // "Zuletzt" mit Zeit, die jede Sekunde hochzählt.
    func tick() {
        guard let event = lastEvent else { return }
        let text = "\(event) · vor \(elapsed(Int(Date().timeIntervalSince(lastDate))))"
        if lastText != text { lastText = text }
        lastItem.title = "Zuletzt: \(text)"
    }

    // Belegung je Anzahl Drücke; Standard: 1× vor, 2× und 3× zurück.
    func action(_ n: Int) -> Action { Action(rawValue: defaults.string(forKey: "action\(n)") ?? "") ?? (n == 1 ? .forward : .back) }
    func setAction(_ a: Action, _ n: Int) {
        objectWillChange.send()
        defaults.set(a.rawValue, forKey: "action\(n)")
        if a == .custom && defaults.object(forKey: "customCode\(n)") == nil { record(n) }
    }
    func customLabel(_ n: Int) -> String { defaults.string(forKey: "customLabel\(n)") ?? "noch keine Taste" }

    func perform(_ n: Int, from source: String) {
        guard active else { return }
        let a = action(n)
        switch a {
        case .forward: turn(true, from: source)
        case .back: turn(false, from: source)
        case .none: note("\(n)× drücken: nicht belegt")
        case .custom:
            guard let code = defaults.object(forKey: "customCode\(n)") as? Int else { note("\(n)× drücken: noch keine eigene Taste"); return }
            let flags = CGEventFlags(rawValue: UInt64(defaults.integer(forKey: "customFlags\(n)")))
            sendKey(CGKeyCode(code), flags)
            note("\(customLabel(n)) von \(source)")
        default:
            if let (code, flags) = a.key { sendKey(code, flags) }
            note("\(a.title) von \(source)")
        }
    }

    // Nimmt im Einstellungsfenster das nächste Tastenkürzel für 1×/2×/3× auf.
    func record(_ n: Int) {
        stopRecording()
        recordingSlot = n
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, let slot = recordingSlot else { return e }
            let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
            objectWillChange.send()
            defaults.set(Int(e.keyCode), forKey: "customCode\(slot)")
            defaults.set(Int(cgFlags(mods).rawValue), forKey: "customFlags\(slot)")
            defaults.set(shortcutLabel(code: Int(e.keyCode), flags: mods, chars: e.charactersIgnoringModifiers), forKey: "customLabel\(slot)")
            defaults.set(Action.custom.rawValue, forKey: "action\(slot)")
            stopRecording()
            return nil // Taste nicht ans Fenster weitergeben
        }
    }
    func stopRecording() {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
        recordingSlot = nil
    }

    // Schickt eine Taste an die Präsentation (bei offenem Einstellungsfenster an die zuletzt benutzte App).
    func sendKey(_ code: CGKeyCode, _ flags: CGEventFlags) {
        let events = [true, false].compactMap { CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: $0) }
        events.forEach { $0.flags = flags }
        if NSApp.isActive, let pid = lastOtherApp { events.forEach { $0.postToPid(pid) } } else { events.forEach { $0.post(tap: .cghidEventTap) } }
    }

    func turn(_ forward: Bool, from source: String) {
        guard active else { return }
        let l = layouts[layout]
        sendKey(forward ? l.1 : l.2, [])
        note("\(forward ? "Vor" : "Zurück") von \(source)")
    }

    // Erster Druck blättert sofort vor. Ein zweiter innerhalb 2 s nimmt das zurück und geht eins zurück.
    func press() {
        if double && action(1) == .forward && Date().timeIntervalSince(lastPress) < 2 {
            lastPress = .distantPast
            turn(false, from: "Doppeldruck")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.turn(false, from: "Doppeldruck") }
        } else {
            lastPress = Date()
            perform(1, from: headphoneName())
        }
    }

    // Stiller Ton: hält die AirPods im Zustand "spielt", damit Drücke Medienbefehle bleiben und nicht Siri starten.
    func updateTone() {
        if active && tone {
            if let e = engine, e.isRunning, player.isPlaying { return }
            let e = engine ?? AVAudioEngine()
            if engine == nil {
                // Stille direkt an die AirPods: nur wenn dort Ton ankommt, senden sie beim Doppelklick "Nächster Titel".
                if var id = bluetoothOutput(), let unit = e.outputNode.audioUnit {
                    AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
                    toneDevice = id
                } else { toneDevice = nil }
                e.attach(player)
                e.connect(player, to: e.mainMixerNode, format: silence.format)
                engine = e
            }
            player.stop()
            player.scheduleBuffer(silence, at: nil, options: .loops)
            do { try e.start(); player.play() } catch { note("Ton ging nicht: \(error.localizedDescription)") }
        } else if let e = engine {
            // Engine ganz abbauen: nur stoppen lässt macOS die App weiter als Audio-Client führen.
            player.stop()
            e.stop()
            e.detach(player)
            engine = nil
            toneDevice = nil
        }
    }

    // Ohne Ton nur "pausiert" melden: macOS schickt die Kopfhörerbefehle trotzdem an uns, zeigt aber nichts als laufend an.
    func updatePlaybackState() {
        MPNowPlayingInfoCenter.default().playbackState = !active ? .stopped : tone ? .playing : .paused
    }

    // Musik-Apps wie Spotify übernehmen die Kopfhörertasten, sobald sie spielen.
    // Wir melden uns regelmäßig neu als laufende Wiedergabe, damit die Befehle bei uns landen.
    // shortcut: macOS bietet dafür keinen offiziellen Vorrang; wirkt nur, solange keine andere App danach neu startet.
    func reclaim() {
        guard active, tone else { return } // ohne Ton nicht: sonst blinkt "spielt" in der Mediensteuerung
        let center = MPNowPlayingInfoCenter.default()
        center.playbackState = .paused
        center.playbackState = .playing
        player.stop(); updateTone()
    }

    func startHID() {
        if hid != nil { return }
        guard IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) else { note("Eingabeüberwachung fehlt, App neu starten"); return }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(m, nil)
        IOHIDManagerRegisterInputValueCallback(m, { ctx, _, _, value in
            Unmanaged<App>.fromOpaque(ctx!).takeUnretainedValue().input(value)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerOpen(m, 0)
        hid = m
    }

    func input(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let page = Int(IOHIDElementGetUsagePage(element)), usage = Int(IOHIDElementGetUsage(element))
        guard IOHIDValueGetIntegerValue(value) == 1, learnable(page: page, usage: usage) else { return }
        let device = IOHIDElementGetDevice(element)
        func prop(_ key: String) -> Any? { IOHIDDeviceGetProperty(device, key as CFString) }
        if prop(kIOHIDBuiltInKey) as? Bool == true { return } // eingebaute Tastatur nie anfassen
        if prop(kIOHIDTransportKey) as? String == "Audio" { return } // Kopfhörer laufen schon über die Medienbefehle
        let name = prop(kIOHIDProductKey) as? String ?? "Gerät"
        let id = "\(prop(kIOHIDVendorIDKey) as? Int ?? 0):\(prop(kIOHIDProductIDKey) as? Int ?? 0):\(page):\(usage)"
        if let forward = learning {
            cancelLearn()
            if alreadyWorks(page: page, usage: usage) { note("\(name): Taste geht schon ohne Anlernen"); return }
            objectWillChange.send()
            var b = bindings; b[id] = forward ? "vor" : "zurück"; defaults.set(b, forKey: "bindings")
            var n = bindingNames; n[id] = "\(name) · \(keyLabel(page: page, usage: usage))"; defaults.set(n, forKey: "bindingNames")
            note("\(name) für \(forward ? "Vor" : "Zurück") angelernt")
        } else if let direction = bindings[id] {
            turn(direction == "vor", from: name)
        }
    }

    func learn(_ forward: Bool) {
        startHID()
        guard hid != nil else { return }
        learning = forward
        item.button?.title = forward ? " vor?" : " zurück?"
        note("warte auf Taste für \(forward ? "Vor" : "Zurück")")
    }
    func cancelLearn() { learning = nil; item.button?.title = "" }
    func remove(_ id: String) {
        objectWillChange.send()
        var b = bindings; b[id] = nil; defaults.set(b, forKey: "bindings")
        var n = bindingNames; n[id] = nil; defaults.set(n, forKey: "bindingNames")
    }
    func removeAll() {
        objectWillChange.send()
        defaults.removeObject(forKey: "bindings"); defaults.removeObject(forKey: "bindingNames")
        note("Belegung gelöscht")
    }

    @objc func openSettings() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(app: self)))
            w.title = "Presenter"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
    @objc func flip() { setActive(!active) }

    func setActive(_ on: Bool) {
        active = on
        for (c, _) in commands { c.isEnabled = on }
        if on {
            // Titel und App-Icon für die Mediensteuerung von macOS.
            let icon = NSApp.applicationIconImage ?? NSImage()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = [
                MPMediaItemPropertyTitle: "Presenter",
                MPMediaItemPropertyArtist: "Präsentation steuern",
                MPMediaItemPropertyArtwork: MPMediaItemArtwork(boundsSize: icon.size) { _ in icon },
            ]
        }
        updatePlaybackState()
        toggleItem.state = on ? .on : .off
        updateTone()
        item.button?.image = logo(on: on)
        item.button?.imagePosition = .imageLeading
    }
}

struct SettingsView: View {
    @ObservedObject var app: App

    var body: some View {
        Form {
            Section("Status") {
                Toggle("Presenter aktiv", isOn: Binding(get: { app.active }, set: { app.setActive($0) }))
                LabeledContent("Kopfhörer", value: app.headphoneText)
                LabeledContent("Zuletzt", value: app.lastText)
            }
            Section {
                Picker("Modus", selection: $app.tone) {
                    Text("Einfach: nur vor").tag(false)
                    Text("Mit stillem Ton: 2× = zurück").tag(true)
                }
                Toggle("Doppeldruck blättert zurück", isOn: $app.double)
            } header: {
                Text("Kopfhörer")
            } footer: {
                Text("Mit stillem Ton schickt Presenter unhörbare Stille an die AirPods. Dann melden sie einen Doppeldruck als „Nächster Titel“: 1× = vor, 2× und 3× = zurück, ohne Wartezeit. Der Mac-Ton bleibt, wo er ist. Die Option „Doppeldruck blättert zurück“ ist der Notbehelf für den einfachen Modus.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                ForEach(1...3, id: \.self) { n in
                    Picker("\(n)× drücken", selection: Binding(get: { app.action(n) }, set: { app.setAction($0, n) })) {
                        ForEach(Action.allCases) { Text($0.title).tag($0) }
                    }
                    if app.action(n) == .custom {
                        HStack {
                            if app.recordingSlot == n {
                                Text("Drück jetzt das Tastenkürzel …").foregroundStyle(.orange)
                                Spacer()
                                Button("Abbrechen") { app.stopRecording() }
                            } else {
                                Text("Eigene Taste: \(app.customLabel(n))").foregroundStyle(.secondary)
                                Spacer()
                                Button("Neu aufnehmen") { app.record(n) }
                            }
                        }
                    }
                }
            } header: {
                Text("Belegung der Drücke")
            } footer: {
                Text("2× und 3× kommen nur im Modus „Mit stillem Ton“ an. „Vor“ und „Zurück“ nutzen die Tasten aus „Gesendete Tasten“. Eigene Tasten nimmst du hier im Fenster auf, auch mit ⌘, ⇧, ⌥ oder ⌃.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Gesendete Tasten") {
                Picker("Vor / Zurück", selection: $app.layout) {
                    ForEach(layouts.indices, id: \.self) { Text(layouts[$0].0).tag($0) }
                }
            }
            Section {
                if app.learned.isEmpty {
                    Text("Noch kein Gerät angelernt.").foregroundStyle(.secondary)
                }
                ForEach(app.learned) { l in
                    HStack {
                        Text(l.name)
                        Spacer()
                        Text(l.forward ? "Vor" : "Zurück").foregroundStyle(.secondary)
                        Button { app.remove(l.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).help("Entfernen")
                    }
                }
                HStack {
                    if let forward = app.learning {
                        Text("Drück jetzt am Gerät die Taste für „\(forward ? "Vor" : "Zurück")“ …")
                        Spacer()
                        Button("Abbrechen") { app.cancelLearn() }
                    } else {
                        Button("Taste für Vor anlernen") { app.learn(true) }
                        Button("Taste für Zurück anlernen") { app.learn(false) }
                        Spacer()
                        Button("Alle löschen", role: .destructive) { app.removeAll() }.disabled(app.learned.isEmpty)
                    }
                }
            } header: {
                Text("Geräte anlernen")
            } footer: {
                Text("Für Maus, Tastatur, Gamepad oder Selfie-Auslöser. Die eingebaute Mac-Tastatur und die linke Maustaste werden ignoriert.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("System") {
                Toggle("Beim Anmelden starten", isOn: $app.launchAtLogin)
                permission("Bedienungshilfen (Tasten senden)", app.axOK, "Privacy_Accessibility")
                permission("Eingabeüberwachung (nur fürs Anlernen)", app.inputOK, "Privacy_ListenEvent")
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 760)
    }

    func permission(_ title: String, _ ok: Bool, _ anchor: String) -> some View {
        LabeledContent(title) {
            if ok {
                Label("erteilt", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Freigeben …") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
                }
            }
        }
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
