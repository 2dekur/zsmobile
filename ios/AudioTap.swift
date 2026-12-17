// Zsound iOS: Real-time MTAudioProcessingTap hook powering 6-band EQ, Bass Boost & Mono Audio with 0-CPU bypass.
import AVFoundation
import MediaToolbox
import os

struct AudioDSPConfig: Sendable {
    var eqEnabled: Bool = false
    var bandsDb: [Double] = [0, 0, 0, 0, 0, 0]
    var bassBoostDb: Double = 0
    var monoAudio: Bool = false
    var zsHiFiEnhancer: Bool = false
    var version: UInt64 = 0
}

private final class TapContext {
    let dsp: LiveAudioDSP
    var sampleRate: Double = 44100
    var cachedVersion: UInt64 = .max
    var coeffs: [BiquadCoeffs] = Array(repeating: .identity, count: 6)
    var preamp: Float = 1.0
    var stateL = BiquadChannelState()
    var stateR = BiquadChannelState()

    init(dsp: LiveAudioDSP) {
        self.dsp = dsp
    }
}

private func zsTapInit(
    tap: MTAudioProcessingTap,
    clientInfo: UnsafeMutableRawPointer?,
    tapStorageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>
) {
    if let clientInfo {
        _ = Unmanaged<TapContext>.fromOpaque(clientInfo).retain()
    }
    tapStorageOut.pointee = clientInfo
}

private func zsTapFinalize(tap: MTAudioProcessingTap) {
    let ptr = MTAudioProcessingTapGetStorage(tap)
    Unmanaged<TapContext>.fromOpaque(ptr).release()
}

private func zsTapPrepare(
    tap: MTAudioProcessingTap,
    maxFrames: CMItemCount,
    processingFormat: UnsafePointer<AudioStreamBasicDescription>
) {
    let ctx = Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    let sr = processingFormat.pointee.mSampleRate
    ctx.sampleRate = sr > 0 ? sr : 44100
    ctx.stateL.reset()
    ctx.stateR.reset()
    ctx.cachedVersion = .max
}

private func zsTapUnprepare(tap: MTAudioProcessingTap) {}

private func zsTapProcess(
    tap: MTAudioProcessingTap,
    numberFrames: CMItemCount,
    flags: MTAudioProcessingTapFlags,
    bufferListInOut: UnsafeMutablePointer<AudioBufferList>,
    numberFramesOut: UnsafeMutablePointer<CMItemCount>,
    flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>
) {
    let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut)
    guard status == noErr, numberFramesOut.pointee > 0 else { return }

    let ctx = Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    let cfg = ctx.dsp.snapshot()
    let activeEQ = cfg.eqEnabled || cfg.zsHiFiEnhancer
    if !activeEQ && !cfg.monoAudio {
        return
    }

    if cfg.version != ctx.cachedVersion {
        let baseBands = cfg.eqEnabled ? cfg.bandsDb : [0, 0, 0, 0, 0, 0]
        let hifiCurve: [Double] = cfg.zsHiFiEnhancer ? [0.8, 0.3, 0.0, 0.0, 0.6, 1.4] : [0, 0, 0, 0, 0, 0]
        let mergedBands = (0..<6).map { idx in
            (idx < baseBands.count ? baseBands[idx] : 0.0) + hifiCurve[idx]
        }
        let bass = cfg.eqEnabled ? cfg.bassBoostDb : 0.0
        ctx.coeffs = ZSEqualizerDSP.computeAll(bandsDb: mergedBands, bassBoostDb: bass, sampleRate: ctx.sampleRate)
        ctx.preamp = ZSEqualizerDSP.preampGain(bandsDb: mergedBands, bassBoostDb: bass)
        ctx.cachedVersion = cfg.version
    }

    let frames = Int(numberFramesOut.pointee)
    let buffers = UnsafeMutableAudioBufferListPointer(bufferListInOut)

    if buffers.count >= 2,
       let rawL = buffers[0].mData,
       let rawR = buffers[1].mData {
        let pL = rawL.assumingMemoryBound(to: Float.self)
        let pR = rawR.assumingMemoryBound(to: Float.self)
        ZSEqualizerDSP.processStereo(
            left: pL,
            right: pR,
            frameCount: frames,
            coeffs: ctx.coeffs,
            preamp: ctx.preamp,
            eqEnabled: activeEQ,
            mono: cfg.monoAudio,
            stateL: &ctx.stateL,
            stateR: &ctx.stateR
        )
    } else if buffers.count == 1, let raw = buffers[0].mData {
        let channels = Int(buffers[0].mNumberChannels)
        let ptr = raw.assumingMemoryBound(to: Float.self)
        if channels == 1 {
            ZSEqualizerDSP.processStereo(
                left: ptr,
                right: nil,
                frameCount: frames,
                coeffs: ctx.coeffs,
                preamp: ctx.preamp,
                eqEnabled: activeEQ,
                mono: false,
                stateL: &ctx.stateL,
                stateR: &ctx.stateR
            )
        } else if channels == 2 {
            // Interleaved stereo zero-allocation processing
            for i in 0..<frames {
                let idx = i * 2
                var l = ptr[idx]
                var r = ptr[idx + 1]
                if cfg.monoAudio {
                    let m = 0.5 * (l + r)
                    l = m
                    r = m
                }
                if activeEQ {
                    l = ctx.stateL.process(l * ctx.preamp, coeffs: ctx.coeffs)
                    r = ctx.stateR.process(r * ctx.preamp, coeffs: ctx.coeffs)
                }
                ptr[idx] = l
                ptr[idx + 1] = r
            }
        }
    }
}

final class LiveAudioDSP: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: AudioDSPConfig())

    func update(eqEnabled: Bool, bandsDb: [Double], bassBoostDb: Double, monoAudio: Bool) {
        lock.withLock { cfg in
            cfg.eqEnabled = eqEnabled
            cfg.bandsDb = bandsDb
            cfg.bassBoostDb = bassBoostDb
            cfg.monoAudio = monoAudio
            cfg.version &+= 1
        }
    }

    func updateHiFiEnhancer(_ enabled: Bool) {
        lock.withLock { cfg in
            guard cfg.zsHiFiEnhancer != enabled else { return }
            cfg.zsHiFiEnhancer = enabled
            cfg.version &+= 1
        }
    }

    func snapshot() -> AudioDSPConfig {
        lock.withLock { $0 }
    }

    @MainActor
    func attach(to item: AVPlayerItem, asset: AVURLAsset) async {
        guard let track = (try? await asset.loadTracks(withMediaType: .audio))?.first else { return }
        let context = TapContext(dsp: self)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passUnretained(context).toOpaque(),
            init: zsTapInit,
            finalize: zsTapFinalize,
            prepare: zsTapPrepare,
            unprepare: zsTapUnprepare,
            process: zsTapProcess
        )
        #if compiler(>=6.2)
        var tapOut: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tapOut)
        _ = context
        guard status == noErr, let tap = tapOut else {
            return
        }
        #else
        var tapOut: Unmanaged<MTAudioProcessingTap>?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tapOut)
        _ = context
        guard status == noErr, let tap = tapOut?.takeRetainedValue() else {
            return
        }
        #endif
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
    }
}
