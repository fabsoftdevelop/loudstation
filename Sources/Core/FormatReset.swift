import CoreAudio
import Foundation

// A gentler first repair than switching the screen off: change the display audio stream's
// physical format to another bit depth (or, failing that, another sample rate) and back. Reported
// to restore sound on a Dell U4021QW by n0tevii's fork (2026-11-22); not yet confirmed on the
// monitors in docs/discoveries. See docs/decisions/0009-format-reset-before-cycling.md.

// The format to switch to for a moment, from the stream's available physical formats: the same
// kind of linear PCM and channel count at the current sample rate with another bit depth, else
// the same bit depth at another sample rate. Nil when the stream offers nothing else.
func alternateFormat(for original: AudioStreamBasicDescription,
                     among available: [AudioStreamRangedDescription]) -> AudioStreamBasicDescription? {
    guard original.mFormatID == kAudioFormatLinearPCM else { return nil }
    let candidates = available.filter {
        $0.mFormat.mFormatID == kAudioFormatLinearPCM && $0.mFormat.mChannelsPerFrame == original.mChannelsPerFrame
    }
    func covers(_ range: AudioValueRange, _ rate: Float64) -> Bool {
        rate >= range.mMinimum && rate <= range.mMaximum
    }
    // Another bit depth at the same rate changes the least: the clock stays as it was.
    for ranged in candidates where ranged.mFormat.mBitsPerChannel != original.mBitsPerChannel
        && [16, 24, 32].contains(ranged.mFormat.mBitsPerChannel) && covers(ranged.mSampleRateRange, original.mSampleRate) {
        var format = ranged.mFormat
        format.mSampleRate = original.mSampleRate
        return format
    }
    // Otherwise the same bit depth at another common rate.
    for rate in [48_000.0, 44_100.0, 96_000.0, 32_000.0] where rate != original.mSampleRate {
        for ranged in candidates where sameLayout(ranged.mFormat, original) && covers(ranged.mSampleRateRange, rate) {
            var format = ranged.mFormat
            format.mSampleRate = rate
            return format
        }
    }
    return nil
}

private func sameLayout(_ a: AudioStreamBasicDescription, _ b: AudioStreamBasicDescription) -> Bool {
    a.mFormatID == b.mFormatID && a.mFormatFlags == b.mFormatFlags && a.mBytesPerPacket == b.mBytesPerPacket
        && a.mFramesPerPacket == b.mFramesPerPacket && a.mBytesPerFrame == b.mBytesPerFrame
        && a.mChannelsPerFrame == b.mChannelsPerFrame && a.mBitsPerChannel == b.mBitsPerChannel
}

func sameFormat(_ a: AudioStreamBasicDescription, _ b: AudioStreamBasicDescription) -> Bool {
    a.mSampleRate == b.mSampleRate && sameLayout(a, b)
}

func describeFormat(_ format: AudioStreamBasicDescription) -> String {
    "\(Int(format.mSampleRate)) Hz, \(format.mBitsPerChannel) bit, \(format.mChannelsPerFrame) ch"
}

private let physicalFormatAddress = address(kAudioStreamPropertyPhysicalFormat)

private func physicalFormat(_ stream: AudioStreamID) -> AudioStreamBasicDescription? {
    var addr = physicalFormatAddress
    var format = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    return AudioObjectGetPropertyData(stream, &addr, 0, nil, &size, &format) == noErr ? format : nil
}

// Sets the format and waits up to 3 s for the stream to report it.
private func setPhysicalFormat(_ stream: AudioStreamID, _ wanted: AudioStreamBasicDescription) -> Bool {
    var addr = physicalFormatAddress
    var format = wanted
    let status = AudioObjectSetPropertyData(stream, &addr, 0, nil, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &format)
    guard status == noErr else {
        say("Setting the audio format to \(describeFormat(wanted)) failed: OSStatus \(status).", echo: false)
        return false
    }
    for _ in 0..<30 {
        Thread.sleep(forTimeInterval: 0.1)
        if let now = physicalFormat(stream), sameFormat(now, wanted) { return true }
    }
    say("The audio format did not become \(describeFormat(wanted)) within 3s.", echo: false)
    return false
}

private func outputStreams(_ dev: AudioObjectID) -> [AudioStreamID] {
    var addr = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(dev, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
    var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
    guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &streams) == noErr else { return [] }
    return Array(streams.prefix(Int(size) / MemoryLayout<AudioStreamID>.size))
}

private func availableFormats(_ stream: AudioStreamID) -> [AudioStreamRangedDescription] {
    var addr = address(kAudioStreamPropertyAvailablePhysicalFormats)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(stream, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
    var formats = [AudioStreamRangedDescription](repeating: AudioStreamRangedDescription(),
                                                 count: Int(size) / MemoryLayout<AudioStreamRangedDescription>.size)
    guard AudioObjectGetPropertyData(stream, &addr, 0, nil, &size, &formats) == noErr else { return [] }
    return Array(formats.prefix(Int(size) / MemoryLayout<AudioStreamRangedDescription>.size))
}

// Switches `dev`'s output stream to another format for a moment and back. True only when both
// changes took and the original format is back. The original is always restored, even after a
// failed first change; nothing is switched off, so the screen stays on throughout. Runs under the
// cycle lock, so it never overlaps a cycle or another reset.
func resetAudioFormat(_ dev: AudioObjectID, hold: Double = 0.7) -> Bool {
    let devName = name(of: dev)
    let streams = outputStreams(dev)
    guard streams.count == 1, let stream = streams.first else {
        say("Not resetting the audio format of '\(devName)': it has \(streams.count) output streams, not one.", echo: false)
        return false
    }
    guard let original = physicalFormat(stream) else {
        say("Not resetting the audio format of '\(devName)': cannot read its format.", echo: false)
        return false
    }
    var addr = physicalFormatAddress
    var settable: DarwinBoolean = false
    guard AudioObjectIsPropertySettable(stream, &addr, &settable) == noErr, settable.boolValue else {
        say("Not resetting the audio format of '\(devName)': its format cannot be changed.", echo: false)
        return false
    }
    guard let alternate = alternateFormat(for: original, among: availableFormats(stream)) else {
        say("Not resetting the audio format of '\(devName)': it offers no other format (\(describeFormat(original))).", echo: false)
        return false
    }
    return withCycleLock {
        say("Resetting the audio format of '\(devName)': \(describeFormat(original)) -> \(describeFormat(alternate)) -> back.")
        // As with a cycle, an interrupt must not leave the display on the other format.
        shieldedSignals.forEach { signal($0, SIG_IGN) }
        defer { shieldedSignals.forEach { signal($0, SIG_DFL) } }
        let changed = setPhysicalFormat(stream, alternate)
        if changed { Thread.sleep(forTimeInterval: hold) }
        guard setPhysicalFormat(stream, original) else {
            say("WARNING: could not put the audio format of '\(devName)' back to \(describeFormat(original)); set it in Audio MIDI Setup.")
            return false
        }
        return changed
    }
}
