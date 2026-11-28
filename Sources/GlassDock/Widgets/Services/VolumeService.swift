import AppKit
import AudioToolbox
import CoreAudio
import SwiftUI

// MARK: - Volume

@Observable
final class VolumeService {
    private(set) var volume: Float = 0.5
    private(set) var muted = false

    @ObservationIgnored private var listening: AudioObjectID = 0
    @ObservationIgnored private var block: AudioObjectPropertyListenerBlock?
    @ObservationIgnored private var deviceBlock: AudioObjectPropertyListenerBlock?

    private static var defaultDeviceAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    private var device: AudioObjectID {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = Self.defaultDeviceAddress
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    func setActive(_ on: Bool) {
        stopListening()
        if let deviceBlock {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress, .main, deviceBlock)
            self.deviceBlock = nil
        }
        guard on else { return }
        listen()
        // AirPods などに出力先が切り替わったら、新しい機器の音量を見張り直す
        let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.stopListening()
                self?.listen()
            }
        }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress, .main, b)
        deviceBlock = b
    }

    private func listen() {
        refresh()
        let dev = device
        let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        for sel in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var addr = address(sel)
            AudioObjectAddPropertyListenerBlock(dev, &addr, .main, b)
        }
        listening = dev
        block = b
    }

    private func stopListening() {
        guard let block, listening != 0 else { return }
        for sel in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var addr = address(sel)
            AudioObjectRemovePropertyListenerBlock(listening, &addr, .main, block)
        }
        self.block = nil
        listening = 0
    }

    func refresh() {
        let dev = device
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        if AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &v) == noErr { volume = v }
        var m = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        addr = address(kAudioDevicePropertyMute)
        if AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &m) == noErr { muted = m != 0 }
    }

    func set(_ value: Float) {
        var v = Float32(min(max(value, 0), 1))
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        volume = v
        if muted && v > 0 { setMuted(false) }
    }

    func toggleMute() { setMuted(!muted) }

    private func setMuted(_ on: Bool) {
        var m = UInt32(on ? 1 : 0)
        var addr = address(kAudioDevicePropertyMute)
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        muted = on
    }

    var symbol: String {
        if muted || volume == 0 { return "speaker.slash.fill" }
        return volume < 0.34 ? "speaker.wave.1.fill" : volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
}
