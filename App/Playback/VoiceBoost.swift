import AVFoundation
import MediaToolbox

/// Makes quiet speech louder. It raises the level and rounds off the peaks, so loud parts do not crackle.
enum VoiceBoost {
    /// Read by the audio thread on every buffer, so switching it works at once.
    nonisolated(unsafe) static var gain: Float = 1
    static let boosted: Float = 2.4

    static func shape(_ sample: Float, gain: Float) -> Float {
        let loud = sample * gain
        let level = abs(loud)
        guard level > 0.7 else { return loud }
        let rounded = 0.7 + 0.29 * tanhf((level - 0.7) / 0.29)
        return loud < 0 ? -rounded : rounded
    }

    static func mix(for track: AVAssetTrack) -> AVAudioMix? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: nil,
            init: nil, finalize: nil, prepare: nil, unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                let gain = VoiceBoost.gain
                guard gain != 1 else { return }
                for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                    guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    for index in 0..<Int(buffer.mDataByteSize) / MemoryLayout<Float>.size {
                        samples[index] = VoiceBoost.shape(samples[index], gain: gain)
                    }
                }
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr,
              let tap else { return nil }
        let input = AVMutableAudioMixInputParameters(track: track)
        input.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [input]
        return mix
    }
}
