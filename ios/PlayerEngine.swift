// Zsound iOS: playback engine with AVPlayer, network-adaptive quality, lock-screen controls, prefetch, radio & sleep timer.
import AVFoundation
import Combine
import MediaPlayer
import Network
import UIKit

private struct SavedSession: Codable {
    let queue: [Track]
    let index: Int
    let time: Double
    let source: PlaySource?

    init(queue: [Track], index: Int, time: Double, source: PlaySource?) {
        self.queue = queue
        self.index = index
        self.time = time
        self.source = source
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        queue = try c.decodeIfPresent([Track].self, forKey: .queue) ?? []
        index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 0
        time = try c.decodeIfPresent(Double.self, forKey: .time) ?? 0
        source = try c.decodeIfPresent(PlaySource.self, forKey: .source)
    }
}

struct AudioOutputDevice: Equatable, Sendable {
    let name: String
    let symbolName: String
    let isExternal: Bool
    let isWiredHiRes: Bool

    static func detectCurrent() -> AudioOutputDevice {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        guard let out = outputs.first else {
            return AudioOutputDevice(name: "Haut-parleur iPhone", symbolName: "iphone", isExternal: false, isWiredHiRes: false)
        }
        let rawName = out.portName.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = rawName.lowercased()
        switch out.portType {
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
            let symbol: String
            if low.contains("airpods max") {
                symbol = "airpodsmax"
            } else if low.contains("airpods pro") {
                symbol = "airpodspro"
            } else if low.contains("airpods") {
                symbol = "airpods"
            } else if low.contains("beats") || low.contains("casque") || low.contains("headphone")
                        || low.contains("sony") || low.contains("bose") || low.contains("wh-") || low.contains("qc") {
                symbol = "headphones"
            } else {
                symbol = "hifispeaker.fill"
            }
            return AudioOutputDevice(name: rawName.isEmpty ? "Bluetooth" : rawName, symbolName: symbol, isExternal: true, isWiredHiRes: false)
        case .airPlay:
            return AudioOutputDevice(name: rawName.isEmpty ? "AirPlay" : rawName, symbolName: "airplayaudio", isExternal: true, isWiredHiRes: false)
        case .carAudio:
            return AudioOutputDevice(name: rawName.isEmpty ? "CarPlay" : rawName, symbolName: "car.fill", isExternal: true, isWiredHiRes: false)
        case .usbAudio:
            return AudioOutputDevice(name: rawName.isEmpty ? "DAC USB" : rawName, symbolName: "cable.connector", isExternal: true, isWiredHiRes: true)
        case .headphones, .headsetMic, .lineOut:
            return AudioOutputDevice(name: rawName.isEmpty ? "Casque filaire" : rawName, symbolName: "headphones", isExternal: true, isWiredHiRes: true)
        default:
            return AudioOutputDevice(name: "Haut-parleur iPhone", symbolName: "iphone", isExternal: false, isWiredHiRes: false)
        }
    }
}

@MainActor
final class PlaybackClock: ObservableObject {
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
}

@MainActor
final class PlayerEngine: ObservableObject {
    let clock = PlaybackClock()

    @Published var queue: [Track] = []
    @Published var index: Int = -1
    @Published var current: Track?
    @Published var source: PlaySource?
    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = false
    @Published var isBuffering: Bool = false
    @Published var trackChangeDirection: Int = 1
    @Published var isBuildingMix: Bool = false

    var currentTime: Double {
        get { clock.currentTime }
        set { clock.currentTime = newValue }
    }
    var duration: Double {
        get { clock.duration }
        set { clock.duration = newValue }
    }
    @Published var shuffle: Bool {
        didSet { UserDefaults.standard.set(shuffle, forKey: "zs.shuffle") }
    }
    @Published var repeatMode: RepeatMode {
        didSet { UserDefaults.standard.set(repeatMode.rawValue, forKey: "zs.repeat") }
    }
    @Published var streamMeta: StreamMeta?
    @Published var toastMessage: String?
    @Published var sleepTimerEnd: Date?
    @Published var sleepAtEndOfTrack: Bool = false
    @Published var sleepRemainingText: String?

    @Published private(set) var isCellular: Bool = false
    @Published private(set) var isConstrained: Bool = false
    @Published private(set) var networkLabel: String = "Wi-Fi"
    @Published private(set) var outputDevice: AudioOutputDevice = AudioOutputDevice.detectCurrent()

    let dsp = LiveAudioDSP()

    private let library: LibraryStore
    private let offline: OfflineStore
    private var activePlayer = AVPlayer()
    private var standbyPlayer = AVPlayer()
    private var previousPlayer = AVPlayer()
    private let monitor = NWPathMonitor()
    private var originalOrder: [Track]?
    private var streamCache: [String: ResolvedStream] = [:]
    private var inflightResolves: [String: Task<ResolvedStream, Error>] = [:]
    private var prewarmedIds = Set<String>()
    private var prefetchedId: String?
    private var radioSeededId: String?
    private var radioLoading = false
    private var statusWatch: AnyCancellable?
    private var standbyStatusWatch: AnyCancellable?
    private var previousStatusWatch: AnyCancellable?
    private var timeObserver: Any?
    private var toastTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var standbyLoadTask: Task<Void, Never>?
    private var previousLoadTask: Task<Void, Never>?
    private var fallbackTask: Task<Void, Never>?
    private var diskCacheScheduleTask: Task<Void, Never>?
    private var mixBuildTask: Task<[Track], Never>?
    private var sleepTimer: Timer?
    private var crossfadeTimer: Timer?
    private var crossfadeStart: Date?
    private var crossfadeDuration: Double = 0
    private var outgoingStartVolume: Float = 1.0
    private var isCrossfading = false
    private var activeLoudnessDb: Double?
    private var outgoingLoudnessDb: Double?
    private var activeAuthoritativeDuration: Double?
    private var standbyTrack: Track?
    private var standbyIndex: Int?
    private var standbyStreamMeta: StreamMeta?
    private var standbyLoudnessDb: Double?
    private var standbyAuthoritativeDuration: Double?
    private var previousTrack: Track?
    private var previousIndex: Int?
    private var previousStreamMeta: StreamMeta?
    private var previousLoudnessDb: Double?
    private var previousAuthoritativeDuration: Double?
    private var lastSecondCounted: Int = -1
    private var listenedTrack: Track?
    private var listenedSeconds: Int = 0
    private var resumeAtOnFirstPlay: Double = 0
    private var currentArtworkImage: UIImage?
    private var loadedTrackId: String?
    private var rateLimitedUntil: Date?
    private var session = SessionContext()

    init(library: LibraryStore, offline: OfflineStore) {
        self.library = library
        self.offline = offline
        self.shuffle = UserDefaults.standard.bool(forKey: "zs.shuffle")
        let repRaw = UserDefaults.standard.string(forKey: "zs.repeat") ?? RepeatMode.off.rawValue
        self.repeatMode = RepeatMode(rawValue: repRaw) ?? .off

        configureAudioSession()
        configureRemoteCommands()
        configureObservers()
        startNetworkMonitor()
        restoreSession()
        activePlayer.automaticallyWaitsToMinimizeStalling = false
        standbyPlayer.automaticallyWaitsToMinimizeStalling = false
        previousPlayer.automaticallyWaitsToMinimizeStalling = false
        syncDSP()
        refreshAudioOutputRoute()
    }

    private var effectiveCrossfadeSeconds: Double {
        library.crossfadeSeconds
    }

    func onCrossfadeSettingChanged() {
        if library.crossfadeSeconds > 0, isPlaying, repeatMode != .one {
            if let nextIdx = nextCrossfadeIndex(), standbyIndex != nextIdx {
                prepareStandbyDeck(for: nextIdx)
            }
        } else if library.crossfadeSeconds <= 0, isCrossfading {
            finishCrossfade()
        }
    }

    deinit {
        if let obs = timeObserver {
            activePlayer.removeTimeObserver(obs)
        }
        crossfadeTimer?.invalidate()
        fallbackTask?.cancel()
        diskCacheScheduleTask?.cancel()
        previousLoadTask?.cancel()
        monitor.cancel()
    }

    func syncDSP() {
        dsp.update(
            eqEnabled: library.eqEnabled,
            bandsDb: library.eqBands,
            bassBoostDb: library.bassBoostDb,
            monoAudio: library.monoAudio
        )
        // Zéro coloration DSP forcée : le bypass audio reste bit-transparent par défaut
        dsp.updateHiFiEnhancer(false)
    }

    func applyPlaybackSpeed() {
        if isPlaying {
            activePlayer.rate = Float(library.playbackSpeed)
        }
        updateLockScreen()
    }

    // MARK: - Setup

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        let route = AudioOutputDevice.detectCurrent()
        outputDevice = route
        try? session.setPreferredSampleRate(route.isWiredHiRes ? 96000 : 48000)
        try? session.setPreferredIOBufferDuration(0.005)
    }

    func refreshAudioOutputRoute() {
        let route = AudioOutputDevice.detectCurrent()
        if route != outputDevice {
            outputDevice = route
        }
        try? AVAudioSession.sharedInstance().setPreferredSampleRate(route.isWiredHiRes ? 96000 : 48000)
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
        center.seekBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.setPlaying(true) }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.setPlaying(false) }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            let pos = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime ?? 0
            Task { @MainActor in self?.seek(to: pos) }
            return .success
        }
    }

    private func configureObservers() {
        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, item === self.activePlayer.currentItem else { return }
                self.handleTrackEnded()
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            Task { @MainActor in
                self?.refreshAudioOutputRoute()
                if reasonRaw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    self?.setPlaying(false)
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 0
            if typeRaw == AVAudioSession.InterruptionType.began.rawValue {
                Task { @MainActor in self?.setPlaying(false) }
            } else if typeRaw == AVAudioSession.InterruptionType.ended.rawValue {
                let optRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                if AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume) {
                    Task { @MainActor in self?.setPlaying(true) }
                }
            }
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = activePlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in self?.tickTime(time.seconds) }
        }

        for note in [
            UIApplication.willResignActiveNotification,
            UIApplication.didEnterBackgroundNotification,
        ] {
            NotificationCenter.default.addObserver(forName: note, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.saveSession() }
            }
        }

        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            ImageLoader.memoryCache.removeAllObjects()
            DominantColorCache.clear()
            Task { @MainActor in
                self?.clearPreviousDeck()
                self?.prewarmedIds.removeAll()
                self?.streamCache.removeAll()
            }
            Task { await ZsoundAudioDiskCache.shared.trimForMemoryPressure() }
        }
    }

    private func startNetworkMonitor() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                self.isCellular = path.usesInterfaceType(.cellular) && !path.usesInterfaceType(.wifi)
                self.isConstrained = path.isConstrained || path.isExpensive
                if path.status != .satisfied {
                    self.networkLabel = "Hors ligne"
                } else if path.usesInterfaceType(.wifi) {
                    self.networkLabel = "Wi-Fi"
                } else if path.usesInterfaceType(.cellular) {
                    self.networkLabel = "Cellulaire"
                } else {
                    self.networkLabel = "Réseau"
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "app.zsound.net"))
    }

    // MARK: - Playback API

    func playList(_ tracks: [Track], startAt: Int = 0, source: PlaySource? = nil, shuffle overrideShuffle: Bool? = nil) {
        guard !tracks.isEmpty else { return }
        Haptics.light()
        cancelCrossfade()
        mixBuildTask?.cancel()
        mixBuildTask = nil
        isBuildingMix = false
        self.source = source
        if let overrideShuffle { self.shuffle = overrideShuffle }
        let safeIndex = tracks.indices.contains(startAt) ? startAt : 0

        if shuffle {
            originalOrder = tracks
            let chosen = tracks[safeIndex]
            let rest = tracks.enumerated().filter { $0.offset != safeIndex }.map { $0.element }.shuffled()
            queue = [chosen] + rest
            playAt(0)
            if library.smartShuffle {
                applySmartShuffle(seed: chosen)
            }
        } else {
            originalOrder = nil
            queue = tracks
            playAt(safeIndex)
        }
    }

    /// Plays `seed` immediately, then builds a full 30-track ZS Algorithm mix around it in the background.
    func playMix(from seed: Track, title: String? = nil) {
        Haptics.light()
        cancelCrossfade()
        mixBuildTask?.cancel()
        self.source = PlaySource(title: title ?? "Mix \(seed.title)", kind: .radio, id: seed.id)
        self.shuffle = false
        self.originalOrder = nil
        if library.offlineMode {
            isBuildingMix = false
            let localOthers = offline.tracks.filter { $0.id != seed.id && !library.isDisliked($0.id) }
            let ranked = ZSAlgorithm.rerankRemainingQueue(localOthers, profile: library.listenerProfile(session: session))
            self.queue = [seed] + ranked.prefix(29)
            playAt(0)
            return
        }
        isBuildingMix = true
        self.queue = [seed]
        playAt(0)
        mixBuildTask = Task { [weak self] in
            guard let self else { return [] }
            defer { self.isBuildingMix = false }
            let profile = library.listenerProfile(session: session)
            let mix = await YouTube.buildMix(
                seed: seed,
                profile: profile,
                recommendationState: library.recommendationState,
                liked: library.likes,
                recent: library.recents,
                mode: library.algoMode,
                limit: 30
            )
            guard !Task.isCancelled, current?.id == seed.id, !mix.isEmpty else { return [] }
            let existing = Set(queue.map(\.id))
            let added = mix.filter { !existing.contains($0.id) }
            if !added.isEmpty {
                queue.append(contentsOf: added)
                triggerProactivePreload()
            }
            return added
        }
    }

    func playAt(_ i: Int, autoplay: Bool = true, resumeAt: Double = 0, direction: Int = 1) {
        guard queue.indices.contains(i) else { return }
        cancelCrossfade()
        clearPreviousDeck()
        loadTask?.cancel()
        loadTask = nil
        fallbackTask?.cancel()
        fallbackTask = nil
        diskCacheScheduleTask?.cancel()
        diskCacheScheduleTask = nil
        commitListen()
        trackChangeDirection = direction
        index = i
        let track = queue[i]
        current = track
        listenedTrack = track
        listenedSeconds = 0
        currentTime = resumeAt
        duration = Double(track.seconds)
        activeAuthoritativeDuration = track.seconds > 0 ? Double(track.seconds) : nil
        lastSecondCounted = -1
        resumeAtOnFirstPlay = 0
        currentArtworkImage = nil
        activeLoudnessDb = nil
        session.playedIds.insert(track.id)
        let pa = ZSAlgorithm.primaryArtist(track)
        if !pa.isEmpty {
            session.seedArtists = ([pa] + session.seedArtists.filter { $0 != pa }).prefix(4).map { $0 }
        }

        activePlayer.pause()
        activePlayer.replaceCurrentItem(with: nil)
        loadedTrackId = nil
        // 0 ms optimistic visual feedback so Play/Pause and controls never flash during resolution
        isPlaying = autoplay
        isLoading = autoplay
        isBuffering = autoplay
        streamMeta = nil
        updateLockScreen()

        if !autoplay {
            saveSession()
            return
        }

        library.recordTrackPlay(track)
        saveSession()
        if !isBuildingMix {
            topUpRadioIfNeeded()
        }

        loadTask = Task { [weak self] in
            await self?.loadAndPlay(track: track, resumeAt: resumeAt, isRetry: false)
        }
    }

    private func preloadAssetKeys(_ asset: AVURLAsset) async {
        _ = try? await asset.load(.isPlayable, .duration, .tracks)
    }

    private func loadAndPlay(track: Track, resumeAt: Double, isRetry: Bool = false) async {
        let bgTask = UIApplication.shared.beginBackgroundTask(withName: "ZsoundResolve")
        defer { UIApplication.shared.endBackgroundTask(bgTask) }

        do {
            // 1. Offline-first: play verified local file immediately (0 data, instant start)
            if let localURL = offline.localAudioURL(for: track.id),
               let attrs = try? FileManager.default.attributesOfItem(atPath: localURL.path),
               (attrs[.size] as? Int64 ?? 0) > 1024 {
                let entry = offline.entry(for: track.id)
                let quality = entry.flatMap { AudioQuality(rawValue: $0.qualityRaw) } ?? library.downloadQuality
                await playLocalFile(
                    track: track,
                    localURL: localURL,
                    resumeAt: resumeAt,
                    quality: quality,
                    codec: entry?.codec ?? "AAC",
                    kbps: entry?.kbps ?? 256,
                    sampleRate: entry?.sampleRate ?? 44100,
                    bitDepth: entry?.bitDepth,
                    networkLabel: "Hors-ligne"
                )
                return
            }

            // 2. Local LRU audio disk cache: 0 ms instant replay with zero network
            if let diskHit = await ZsoundAudioDiskCache.shared.cachedFile(for: track.id) {
                let entry = diskHit.entry
                let quality = AudioQuality(rawValue: entry.qualityRaw) ?? .zs
                await playLocalFile(
                    track: track,
                    localURL: diskHit.url,
                    resumeAt: resumeAt,
                    quality: quality,
                    codec: entry.codec,
                    kbps: entry.kbps,
                    sampleRate: entry.sampleRate,
                    bitDepth: entry.bitDepth,
                    networkLabel: "Cache local"
                )
                return
            }

            if library.offlineMode {
                isLoading = false
                isBuffering = false
                isPlaying = false
                showToast("Mode hors-ligne actif · Titre non téléchargé")
                updateLockScreen()
                return
            }

            let resolved = try await resolveCached(for: track)
            guard !Task.isCancelled, current?.id == track.id else { return }

            let requested: AudioQuality = (isCellular && library.dataSaver)
                ? .low
                : (isCellular ? library.cellularQuality : library.wifiQuality)
            guard let (format, effective) = YouTube.pickFormat(
                from: resolved,
                quality: requested,
                isCellular: isCellular,
                isConstrained: isConstrained
            ) else {
                throw Failure("Aucun flux audio disponible")
            }

            try AVAudioSession.sharedInstance().setActive(true)
            refreshAudioOutputRoute()
            guard !Task.isCancelled, current?.id == track.id else { return }
            let ua = format.userAgent.isEmpty ? ZsoundAudioExtractor.iosMusicUserAgent : format.userAgent
            let asset = AVURLAsset(url: format.url, options: [AVURLAssetHTTPUserAgentKey: ua])
            let item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = 10.0
            item.audioTimePitchAlgorithm = .timeDomain
            syncDSP()
            if !format.isHLS {
                Task { [weak self] in
                    await self?.dsp.attach(to: item, asset: asset)
                }
            }

            let streamDur = format.durationSeconds ?? resolved.durationSeconds
            let initialTrackSecs = upgradedStudioIds.contains(track.id) ? 0 : track.seconds
            let initialAuthDur = resolveDuration(trackSeconds: initialTrackSecs, streamDuration: streamDur, assetDuration: nil)
            activeAuthoritativeDuration = initialAuthDur > 0 ? initialAuthDur : nil
            if initialAuthDur > 0 {
                duration = initialAuthDur
            }

            attachActiveStatusWatch(
                to: item,
                asset: asset,
                track: track,
                resumeAt: resumeAt,
                streamDur: streamDur,
                isHLS: format.isHLS,
                isRetry: isRetry
            )

            activeLoudnessDb = resolved.loudnessDb
            loadedTrackId = track.id
            rateLimitedUntil = nil
            activePlayer.replaceCurrentItem(with: item)
            streamMeta = StreamMeta(
                requestedQuality: requested,
                effectiveQuality: effective,
                codec: format.codec,
                kbps: format.kbps,
                sampleRate: format.sampleRate,
                itag: format.itag,
                loudnessDb: resolved.loudnessDb,
                networkLabel: networkLabel,
                bitDepth: format.bitDepth
            )
            applyLoudnessNormalization(resolved.loudnessDb)
            dsp.updateHiFiEnhancer(false)
            setPlaying(true)
            fetchLockScreenArtwork(for: track)

            // Weak-network fast fallback (> 850 ms stall on high-bitrate stream)
            fallbackTask?.cancel()
            if format.kbps > 150,
               let fallbackFmt = ZsoundAudioExtractor.pickFastFallbackFormat(from: resolved, excluding: format.itag) {
                fallbackTask = Task { [weak self, weak item] in
                    try? await Task.sleep(nanoseconds: 850_000_000)
                    guard !Task.isCancelled, let self, let item else { return }
                    guard self.current?.id == track.id,
                          self.activePlayer.currentItem === item,
                          item.status != .readyToPlay,
                          self.activePlayer.timeControlStatus != .playing,
                          self.isPlaying
                    else { return }
                    self.switchToFallbackFormat(
                        track: track,
                        resolved: resolved,
                        format: fallbackFmt,
                        requested: requested,
                        resumeAt: max(resumeAt, self.currentTime),
                        preferredDiskFormat: format
                    )
                }
            }

            // Progressive background disk cache after 2.5 s of active playback
            diskCacheScheduleTask?.cancel()
            if !format.isHLS && !(isCellular && library.dataSaver) {
                diskCacheScheduleTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    guard !Task.isCancelled, let self, self.current?.id == track.id, self.isPlaying else { return }
                    await ZsoundAudioDiskCache.shared.cacheInBackground(trackId: track.id, format: format, quality: effective)
                }
            }
        } catch {
            guard current?.id == track.id else { return }
            isLoading = false
            isBuffering = false
            isPlaying = false
            let msg = error.localizedDescription
            if msg.localizedCaseInsensitiveContains("anti-bot") || msg.localizedCaseInsensitiveContains("Connectez-vous") {
                rateLimitedUntil = Date().addingTimeInterval(30)
            }
            showToast(msg)
            updateLockScreen()
        }
    }

    private func playLocalFile(
        track: Track,
        localURL: URL,
        resumeAt: Double,
        quality: AudioQuality,
        codec: String,
        kbps: Int,
        sampleRate: Int,
        bitDepth: Int?,
        networkLabel: String
    ) async {
        try? AVAudioSession.sharedInstance().setActive(true)
        refreshAudioOutputRoute()
        guard !Task.isCancelled, current?.id == track.id else { return }

        let asset = AVURLAsset(url: localURL)
        await preloadAssetKeys(asset)
        guard !Task.isCancelled, current?.id == track.id else { return }

        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 10.0
        item.audioTimePitchAlgorithm = .timeDomain
        syncDSP()
        Task { [weak self] in
            await self?.dsp.attach(to: item, asset: asset)
        }

        let initialDur = resolveDuration(trackSeconds: track.seconds, streamDuration: nil, assetDuration: nil)
        activeAuthoritativeDuration = initialDur > 0 ? initialDur : nil
        if initialDur > 0 {
            duration = initialDur
        }

        attachActiveStatusWatch(
            to: item,
            asset: asset,
            track: track,
            resumeAt: resumeAt,
            streamDur: nil,
            isHLS: false,
            isRetry: true
        )

        activeLoudnessDb = nil
        applyLoudnessNormalization(nil)
        loadedTrackId = track.id
        rateLimitedUntil = nil
        activePlayer.replaceCurrentItem(with: item)
        streamMeta = StreamMeta(
            requestedQuality: quality,
            effectiveQuality: quality,
            codec: codec,
            kbps: kbps,
            sampleRate: sampleRate,
            itag: 0,
            loudnessDb: nil,
            networkLabel: networkLabel,
            bitDepth: bitDepth
        )
        dsp.updateHiFiEnhancer(false)
        setPlaying(true)
        fetchLockScreenArtwork(for: track)
    }

    private func switchToFallbackFormat(
        track: Track,
        resolved: ResolvedStream,
        format: AudioFormat,
        requested: AudioQuality,
        resumeAt: Double,
        preferredDiskFormat: AudioFormat
    ) {
        let ua = format.userAgent.isEmpty ? ZsoundAudioExtractor.iosMusicUserAgent : format.userAgent
        let asset = AVURLAsset(url: format.url, options: [AVURLAssetHTTPUserAgentKey: ua])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 10.0
        item.audioTimePitchAlgorithm = .timeDomain
        syncDSP()
        Task { [weak self] in
            await self?.dsp.attach(to: item, asset: asset)
        }
        let streamDur = format.durationSeconds ?? resolved.durationSeconds
        attachActiveStatusWatch(
            to: item,
            asset: asset,
            track: track,
            resumeAt: resumeAt,
            streamDur: streamDur,
            isHLS: false,
            isRetry: false
        )
        activePlayer.replaceCurrentItem(with: item)
        streamMeta = StreamMeta(
            requestedQuality: requested,
            effectiveQuality: .normal,
            codec: format.codec,
            kbps: format.kbps,
            sampleRate: format.sampleRate,
            itag: format.itag,
            loudnessDb: resolved.loudnessDb,
            networkLabel: "\(networkLabel) · Rapide",
            bitDepth: format.bitDepth
        )
        activePlayer.playImmediately(atRate: Float(library.playbackSpeed))
        if !(isCellular && library.dataSaver) && !preferredDiskFormat.isHLS {
            Task {
                await ZsoundAudioDiskCache.shared.cacheInBackground(trackId: track.id, format: preferredDiskFormat, quality: .zs)
            }
        }
    }

    private func attachActiveStatusWatch(
        to item: AVPlayerItem,
        asset: AVURLAsset,
        track: Track,
        resumeAt: Double,
        streamDur: Double?,
        isHLS: Bool,
        isRetry: Bool
    ) {
        statusWatch = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                guard let self, self.current?.id == track.id else { return }
                if status == .readyToPlay {
                    self.fallbackTask?.cancel()
                    self.fallbackTask = nil
                    self.isLoading = false
                    self.isBuffering = false
                    if !isHLS, let item, item.audioMix == nil {
                        self.syncDSP()
                        Task { [weak self] in
                            await self?.dsp.attach(to: item, asset: asset)
                        }
                    }
                    if resumeAt > 1 {
                        self.seek(to: resumeAt)
                    }
                    self.updateLockScreen()
                    self.triggerProactivePreload()
                    Task { [weak self, weak item] in
                        guard let self, let item else { return }
                        let rawTime = try? await item.asset.load(.duration)
                        let assetSecs = rawTime.map(CMTimeGetSeconds)
                        guard self.current?.id == track.id, self.activePlayer.currentItem === item else { return }
                        let finalDur = self.resolveDuration(
                            trackSeconds: track.seconds,
                            streamDuration: streamDur,
                            assetDuration: assetSecs
                        )
                        if finalDur > 0 {
                            self.activeAuthoritativeDuration = finalDur
                            self.duration = finalDur
                            if let ad = assetSecs, ad.isFinite, ad > finalDur + 4.0 {
                                item.forwardPlaybackEndTime = CMTime(seconds: finalDur + 0.5, preferredTimescale: 1000)
                            }
                            self.updateLockScreen()
                        }
                    }
                } else if status == .failed {
                    self.fallbackTask?.cancel()
                    self.fallbackTask = nil
                    if !isRetry {
                        self.streamCache.removeValue(forKey: track.id)
                        Task { await ZsoundAudioExtractor.shared.evict(videoId: track.id) }
                        self.loadTask?.cancel()
                        self.loadTask = Task { [weak self] in
                            await self?.loadAndPlay(track: track, resumeAt: resumeAt, isRetry: true)
                        }
                        return
                    }
                    self.isLoading = false
                    self.isBuffering = false
                    self.isPlaying = false
                    let msg = item?.error?.localizedDescription ?? "Flux audio illisible"
                    self.showToast(msg)
                    self.updateLockScreen()
                }
            }
    }

    private func targetGain(for loudnessDb: Double?) -> Float {
        if library.normalizeVolume, let db = loudnessDb, db > 0 {
            return Float(min(1.0, max(0.25, pow(10.0, -db / 20.0))))
        }
        return 1.0
    }

    func applyLoudnessNormalization(_ loudnessDb: Double? = nil) {
        let db = loudnessDb ?? streamMeta?.loudnessDb ?? activeLoudnessDb
        if !isCrossfading {
            activePlayer.volume = targetGain(for: db)
        }
    }

    func togglePlayPause() {
        guard let cur = current else { return }
        Haptics.light()
        if activePlayer.currentItem == nil || loadedTrackId != cur.id {
            let at = resumeAtOnFirstPlay
            resumeAtOnFirstPlay = 0
            playAt(index, autoplay: true, resumeAt: at)
            return
        }
        if activePlayer.currentItem?.status == .failed {
            playAt(index, autoplay: true, resumeAt: currentTime)
            return
        }
        setPlaying(!isPlaying)
        if isPlaying && currentArtworkImage == nil {
            fetchLockScreenArtwork(for: cur)
        }
    }

    func setPlaying(_ on: Bool) {
        isPlaying = on
        if !on { isBuffering = false }
        if on {
            try? AVAudioSession.sharedInstance().setActive(true)
            activePlayer.play()
            activePlayer.rate = Float(library.playbackSpeed)
        } else {
            cancelCrossfade()
            activePlayer.pause()
        }
        if !on { commitListen() }
        updateLockScreen()
        saveSession()
    }

    func next(manual: Bool = true) {
        if manual { Haptics.medium() }
        if isCrossfading {
            finishCrossfade()
        }
        if manual, let cur = current, (isPlaying || listenedSeconds > 0), currentTime < 30.0 {
            library.recordSkip(track: cur)
            let artist = ZSAlgorithm.primaryArtist(cur)
            if !artist.isEmpty {
                session.penalizedArtists.insert(artist)
                session.boostedArtists.remove(artist)
            }
            if source?.kind == .radio || source?.kind == .mix {
                rerankUpcomingQueue()
            }
        }
        let targetIdx: Int? = if queue.indices.contains(index + 1) {
            index + 1
        } else if repeatMode == .all, !queue.isEmpty {
            0
        } else {
            nil
        }
        if let targetIdx {
            trackChangeDirection = 1
            if standbyIndex == targetIdx,
               standbyTrack?.id == queue[targetIdx].id,
               standbyPlayer.currentItem?.status == .readyToPlay {
                promoteStandbyInstant()
                return
            }
            playAt(targetIdx, direction: 1)
        } else if library.autoplay, repeatMode == .off, let cur = current {
            Task { await loadRadioAndContinue(from: cur) }
        } else {
            setPlaying(false)
            seek(to: 0)
        }
    }

    func previous() {
        Haptics.medium()
        if currentTime > 3 || index <= 0 {
            seek(to: 0)
        } else {
            let targetIdx = index - 1
            if previousIndex == targetIdx,
               previousTrack?.id == queue[targetIdx].id,
               previousPlayer.currentItem?.status == .readyToPlay {
                promotePreviousInstant()
                return
            }
            playAt(targetIdx, direction: -1)
        }
    }

    func seek(to seconds: Double) {
        cancelCrossfade()
        let clamped = max(0, min(seconds, max(duration, seconds)))
        currentTime = clamped
        let target = CMTime(seconds: clamped, preferredTimescale: 1000)
        activePlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.updateLockScreen() }
        }
    }

    func toggleShuffle() {
        Haptics.selection()
        shuffle.toggle()
        guard let cur = current else { return }
        if shuffle {
            originalOrder = queue
            let upcoming = queue.enumerated().filter { $0.offset > index }.map { $0.element }.shuffled()
            queue = Array(queue.prefix(index + 1)) + upcoming
            if library.smartShuffle {
                applySmartShuffle(seed: cur)
            }
        } else if let original = originalOrder {
            queue = original
            originalOrder = nil
            index = queue.firstIndex(where: { $0.id == cur.id }) ?? 0
        }
        triggerProactivePreload()
        showToast(shuffle ? (library.smartShuffle ? "Smart Shuffle activé" : "Lecture aléatoire activée") : "Lecture aléatoire désactivée")
    }

    func cycleRepeat() {
        Haptics.selection()
        repeatMode = repeatMode.next
        showToast(repeatMode.toastFR)
    }

    func playNext(_ track: Track) {
        Haptics.light()
        if current == nil {
            playList([track], startAt: 0, source: PlaySource(title: track.title, kind: .shelf))
            return
        }
        queue.insert(track, at: min(index + 1, queue.count))
        cancelCrossfade()
        triggerProactivePreload()
        showToast("Sera lu ensuite")
    }

    func addToQueue(_ track: Track) {
        Haptics.light()
        if current == nil {
            playList([track], startAt: 0, source: PlaySource(title: track.title, kind: .shelf))
            return
        }
        queue.append(track)
        showToast("Ajouté à la file d'attente")
    }

    func removeFromQueue(at idx: Int) {
        guard queue.indices.contains(idx), idx != index else { return }
        if standbyIndex == idx { cancelCrossfade() }
        queue.remove(at: idx)
        if idx < index { index -= 1 }
    }

    func clearUpcomingQueue() {
        cancelCrossfade()
        guard index + 1 < queue.count else { return }
        queue = Array(queue.prefix(index + 1))
        showToast("File d'attente vidée")
    }

    func moveQueueItemToNext(from idx: Int) {
        let dest = index + 1
        guard queue.indices.contains(idx), idx > dest else { return }
        cancelCrossfade()
        let moved = queue.remove(at: idx)
        queue.insert(moved, at: dest)
        Haptics.light()
        showToast("Placé en suivant")
    }

    func startRadio(for track: Track, playlistId: String? = nil, title: String? = nil) async {
        if library.offlineMode {
            let pool = offline.tracks.filter { $0.id != track.id && !library.isDisliked($0.id) }
            if pool.isEmpty {
                showToast("Radio indisponible en mode hors-ligne")
                return
            }
            let list = ([track] + pool).prefix(30)
            playList(
                Array(list),
                startAt: 0,
                source: PlaySource(title: "Hors-ligne · \(track.title)", kind: .downloads, id: track.id),
                shuffle: false
            )
            return
        }
        showToast("Préparation de la radio…")
        do {
            let tracks = try await YouTube.radio(videoId: track.id, playlistId: playlistId)
            let finalList = playlistId != nil ? tracks : ([track] + tracks)
            guard !finalList.isEmpty else {
                showToast("Radio indisponible")
                return
            }
            playList(
                finalList,
                startAt: 0,
                source: PlaySource(title: title ?? "Radio · \(track.title)", kind: .radio, id: track.id),
                shuffle: false
            )
        } catch {
            showToast("Radio indisponible")
        }
    }

    // MARK: - Sleep Timer

    func setSleepTimer(minutes: Int?) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepAtEndOfTrack = false
        guard let minutes, minutes > 0 else {
            sleepTimerEnd = nil
            sleepRemainingText = nil
            showToast("Minuteur désactivé")
            return
        }
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepTimerEnd = end
        updateSleepText()
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkSleepTimer() }
        }
        showToast("Arrêt dans \(minutes) min")
    }

    func setSleepAtEndOfTrack(_ on: Bool) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepTimerEnd = nil
        sleepRemainingText = nil
        sleepAtEndOfTrack = on
        showToast(on ? "Arrêt à la fin du titre" : "Minuteur désactivé")
    }

    private func updateSleepText() {
        guard let end = sleepTimerEnd else {
            sleepRemainingText = nil
            return
        }
        let left = Int(ceil(end.timeIntervalSinceNow / 60.0))
        if left <= 0 {
            sleepRemainingText = nil
        } else {
            sleepRemainingText = "\(left) min"
        }
    }

    private func checkSleepTimer() {
        guard let end = sleepTimerEnd else { return }
        if Date() >= end {
            sleepTimer?.invalidate()
            sleepTimer = nil
            sleepTimerEnd = nil
            sleepRemainingText = nil
            setPlaying(false)
            showToast("Minuteur de veille atteint")
        } else {
            updateSleepText()
        }
    }

    // MARK: - Cache & Toast

    func clearStreamCache() {
        streamCache.removeAll()
        prewarmedIds.removeAll()
        Task {
            await ZsoundAudioExtractor.shared.clearCache()
            await ZsoundAudioDiskCache.shared.clearAll()
        }
    }

    func prewarm(tracks: [Track], limit: Int = 3) {
        guard !library.offlineMode, !(isCellular && library.dataSaver) else { return }
        var picks: [Track] = []
        for t in tracks where picks.count < limit {
            if !prewarmedIds.contains(t.id) && streamCache[t.id] == nil {
                prewarmedIds.insert(t.id)
                picks.append(t)
            }
        }
        if prewarmedIds.count > 140 {
            prewarmedIds.removeAll(keepingCapacity: true)
        }
        guard !picks.isEmpty else { return }
        Task(priority: .utility) { [weak self] in
            for t in picks {
                guard let self, !Task.isCancelled else { break }
                if self.offline.localAudioURL(for: t.id) != nil { continue }
                if await ZsoundAudioDiskCache.shared.isCached(t.id) { continue }
                _ = try? await self.resolveCached(for: t)
                let thumb = sizedThumb(t.thumbnail, px: 544)
                if !thumb.isEmpty {
                    _ = await ImageLoader.shared.load(thumb)
                }
            }
        }
    }

    func prewarmTouchDown(_ track: Track) {
        guard !library.offlineMode, !(isCellular && library.dataSaver) else { return }
        if offline.localAudioURL(for: track.id) != nil { return }
        if prewarmedIds.contains(track.id) && streamCache[track.id] != nil { return }
        prewarmedIds.insert(track.id)
        Task(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            if await ZsoundAudioDiskCache.shared.isCached(track.id) { return }
            _ = try? await self.resolveCached(for: track)
            let thumb = sizedThumb(track.thumbnail, px: 720)
            if !thumb.isEmpty {
                _ = await ImageLoader.shared.load(thumb)
            }
        }
    }

    func showToast(_ msg: String) {
        toastTask?.cancel()
        toastMessage = msg
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }

    // MARK: - Internal Playback Mechanics

    private func handleTrackEnded() {
        if isCrossfading {
            finishCrossfade()
        }
        if sleepAtEndOfTrack {
            sleepAtEndOfTrack = false
            setPlaying(false)
            seek(to: 0)
            showToast("Lecture arrêtée en fin de titre")
            return
        }
        if repeatMode == .one {
            commitListen()
            listenedTrack = current
            listenedSeconds = 0
            seek(to: 0)
            setPlaying(true)
            return
        }
        next(manual: false)
    }

    private func commitListen() {
        if let t = listenedTrack, listenedSeconds >= 1 {
            library.recordListen(track: t, seconds: listenedSeconds)
            if listenedSeconds >= 45 || (t.seconds > 0 && Double(listenedSeconds) >= Double(t.seconds) * 0.60) {
                let artist = ZSAlgorithm.primaryArtist(t)
                if !artist.isEmpty {
                    session.boostedArtists.insert(artist)
                    session.penalizedArtists.remove(artist)
                }
            }
        }
        listenedTrack = current
        listenedSeconds = 0
    }

    func notifyLiked(_ track: Track) {
        let artist = ZSAlgorithm.primaryArtist(track)
        if !artist.isEmpty {
            session.boostedArtists.insert(artist)
            session.penalizedArtists.remove(artist)
        }
    }

    func dislikeAndSkip(_ track: Track) {
        let hidden = library.toggleDislike(track)
        if hidden {
            let artist = ZSAlgorithm.primaryArtist(track)
            if !artist.isEmpty {
                session.penalizedArtists.insert(artist)
                session.boostedArtists.remove(artist)
            }
            if index + 1 < queue.count {
                let tail = queue.dropFirst(index + 1).filter { $0.id != track.id }
                queue = Array(queue.prefix(index + 1)) + tail
                rerankUpcomingQueue()
            }
            showToast("Ne sera plus recommandé")
            if current?.id == track.id {
                next(manual: false)
            }
        } else {
            let artist = ZSAlgorithm.primaryArtist(track)
            session.penalizedArtists.remove(artist)
            showToast("Titre réautorisé")
        }
    }

    private func rerankUpcomingQueue() {
        guard index + 1 < queue.count else { return }
        let upcoming = Array(queue.dropFirst(index + 1))
        let reranked = ZSAlgorithm.rerankRemainingQueue(upcoming, profile: library.listenerProfile(session: session))
        queue = Array(queue.prefix(index + 1)) + reranked
    }

    private func nextCrossfadeIndex() -> Int? {
        if queue.indices.contains(index + 1) { return index + 1 }
        if repeatMode == .all, !queue.isEmpty, index != 0 { return 0 }
        return nil
    }

    private func resolveDuration(trackSeconds: Int, streamDuration: Double?, assetDuration: Double?) -> Double {
        let validStream = (streamDuration ?? 0).isFinite && (streamDuration ?? 0) > 0 ? streamDuration! : 0
        let validTrack = trackSeconds > 0 ? Double(trackSeconds) : 0
        let bestKnown = validStream > 0 ? validStream : validTrack
        let validAsset = (assetDuration ?? 0).isFinite && (assetDuration ?? 0) > 0 ? assetDuration! : 0
        if bestKnown > 0 {
            if validAsset > 0 && abs(validAsset - bestKnown) <= 3.0 {
                return validAsset
            }
            return bestKnown
        }
        return validAsset
    }

    private func tickTime(_ seconds: Double) {
        guard seconds.isFinite && seconds >= 0 else { return }
        currentTime = seconds
        if let itemDur = activePlayer.currentItem?.duration.seconds, itemDur.isFinite, itemDur > 0 {
            if let auth = activeAuthoritativeDuration, auth > 0 {
                if abs(itemDur - auth) <= 2.5 {
                    duration = itemDur
                } else {
                    duration = auth
                }
            } else {
                duration = itemDur
            }
        }
        if isPlaying {
            let whole = Int(seconds)
            if whole != lastSecondCounted {
                lastSecondCounted = whole
                listenedSeconds += 1
                library.addListeningSeconds(1)
            }
        }
        let crossfade = effectiveCrossfadeSeconds
        if crossfade > 0, isPlaying, repeatMode != .one, !sleepAtEndOfTrack, duration > crossfade + 3.0 {
            let remaining = max(0, duration - seconds)
            if let nextIdx = nextCrossfadeIndex() {
                if !isCrossfading && remaining <= crossfade + 15.0 && standbyIndex != nextIdx {
                    prepareStandbyDeck(for: nextIdx)
                }
                if !isCrossfading && remaining <= crossfade && remaining > 0.25 && standbyIndex == nextIdx && standbyPlayer.currentItem?.status == .readyToPlay {
                    beginCrossfade(remaining: remaining)
                }
            } else if library.autoplay, repeatMode == .off, !isBuildingMix, remaining <= crossfade + 15.0 {
                topUpRadioIfNeeded()
            }
        }
        if library.preloadNext, !(isCellular && library.dataSaver), !library.offlineMode, duration > 15, seconds > duration * 0.75 {
            if rateLimitedUntil == nil || Date() >= rateLimitedUntil! {
                prefetchNextTrack()
            }
        }
    }

    // MARK: - Dual-Deck Equal-Power Crossfade

    private func cancelCrossfade() {
        crossfadeTimer?.invalidate()
        crossfadeTimer = nil
        crossfadeStart = nil
        crossfadeDuration = 0
        standbyLoadTask?.cancel()
        standbyLoadTask = nil
        standbyStatusWatch = nil
        standbyPlayer.pause()
        standbyPlayer.replaceCurrentItem(with: nil)
        standbyTrack = nil
        standbyIndex = nil
        standbyStreamMeta = nil
        standbyLoudnessDb = nil
        standbyAuthoritativeDuration = nil
        outgoingLoudnessDb = nil
        isCrossfading = false
        activePlayer.volume = targetGain(for: activeLoudnessDb)
    }

    private func triggerProactivePreload() {
        guard !isCrossfading else { return }
        if !queue.indices.contains(index + 1) {
            topUpRadioIfNeeded()
        }
        if let nextIdx = nextCrossfadeIndex(),
           library.preloadNext,
           !(isCellular && library.dataSaver),
           standbyIndex != nextIdx {
            prepareStandbyDeck(for: nextIdx)
        }
        if index > 0, queue.indices.contains(index - 1), previousIndex != (index - 1) {
            preparePreviousDeck(for: index - 1)
        }
        if index > 0, queue.indices.contains(index - 1) {
            let prevThumb = sizedThumb(queue[index - 1].thumbnail, px: 720)
            if !prevThumb.isEmpty {
                Task { _ = await ImageLoader.shared.load(prevThumb) }
            }
        }
        prefetchUpcoming(count: 3)
    }

    private func clearPreviousDeck() {
        previousLoadTask?.cancel()
        previousLoadTask = nil
        previousStatusWatch = nil
        previousPlayer.pause()
        previousPlayer.replaceCurrentItem(with: nil)
        previousTrack = nil
        previousIndex = nil
        previousStreamMeta = nil
        previousLoudnessDb = nil
        previousAuthoritativeDuration = nil
    }

    private func preparePreviousDeck(for prevIdx: Int) {
        guard queue.indices.contains(prevIdx) else { return }
        previousLoadTask?.cancel()
        previousStatusWatch = nil
        previousIndex = prevIdx
        let prevTrack = queue[prevIdx]
        previousTrack = prevTrack

        previousLoadTask = Task { [weak self] in
            guard let self else { return }
            do {
                if let localURL = self.offline.localAudioURL(for: prevTrack.id),
                   let attrs = try? FileManager.default.attributesOfItem(atPath: localURL.path),
                   (attrs[.size] as? Int64 ?? 0) > 1024 {
                    let entry = self.offline.entry(for: prevTrack.id)
                    let q = entry.flatMap { AudioQuality(rawValue: $0.qualityRaw) } ?? self.library.downloadQuality
                    await self.loadURLIntoPrevious(
                        url: localURL,
                        ua: "",
                        track: prevTrack,
                        prevIdx: prevIdx,
                        streamDur: nil,
                        loudnessDb: nil,
                        meta: StreamMeta(requestedQuality: q, effectiveQuality: q, codec: entry?.codec ?? "AAC", kbps: entry?.kbps ?? 256, sampleRate: entry?.sampleRate ?? 44100, itag: 0, loudnessDb: nil, networkLabel: "Hors-ligne", bitDepth: entry?.bitDepth),
                        isLocal: true
                    )
                    return
                }
                if let diskHit = await ZsoundAudioDiskCache.shared.cachedFile(for: prevTrack.id) {
                    let entry = diskHit.entry
                    let q = AudioQuality(rawValue: entry.qualityRaw) ?? .zs
                    await self.loadURLIntoPrevious(
                        url: diskHit.url,
                        ua: "",
                        track: prevTrack,
                        prevIdx: prevIdx,
                        streamDur: nil,
                        loudnessDb: nil,
                        meta: StreamMeta(requestedQuality: q, effectiveQuality: q, codec: entry.codec, kbps: entry.kbps, sampleRate: entry.sampleRate, itag: 0, loudnessDb: nil, networkLabel: "Cache local", bitDepth: entry.bitDepth),
                        isLocal: true
                    )
                    return
                }
                guard !self.library.offlineMode, !(self.isCellular && self.library.dataSaver) else {
                    self.clearPreviousDeck()
                    return
                }
                let resolved = try await self.resolveCached(for: prevTrack)
                guard !Task.isCancelled, self.previousIndex == prevIdx, self.previousTrack?.id == prevTrack.id else { return }
                let req: AudioQuality = self.isCellular ? self.library.cellularQuality : self.library.wifiQuality
                guard let (format, eff) = YouTube.pickFormat(from: resolved, quality: req, isCellular: self.isCellular, isConstrained: self.isConstrained) else { return }
                let ua = format.userAgent.isEmpty ? ZsoundAudioExtractor.iosMusicUserAgent : format.userAgent
                await self.loadURLIntoPrevious(
                    url: format.url,
                    ua: ua,
                    track: prevTrack,
                    prevIdx: prevIdx,
                    streamDur: format.durationSeconds ?? resolved.durationSeconds,
                    loudnessDb: resolved.loudnessDb,
                    meta: StreamMeta(requestedQuality: req, effectiveQuality: eff, codec: format.codec, kbps: format.kbps, sampleRate: format.sampleRate, itag: format.itag, loudnessDb: resolved.loudnessDb, networkLabel: self.networkLabel, bitDepth: format.bitDepth),
                    isLocal: false
                )
            } catch {
                if self.previousIndex == prevIdx {
                    self.clearPreviousDeck()
                }
            }
        }
    }

    private func loadURLIntoPrevious(
        url: URL,
        ua: String,
        track: Track,
        prevIdx: Int,
        streamDur: Double?,
        loudnessDb: Double?,
        meta: StreamMeta,
        isLocal: Bool
    ) async {
        let asset = ua.isEmpty ? AVURLAsset(url: url) : AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: ua])
        await preloadAssetKeys(asset)
        guard !Task.isCancelled, previousIndex == prevIdx, previousTrack?.id == track.id else { return }
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 8.0
        item.audioTimePitchAlgorithm = .timeDomain
        if isLocal || meta.codec != "AAC HLS" {
            Task { [weak self] in
                await self?.dsp.attach(to: item, asset: asset)
            }
        }
        let dur = resolveDuration(trackSeconds: track.seconds, streamDuration: streamDur, assetDuration: nil)
        previousAuthoritativeDuration = dur > 0 ? dur : nil
        previousLoudnessDb = loudnessDb
        previousStreamMeta = meta
        previousStatusWatch = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.previousIndex == prevIdx, self.previousTrack?.id == track.id else { return }
                if status == .readyToPlay {
                    self.previousPlayer.preroll(atRate: Float(self.library.playbackSpeed)) { _ in }
                } else if status == .failed {
                    self.clearPreviousDeck()
                }
            }
        previousPlayer.volume = 0
        previousPlayer.replaceCurrentItem(with: item)
    }

    private func promotePreviousInstant() {
        guard let prevIdx = previousIndex, let prevTrack = previousTrack, queue.indices.contains(prevIdx) else { return }
        cancelCrossfade()
        fallbackTask?.cancel()
        fallbackTask = nil
        diskCacheScheduleTask?.cancel()
        diskCacheScheduleTask = nil
        commitListen()
        if let obs = timeObserver {
            activePlayer.removeTimeObserver(obs)
            timeObserver = nil
        }
        activePlayer.pause()
        activePlayer.replaceCurrentItem(with: nil)
        previousStatusWatch = nil
        previousLoadTask?.cancel()
        previousLoadTask = nil

        swap(&activePlayer, &previousPlayer)
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = activePlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in self?.tickTime(time.seconds) }
        }

        activeLoudnessDb = previousLoudnessDb
        activeAuthoritativeDuration = previousAuthoritativeDuration
        activePlayer.volume = targetGain(for: activeLoudnessDb)
        activePlayer.playImmediately(atRate: Float(library.playbackSpeed))

        index = prevIdx
        current = prevTrack
        trackChangeDirection = -1
        listenedTrack = prevTrack
        listenedSeconds = 0
        loadedTrackId = prevTrack.id
        streamMeta = previousStreamMeta
        if let curItem = activePlayer.currentItem, let asset = curItem.asset as? AVURLAsset {
            attachActiveStatusWatch(to: curItem, asset: asset, track: prevTrack, resumeAt: 0, streamDur: previousAuthoritativeDuration, isHLS: false, isRetry: true)
        }
        dsp.updateHiFiEnhancer(false)
        currentTime = 0
        duration = previousAuthoritativeDuration ?? Double(prevTrack.seconds)
        lastSecondCounted = 0
        isLoading = false
        isBuffering = false
        isPlaying = true
        currentArtworkImage = nil

        previousTrack = nil
        previousIndex = nil
        previousStreamMeta = nil
        previousLoudnessDb = nil
        previousAuthoritativeDuration = nil

        library.recordTrackPlay(prevTrack)
        saveSession()
        updateLockScreen()
        fetchLockScreenArtwork(for: prevTrack)
        triggerProactivePreload()
    }

    private func prepareStandbyDeck(for nextIdx: Int) {
        guard queue.indices.contains(nextIdx) else { return }
        standbyLoadTask?.cancel()
        standbyStatusWatch = nil
        standbyIndex = nextIdx
        let nextTrack = queue[nextIdx]
        standbyTrack = nextTrack

        standbyLoadTask = Task { [weak self] in
            guard let self else { return }
            do {
                if let localURL = self.offline.localAudioURL(for: nextTrack.id),
                   let attrs = try? FileManager.default.attributesOfItem(atPath: localURL.path),
                   (attrs[.size] as? Int64 ?? 0) > 1024 {
                    let entry = self.offline.entry(for: nextTrack.id)
                    let asset = AVURLAsset(url: localURL)
                    let item = AVPlayerItem(asset: asset)
                    item.preferredForwardBufferDuration = 8.0
                    item.audioTimePitchAlgorithm = .timeDomain
                    self.syncDSP()
                    Task { [weak self] in
                        await self?.dsp.attach(to: item, asset: asset)
                    }
                    let nextAuthDur = self.resolveDuration(trackSeconds: nextTrack.seconds, streamDuration: nil, assetDuration: nil)
                    self.standbyAuthoritativeDuration = nextAuthDur > 0 ? nextAuthDur : nil
                    self.standbyLoudnessDb = nil
                    let q = entry.flatMap { AudioQuality(rawValue: $0.qualityRaw) } ?? self.library.downloadQuality
                    self.standbyStreamMeta = StreamMeta(
                        requestedQuality: q,
                        effectiveQuality: q,
                        codec: entry?.codec ?? "AAC",
                        kbps: entry?.kbps ?? 256,
                        sampleRate: entry?.sampleRate ?? 44100,
                        itag: 0,
                        loudnessDb: nil,
                        networkLabel: "Hors-ligne",
                        bitDepth: entry?.bitDepth
                    )
                    self.standbyStatusWatch = item.publisher(for: \.status)
                        .receive(on: DispatchQueue.main)
                        .sink { [weak self] status in
                            guard let self, self.standbyIndex == nextIdx, self.standbyTrack?.id == nextTrack.id else { return }
                            if status == .readyToPlay {
                                self.standbyPlayer.preroll(atRate: Float(self.library.playbackSpeed)) { _ in }
                                let rem = self.duration - self.currentTime
                                let cf = self.effectiveCrossfadeSeconds
                                if cf > 0, self.isPlaying, self.repeatMode != .one, !self.sleepAtEndOfTrack,
                                   !self.isCrossfading, rem <= cf, rem > 0.25 {
                                    self.beginCrossfade(remaining: rem)
                                }
                            } else if status == .failed {
                                self.standbyIndex = nil
                                self.standbyTrack = nil
                                self.standbyStatusWatch = nil
                            }
                        }
                    self.standbyPlayer.volume = 0
                    self.standbyPlayer.replaceCurrentItem(with: item)
                    return
                }

                if let diskHit = await ZsoundAudioDiskCache.shared.cachedFile(for: nextTrack.id) {
                    let entry = diskHit.entry
                    let asset = AVURLAsset(url: diskHit.url)
                    await self.preloadAssetKeys(asset)
                    guard !Task.isCancelled, self.standbyIndex == nextIdx, self.standbyTrack?.id == nextTrack.id else { return }
                    let item = AVPlayerItem(asset: asset)
                    item.preferredForwardBufferDuration = 10.0
                    item.audioTimePitchAlgorithm = .timeDomain
                    self.syncDSP()
                    Task { [weak self] in
                        await self?.dsp.attach(to: item, asset: asset)
                    }
                    let nextAuthDur = self.resolveDuration(trackSeconds: nextTrack.seconds, streamDuration: nil, assetDuration: nil)
                    self.standbyAuthoritativeDuration = nextAuthDur > 0 ? nextAuthDur : nil
                    self.standbyLoudnessDb = nil
                    let q = AudioQuality(rawValue: entry.qualityRaw) ?? .zs
                    self.standbyStreamMeta = StreamMeta(
                        requestedQuality: q,
                        effectiveQuality: q,
                        codec: entry.codec,
                        kbps: entry.kbps,
                        sampleRate: entry.sampleRate,
                        itag: 0,
                        loudnessDb: nil,
                        networkLabel: "Cache local",
                        bitDepth: entry.bitDepth
                    )
                    self.standbyStatusWatch = item.publisher(for: \.status)
                        .receive(on: DispatchQueue.main)
                        .sink { [weak self] status in
                            guard let self, self.standbyIndex == nextIdx, self.standbyTrack?.id == nextTrack.id else { return }
                            if status == .readyToPlay {
                                self.standbyPlayer.preroll(atRate: Float(self.library.playbackSpeed)) { _ in }
                                let rem = self.duration - self.currentTime
                                let cf = self.effectiveCrossfadeSeconds
                                if cf > 0, self.isPlaying, self.repeatMode != .one, !self.sleepAtEndOfTrack,
                                   !self.isCrossfading, rem <= cf, rem > 0.25 {
                                    self.beginCrossfade(remaining: rem)
                                }
                            } else if status == .failed {
                                self.standbyIndex = nil
                                self.standbyTrack = nil
                                self.standbyStatusWatch = nil
                            }
                        }
                    self.standbyPlayer.volume = 0
                    self.standbyPlayer.replaceCurrentItem(with: item)
                    return
                }

                guard !self.library.offlineMode else {
                    self.standbyIndex = nil
                    self.standbyTrack = nil
                    return
                }

                let resolved = try await self.resolveCached(for: nextTrack)
                guard !Task.isCancelled, self.standbyIndex == nextIdx, self.standbyTrack?.id == nextTrack.id else { return }
                let requested: AudioQuality = (self.isCellular && self.library.dataSaver)
                    ? .low
                    : (self.isCellular ? self.library.cellularQuality : self.library.wifiQuality)
                guard let (format, effective) = YouTube.pickFormat(
                    from: resolved,
                    quality: requested,
                    isCellular: self.isCellular,
                    isConstrained: self.isConstrained
                ) else { return }

                let ua = format.userAgent.isEmpty ? ZsoundAudioExtractor.iosMusicUserAgent : format.userAgent
                let asset = AVURLAsset(url: format.url, options: [AVURLAssetHTTPUserAgentKey: ua])
                await self.preloadAssetKeys(asset)
                guard !Task.isCancelled, self.standbyIndex == nextIdx, self.standbyTrack?.id == nextTrack.id else { return }
                let item = AVPlayerItem(asset: asset)
                item.preferredForwardBufferDuration = 10.0
                item.audioTimePitchAlgorithm = .timeDomain
                self.syncDSP()
                if !format.isHLS {
                    Task { [weak self] in
                        await self?.dsp.attach(to: item, asset: asset)
                    }
                    if !self.isCellular && !self.library.dataSaver {
                        Task {
                            await ZsoundAudioDiskCache.shared.cacheInBackground(trackId: nextTrack.id, format: format, quality: effective)
                        }
                    }
                }
                let nextStreamDur = format.durationSeconds ?? resolved.durationSeconds
                let nextAuthDur = self.resolveDuration(trackSeconds: nextTrack.seconds, streamDuration: nextStreamDur, assetDuration: nil)
                self.standbyAuthoritativeDuration = nextAuthDur > 0 ? nextAuthDur : nil
                self.standbyLoudnessDb = resolved.loudnessDb
                self.standbyStreamMeta = StreamMeta(
                    requestedQuality: requested,
                    effectiveQuality: effective,
                    codec: format.codec,
                    kbps: format.kbps,
                    sampleRate: format.sampleRate,
                    itag: format.itag,
                    loudnessDb: resolved.loudnessDb,
                    networkLabel: self.networkLabel,
                    bitDepth: format.bitDepth
                )
                self.standbyStatusWatch = item.publisher(for: \.status)
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] status in
                        guard let self, self.standbyIndex == nextIdx, self.standbyTrack?.id == nextTrack.id else { return }
                        if status == .readyToPlay {
                            self.standbyPlayer.preroll(atRate: Float(self.library.playbackSpeed)) { _ in }
                            let rem = self.duration - self.currentTime
                            let cf = self.effectiveCrossfadeSeconds
                            if cf > 0, self.isPlaying, self.repeatMode != .one, !self.sleepAtEndOfTrack,
                               !self.isCrossfading, rem <= cf, rem > 0.25 {
                                self.beginCrossfade(remaining: rem)
                            }
                        } else if status == .failed {
                            self.streamCache.removeValue(forKey: nextTrack.id)
                            Task { await ZsoundAudioExtractor.shared.evict(videoId: nextTrack.id) }
                            self.standbyIndex = nil
                            self.standbyTrack = nil
                            self.standbyStatusWatch = nil
                        }
                    }
                self.standbyPlayer.volume = 0
                self.standbyPlayer.replaceCurrentItem(with: item)
            } catch {
                if self.standbyIndex == nextIdx {
                    self.standbyIndex = nil
                    self.standbyTrack = nil
                    self.standbyStatusWatch = nil
                }
            }
        }
    }

    private func beginCrossfade(remaining: Double) {
        guard !isCrossfading, let nextIdx = standbyIndex, let nextTrack = standbyTrack, queue.indices.contains(nextIdx) else {
            if isCrossfading == false && standbyIndex != nil { cancelCrossfade() }
            return
        }

        // Immediately switch UI & clock to the incoming track (Spotify-style crossfade UX)
        commitListen()
        if let obs = timeObserver {
            activePlayer.removeTimeObserver(obs)
            timeObserver = nil
        }

        isCrossfading = true
        crossfadeDuration = min(library.crossfadeSeconds, max(0.5, remaining))
        crossfadeStart = Date()
        outgoingStartVolume = max(0.05, activePlayer.volume)

        standbyStatusWatch = nil
        standbyLoadTask?.cancel()
        standbyLoadTask = nil
        fallbackTask?.cancel()
        fallbackTask = nil

        standbyPlayer.volume = 0
        standbyPlayer.playImmediately(atRate: Float(library.playbackSpeed))
        swap(&activePlayer, &standbyPlayer)

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = activePlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in self?.tickTime(time.seconds) }
        }

        outgoingLoudnessDb = activeLoudnessDb
        activeLoudnessDb = standbyLoudnessDb
        activeAuthoritativeDuration = standbyAuthoritativeDuration

        index = nextIdx
        current = nextTrack
        trackChangeDirection = 1
        listenedTrack = nextTrack
        listenedSeconds = 0
        loadedTrackId = nextTrack.id
        streamMeta = standbyStreamMeta
        if let curItem = activePlayer.currentItem, let asset = curItem.asset as? AVURLAsset {
            attachActiveStatusWatch(to: curItem, asset: asset, track: nextTrack, resumeAt: 0, streamDur: standbyAuthoritativeDuration, isHLS: false, isRetry: true)
        }
        dsp.updateHiFiEnhancer(false)
        currentTime = max(0, activePlayer.currentTime().seconds.isFinite ? activePlayer.currentTime().seconds : 0)
        duration = standbyAuthoritativeDuration ?? Double(nextTrack.seconds)
        lastSecondCounted = Int(currentTime)
        isLoading = false
        isBuffering = false
        isPlaying = true
        currentArtworkImage = nil
        session.playedIds.insert(nextTrack.id)
        let pa = ZSAlgorithm.primaryArtist(nextTrack)
        if !pa.isEmpty {
            session.seedArtists = ([pa] + session.seedArtists.filter { $0 != pa }).prefix(4).map { $0 }
        }

        standbyTrack = nil
        standbyIndex = nil
        standbyStreamMeta = nil
        standbyLoudnessDb = nil
        standbyAuthoritativeDuration = nil

        library.recordTrackPlay(nextTrack)
        saveSession()
        updateLockScreen()
        fetchLockScreenArtwork(for: nextTrack)
        if !isBuildingMix {
            topUpRadioIfNeeded()
        }

        crossfadeTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.stepCrossfade() }
        }
        RunLoop.main.add(timer, forMode: .common)
        crossfadeTimer = timer
    }

    private func stepCrossfade() {
        guard isCrossfading, let start = crossfadeStart else { return }
        let dur = max(0.5, crossfadeDuration > 0 ? crossfadeDuration : library.crossfadeSeconds)
        let t = min(1.0, Date().timeIntervalSince(start) / dur)
        let (outG, inG) = ZSEqualizerDSP.equalPowerCrossfade(progress: t)
        // activePlayer = incoming track (fade-in), standbyPlayer = outgoing track (fade-out)
        standbyPlayer.volume = outG * outgoingStartVolume
        activePlayer.volume = inG * targetGain(for: activeLoudnessDb)
        if t >= 1.0 {
            finishCrossfade()
        }
    }

    private func finishCrossfade() {
        crossfadeTimer?.invalidate()
        crossfadeTimer = nil
        crossfadeStart = nil
        crossfadeDuration = 0
        isCrossfading = false
        outgoingLoudnessDb = nil
        standbyPlayer.pause()
        standbyPlayer.replaceCurrentItem(with: nil)
        activePlayer.volume = targetGain(for: activeLoudnessDb)
        triggerProactivePreload()
    }

    private func promoteStandbyInstant() {
        guard let nextIdx = standbyIndex, let nextTrack = standbyTrack, queue.indices.contains(nextIdx) else { return }
        commitListen()
        if let obs = timeObserver {
            activePlayer.removeTimeObserver(obs)
            timeObserver = nil
        }
        activePlayer.pause()
        activePlayer.replaceCurrentItem(with: nil)
        standbyStatusWatch = nil
        standbyLoadTask?.cancel()
        standbyLoadTask = nil

        swap(&activePlayer, &standbyPlayer)

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = activePlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in self?.tickTime(time.seconds) }
        }

        activeLoudnessDb = standbyLoudnessDb
        activeAuthoritativeDuration = standbyAuthoritativeDuration
        activePlayer.volume = targetGain(for: activeLoudnessDb)
        activePlayer.playImmediately(atRate: Float(library.playbackSpeed))

        index = nextIdx
        current = nextTrack
        trackChangeDirection = 1
        listenedTrack = nextTrack
        listenedSeconds = 0
        loadedTrackId = nextTrack.id
        streamMeta = standbyStreamMeta
        if let curItem = activePlayer.currentItem, let asset = curItem.asset as? AVURLAsset {
            attachActiveStatusWatch(to: curItem, asset: asset, track: nextTrack, resumeAt: 0, streamDur: standbyAuthoritativeDuration, isHLS: false, isRetry: true)
        }
        dsp.updateHiFiEnhancer(false)
        currentTime = 0
        duration = standbyAuthoritativeDuration ?? Double(nextTrack.seconds)
        lastSecondCounted = 0
        isLoading = false
        isBuffering = false
        isPlaying = true
        currentArtworkImage = nil
        session.playedIds.insert(nextTrack.id)
        let pa = ZSAlgorithm.primaryArtist(nextTrack)
        if !pa.isEmpty {
            session.seedArtists = ([pa] + session.seedArtists.filter { $0 != pa }).prefix(4).map { $0 }
        }

        standbyTrack = nil
        standbyIndex = nil
        standbyStreamMeta = nil
        standbyLoudnessDb = nil
        standbyAuthoritativeDuration = nil

        library.recordTrackPlay(nextTrack)
        saveSession()
        updateLockScreen()
        fetchLockScreenArtwork(for: nextTrack)
        triggerProactivePreload()
    }

    private var upgradedStudioIds = Set<String>()

    private func resolveCached(for track: Track) async throws -> ResolvedStream {
        if let hit = streamCache[track.id], hit.expiresAt > Date() {
            return hit
        }
        let result = try await ZsoundAudioExtractor.shared.resolve(track: track)
        if result.upgraded {
            upgradedStudioIds.insert(track.id)
        }
        if streamCache.count > 180 { streamCache.removeAll(keepingCapacity: true) }
        streamCache[track.id] = result.stream
        return result.stream
    }

    private func resolveCached(videoId: String) async throws -> ResolvedStream {
        if let hit = streamCache[videoId], hit.expiresAt > Date() {
            return hit
        }
        let res = try await ZsoundAudioExtractor.shared.resolve(videoId: videoId)
        if streamCache.count > 180 { streamCache.removeAll(keepingCapacity: true) }
        streamCache[videoId] = res
        return res
    }

    private func prefetchUpcoming(count: Int) {
        guard count > 0, !library.offlineMode else { return }
        for offset in 1...count {
            let idx = index + offset
            guard queue.indices.contains(idx) else { break }
            let upcoming = queue[idx]
            Task {
                _ = try? await resolveCached(for: upcoming)
                let thumb = sizedThumb(upcoming.thumbnail, px: 720)
                if !thumb.isEmpty {
                    _ = await ImageLoader.shared.load(thumb)
                }
            }
        }
    }

    private func prefetchNextTrack() {
        guard let cur = current, prefetchedId != cur.id else { return }
        prefetchedId = cur.id
        if !queue.indices.contains(index + 1) {
            topUpRadioIfNeeded()
            return
        }
        prefetchUpcoming(count: 1)
    }

    private func applySmartShuffle(seed: Track) {
        let baseUpcoming = Array(queue.dropFirst(index + 1))
        guard !baseUpcoming.isEmpty else { return }
        let existing = Set(queue.map(\.id))
        let seedId = seed.id
        Task {
            let recs = await YouTube.buildMix(
                seed: seed,
                profile: library.listenerProfile(session: session),
                recommendationState: library.recommendationState,
                liked: library.likes,
                recent: library.recents,
                mode: library.algoMode,
                limit: 12
            )
            guard shuffle, current?.id == seedId else { return }
            let fresh = recs.filter { !existing.contains($0.id) }
            guard !fresh.isEmpty else { return }
            let interleaved = ZSAlgorithm.interleave(baseUpcoming, with: fresh, every: 4)
            queue = Array(queue.prefix(index + 1)) + interleaved
        }
    }

    private func topUpRadioIfNeeded() {
        guard !isBuildingMix, !library.offlineMode else { return }
        guard let cur = current, library.autoplay, repeatMode == .off else { return }
        guard queue.count - index <= 2 else { return }
        guard !radioLoading, radioSeededId != cur.id else { return }
        radioLoading = true
        radioSeededId = cur.id
        let profile = library.listenerProfile(session: session)
        let liked = library.likes
        let recent = library.recents
        let recState = library.recommendationState
        let mode = library.algoMode
        Task {
            defer { radioLoading = false }
            let list = await YouTube.buildMix(seed: cur, profile: profile, recommendationState: recState, liked: liked, recent: recent, mode: mode, limit: 25)
            let existing = Set(queue.map(\.id))
            let added = list.filter { !existing.contains($0.id) }
            if !added.isEmpty {
                queue.append(contentsOf: added)
            }
        }
    }

    private func loadRadioAndContinue(from track: Track) async {
        if library.offlineMode {
            setPlaying(false)
            return
        }
        if let pending = mixBuildTask {
            _ = await pending.value
            if queue.indices.contains(index + 1) {
                playAt(index + 1)
                return
            }
        }
        let list = await YouTube.buildMix(
            seed: track,
            profile: library.listenerProfile(session: session),
            recommendationState: library.recommendationState,
            liked: library.likes,
            recent: library.recents,
            mode: library.algoMode,
            limit: 25
        )
        let existing = Set(queue.map(\.id))
        let added = list.filter { !existing.contains($0.id) }
        if !added.isEmpty {
            let startIdx = queue.count
            queue.append(contentsOf: added)
            playAt(startIdx)
            return
        }
        setPlaying(false)
    }

    // MARK: - Lock Screen & Session

    private func fetchLockScreenArtwork(for track: Track) {
        if let localCover = offline.localCoverURL(for: track.id),
           let data = try? Data(contentsOf: localCover),
           let img = UIImage(data: data) {
            currentArtworkImage = img
            updateLockScreen()
            return
        }
        guard !library.offlineMode else { return }
        let thumb = sizedThumb(track.thumbnail, px: 544)
        guard !thumb.isEmpty else { return }
        Task {
            if let img = await ImageLoader.shared.load(thumb), current?.id == track.id {
                currentArtworkImage = img
                updateLockScreen()
            }
        }
    }

    private func updateLockScreen() {
        guard let track = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration > 0 ? duration : Double(track.seconds),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? library.playbackSpeed : 0.0,
        ]
        if !track.album.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = track.album
        } else if let src = source?.title {
            info[MPMediaItemPropertyAlbumTitle] = src
        }
        if let img = currentArtworkImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func saveSession() {
        guard !queue.isEmpty, queue.indices.contains(index) else { return }
        let payload = SavedSession(
            queue: Array(queue.prefix(150)),
            index: min(index, 149),
            time: currentTime,
            source: source
        )
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(payload) {
                UserDefaults.standard.set(data, forKey: "zs.session")
            }
        }
    }

    private func restoreSession() {
        guard let data = UserDefaults.standard.data(forKey: "zs.session"),
              let saved = try? JSONDecoder().decode(SavedSession.self, from: data),
              saved.queue.indices.contains(saved.index)
        else { return }
        queue = saved.queue
        index = saved.index
        source = saved.source
        current = saved.queue[saved.index]
        currentTime = saved.time
        duration = Double(saved.queue[saved.index].seconds)
        resumeAtOnFirstPlay = saved.time
        updateLockScreen()
        var toWarm: [Track] = [saved.queue[saved.index]]
        if saved.queue.indices.contains(saved.index + 1) {
            toWarm.append(saved.queue[saved.index + 1])
        }
        prewarm(tracks: toWarm, limit: 2)
    }
}
