import SwiftUI
import AppKit
import CoreAudio
import IOKit.pwr_mgt

// MARK: - CoreAudio yordamchilari

struct AudioDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
    let uid: String
    let outputs: Int
    let inputs: Int
    let transport: UInt32

    var icon: String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeBuiltIn: return outputs > 0 ? "laptopcomputer" : "mic"
        case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt: return "hifispeaker"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return "square.stack.3d.down.right"
        default: return "speaker.wave.2"
        }
    }
}

enum CA {
    static func addr(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                     _ el: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: el)
    }

    static func deviceIDs() -> [AudioDeviceID] {
        var a = addr(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func string(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
        var a = addr(sel)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        let st = withUnsafeMutablePointer(to: &value) { ptr in
            AudioObjectGetPropertyData(id, &a, 0, nil, &size, ptr)
        }
        guard st == noErr, let v = value else { return nil }
        return v.takeRetainedValue() as String
    }

    static func uint32(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector,
                       _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var a = addr(sel, scope)
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : nil
    }

    static func channels(_ id: AudioDeviceID, input: Bool) -> Int {
        var a = addr(kAudioDevicePropertyStreamConfiguration, input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    /// Kirish kanalining drayver bergan nomi (masalan Apollo'da "TALKBACK 1"); kanal 1 dan sanaladi
    static func inputChannelName(_ id: AudioDeviceID, _ channel: Int) -> String? {
        var a = addr(kAudioObjectPropertyElementName, kAudioDevicePropertyScopeInput, AudioObjectPropertyElement(channel))
        guard AudioObjectHasProperty(id, &a) else { return nil }
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var ref: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &ref) == noErr, let r = ref else { return nil }
        let s = (r.takeRetainedValue() as String).trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }

    static func devices() -> [AudioDevice] {
        deviceIDs().compactMap { id in
            let outs = channels(id, input: false), ins = channels(id, input: true)
            guard outs + ins > 0 else { return nil }
            return AudioDevice(id: id, name: string(id, kAudioObjectPropertyName) ?? "?",
                               uid: string(id, kAudioDevicePropertyDeviceUID) ?? "\(id)",
                               outputs: outs, inputs: ins,
                               transport: uint32(id, kAudioDevicePropertyTransportType) ?? 0)
        }
    }

    static func defaultDevice(input: Bool) -> AudioDeviceID {
        uint32(AudioObjectID(kAudioObjectSystemObject),
               input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice) ?? 0
    }

    static func setDefault(_ id: AudioDeviceID, input: Bool) {
        var a = addr(input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice)
        var v = id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &v)
        if !input {
            // Tizim ovozlari ham shu qurilmaga
            var s = addr(kAudioHardwarePropertyDefaultSystemOutputDevice)
            AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &s, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &v)
        }
    }

    static func sampleRate(_ id: AudioDeviceID) -> Double {
        var a = addr(kAudioDevicePropertyNominalSampleRate)
        var v: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : 0
    }

    static func sampleRates(_ id: AudioDeviceID) -> [Double] {
        var a = addr(kAudioDevicePropertyAvailableNominalSampleRates)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ranges = [AudioValueRange](repeating: AudioValueRange(), count: Int(size) / MemoryLayout<AudioValueRange>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &ranges) == noErr else { return [] }
        let common: [Double] = [44100, 48000, 88200, 96000, 176400, 192000]
        var out = Set<Double>()
        for r in ranges {
            if r.mMinimum == r.mMaximum { out.insert(r.mMinimum) }
            else { common.filter { $0 >= r.mMinimum && $0 <= r.mMaximum }.forEach { out.insert($0) } }
        }
        return out.sorted()
    }

    static func setSampleRate(_ id: AudioDeviceID, _ rate: Double) {
        var a = addr(kAudioDevicePropertyNominalSampleRate)
        var v = rate
        AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<Float64>.size), &v)
    }

    // Mikrofon: avval "mute", bo'lmasa — balandlik 0
    static func isSettable(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress) -> Bool {
        var a = a
        var s: DarwinBoolean = false
        return AudioObjectHasProperty(id, &a) && AudioObjectIsPropertySettable(id, &a, &s) == noErr && s.boolValue
    }

    static func inputMuted(_ id: AudioDeviceID) -> Bool? {
        let a = addr(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput)
        var a2 = a
        if AudioObjectHasProperty(id, &a2) {
            var v: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(id, &a2, 0, nil, &size, &v) == noErr { return v != 0 }
        }
        return nil
    }

    static func setInputMuted(_ id: AudioDeviceID, _ mute: Bool) -> Bool {
        var a = addr(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput)
        if isSettable(id, a) {
            var v: UInt32 = mute ? 1 : 0
            return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr
        }
        // Balandlik orqali (main yoki 1-kanal)
        var ok = false
        for el in [kAudioObjectPropertyElementMain, 1, 2] as [AudioObjectPropertyElement] {
            var v = addr(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput, el)
            guard isSettable(id, v) else { continue }
            var cur: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            // Qurilma ID'si har ulanishda o'zgaradi — doimiy UID bo'yicha eslab qolamiz
            let key = "mic.vol.\(deviceUID(id) ?? "\(id)").\(el)"
            if mute {
                if AudioObjectGetPropertyData(id, &v, 0, nil, &size, &cur) == noErr, cur > 0.001 {
                    UserDefaults.standard.set(Double(cur), forKey: key)
                }
                var z: Float32 = 0
                ok = AudioObjectSetPropertyData(id, &v, 0, nil, size, &z) == noErr || ok
            } else {
                var restore = Float32((UserDefaults.standard.object(forKey: key) ?? UserDefaults.standard.object(forKey: "mic.vol.\(id).\(el)")) as? Double ?? 0.8)
                ok = AudioObjectSetPropertyData(id, &v, 0, nil, size, &restore) == noErr || ok
            }
        }
        return ok
    }

    static func deviceUID(_ id: AudioDeviceID) -> String? {
        var a = addr(kAudioDevicePropertyDeviceUID)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var ref: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &ref) == noErr, let r = ref else { return nil }
        return r.takeRetainedValue() as String
    }

    static func inputVolumeZero(_ id: AudioDeviceID) -> Bool {
        var found = false
        for el in [kAudioObjectPropertyElementMain, 1, 2] as [AudioObjectPropertyElement] {
            var v = addr(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput, el)
            guard AudioObjectHasProperty(id, &v) else { continue }
            var cur: Float32 = 1
            var size = UInt32(MemoryLayout<Float32>.size)
            guard AudioObjectGetPropertyData(id, &v, 0, nil, &size, &cur) == noErr else { continue }
            found = true
            if cur >= 0.001 { return false }
        }
        return found
    }
}

@MainActor
final class AudioModel: ObservableObject {
    static let shared = AudioModel()
    @Published var devices: [AudioDevice] = []
    @Published var output: AudioDeviceID = 0
    @Published var input: AudioDeviceID = 0
    @Published var rate: Double = 0
    @Published var rates: [Double] = []
    @Published var micMuted = false
    var statusChanged: (() -> Void)?
    private var listening = false

    var outputs: [AudioDevice] { devices.filter { $0.outputs > 0 } }
    var inputs: [AudioDevice] { devices.filter { $0.inputs > 0 } }

    func start() {
        refresh()
        guard !listening else { return }
        listening = true
        let sys = AudioObjectID(kAudioObjectSystemObject)
        for sel in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice] {
            var a = CA.addr(sel)
            AudioObjectAddPropertyListenerBlock(sys, &a, DispatchQueue.main) { _, _ in
                Task { @MainActor in AudioModel.shared.refresh() }
            }
        }
    }

    func refresh() {
        devices = CA.devices()
        output = CA.defaultDevice(input: false)
        input = CA.defaultDevice(input: true)
        rate = CA.sampleRate(output)
        rates = CA.sampleRates(output)
        let m = (CA.inputMuted(input) ?? false) || CA.inputVolumeZero(input)
        if m != micMuted { micMuted = m; statusChanged?() }
    }

    func setOutput(_ d: AudioDevice) { CA.setDefault(d.id, input: false); refresh() }
    func setInput(_ d: AudioDevice) { CA.setDefault(d.id, input: true); refresh() }
    func setRate(_ r: Double) {
        CA.setSampleRate(output, r)
        refresh()
        // Qurilma chastotani biroz kechikib almashtiradi — haqiqiy qiymatni qayta o'qiymiz
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Task { @MainActor in AudioModel.shared.refresh() } }
    }

    func toggleMic() { refresh(); setMic(muted: !micMuted) }

    func setMic(muted: Bool) {
        let id = CA.defaultDevice(input: true)
        guard id != 0 else { return }
        if CA.setInputMuted(id, muted) {
            micMuted = muted
            statusChanged?()
            Toast.show(muted ? T("Mikrofon öçirildi", "Microphone muted", "Микрофон выключен")
                             : T("Mikrofon yoqildi", "Microphone on", "Микрофон включён"),
                       devices.first { $0.id == id }?.name, icon: muted ? "mic.slash.fill" : "mic.fill",
                       color: muted ? Theme.coral : Theme.green, seconds: 1.3)
        } else {
            Toast.show(T("Bu qurilmada mikrofonni öçirib bölmaydi", "This device can't be muted",
                         "Это устройство нельзя заглушить"), devices.first { $0.id == id }?.name,
                       icon: "mic.slash", color: Theme.coral)
        }
    }

    static func rateText(_ r: Double) -> String {
        r.truncatingRemainder(dividingBy: 1000) == 0 ? "\(Int(r / 1000)) kHz" : String(format: "%.1f kHz", r / 1000)
    }
}

// MARK: - Uyg'oq rejim

@MainActor
final class AwakeModel: ObservableObject {
    static let shared = AwakeModel()
    @Published private(set) var on = false
    @Published private(set) var until: Date?
    @Published var allowDisplaySleep: Bool = UserDefaults.standard.bool(forKey: "awake.display") {
        didSet { UserDefaults.standard.set(allowDisplaySleep, forKey: "awake.display"); if on { start(until: until) } }
    }
    private var assertion: IOPMAssertionID = 0
    private var timer: Timer?
    var statusChanged: (() -> Void)?

    func toggle() { on ? stop() : start(until: nil) }

    func start(minutes: Int?) {
        start(until: minutes.map { Date().addingTimeInterval(TimeInterval($0 * 60)) })
    }

    func start(until: Date?) {
        releaseAssertion()
        let type = (allowDisplaySleep ? kIOPMAssertionTypePreventUserIdleSystemSleep : kIOPMAssertionTypePreventUserIdleDisplaySleep) as CFString
        var id: IOPMAssertionID = 0
        let r = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Max Dock — uyg'oq rejim" as CFString, &id)
        guard r == kIOReturnSuccess else {
            // Yoqib bo'lmadi — "yoniq" bo'lib ko'rinib qolmasin
            stop()
            return
        }
        assertion = id
        on = true
        self.until = until
        timer?.invalidate()
        if let until {
            let t = Timer(fire: until, interval: 0, repeats: false) { _ in Task { @MainActor in AwakeModel.shared.stop() } }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        statusChanged?()
    }

    func stop() {
        releaseAssertion()
        timer?.invalidate()
        timer = nil
        on = false
        until = nil
        statusChanged?()
    }

    private func releaseAssertion() {
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
    }

    var subtitle: String {
        guard on else { return T("Öçiq", "Off", "Выкл") }
        guard let until else { return T("Siz öçirgunça", "Until you turn it off", "Пока не выключите") }
        let m = max(0, Int(until.timeIntervalSinceNow / 60))
        return m >= 60 ? T("\(m / 60) soat \(m % 60) daq qoldi", "\(m / 60) h \(m % 60) min left", "осталось \(m / 60) ч \(m % 60) мин")
                       : T("\(m) daq qoldi", "\(m) min left", "осталось \(m) мин")
    }
}
