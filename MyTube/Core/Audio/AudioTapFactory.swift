import AVFoundation
import MediaToolbox

/// Crea un MTAudioProcessingTap que pasa el audio de AVPlayer por el BiquadEqualizer.
/// Funciona con streams progresivos (MP3/AAC de Icecast/Shoutcast). Los streams HLS no exponen
/// pistas de audio al tap: en ese caso la radio suena sin ecualizador.
enum AudioTapFactory {
    static func makeTap(equalizer: BiquadEqualizer) -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: UnsafeMutableRawPointer(Unmanaged.passRetained(equalizer).toOpaque()),
            init: tapInit,
            finalize: tapFinalize,
            prepare: tapPrepare,
            unprepare: tapUnprepare,
            process: tapProcess
        )
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                                kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        return status == noErr ? tap : nil
    }
}

private func equalizer(from tap: MTAudioProcessingTap) -> BiquadEqualizer {
    Unmanaged<BiquadEqualizer>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
}

private let tapInit: MTAudioProcessingTapInitCallback = { _, clientInfo, tapStorageOut in
    tapStorageOut.pointee = clientInfo
}

private let tapFinalize: MTAudioProcessingTapFinalizeCallback = { tap in
    Unmanaged<BiquadEqualizer>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
}

private let tapPrepare: MTAudioProcessingTapPrepareCallback = { tap, _, format in
    let asbd = format.pointee
    equalizer(from: tap).prepare(
        sampleRate: asbd.mSampleRate,
        channels: Int(asbd.mChannelsPerFrame),
        isFloat: asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0,
        isNonInterleaved: asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
    )
}

private let tapUnprepare: MTAudioProcessingTapUnprepareCallback = { _ in }

private let tapProcess: MTAudioProcessingTapProcessCallback = { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
    let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut)
    guard status == noErr else { return }
    equalizer(from: tap).process(bufferList: bufferListInOut, frames: Int(numberFramesOut.pointee))
}
