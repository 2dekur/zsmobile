// Run by the CI build before cross-compiling for iOS: verifies search, moods, audio quality selection, and LRC lyrics parsing.
import Foundation

func row(_ id: String?, _ title: String, _ meta: String) -> String {
    let data = id.map { "\"playlistItemData\":{\"videoId\":\"\($0)\"}," } ?? ""
    let column = { (s: String) in "{\"musicResponsiveListItemFlexColumnRenderer\":{\"text\":{\"runs\":[{\"text\":\"\(s)\"}]}}}" }
    return "{\"musicResponsiveListItemRenderer\":{\(data)\"flexColumns\":[\(column(title)),\(column(meta))]}}"
}

// 1. Search parser
let searchJSON = "{\"contents\":[\(row("aaaaaaaaaaa", "Allo Doudou", "Niska • Allo Doudou • 2:51")),\(row(nil, "x", "y")),\(row("bbbbbbbbbbb", "Long", "A • B • 1:02:03"))]}"
let tracks = YouTube.parseSearch(try JSONSerialization.jsonObject(with: Data(searchJSON.utf8)))
precondition(tracks == [
    Track(id: "aaaaaaaaaaa", title: "Allo Doudou", artist: "Niska", seconds: 171),
    Track(id: "bbbbbbbbbbb", title: "Long", artist: "A", seconds: 3723),
], "search parser failed: \(tracks)")

// 2. Moods parser
let moodsJSON = """
{
  "contents": {
    "singleColumnBrowseResultsRenderer": {
      "tabs": [{
        "tabRenderer": {
          "content": {
            "sectionListRenderer": {
              "contents": [{
                "gridRenderer": {
                  "header": { "gridHeaderRenderer": { "title": { "runs": [{ "text": "Genres" }] } } },
                  "items": [{
                    "musicNavigationButtonRenderer": {
                      "buttonText": { "runs": [{ "text": "Rap français" }] },
                      "solid": { "leftStripeColor": 4280966128 },
                      "clickCommand": { "browseEndpoint": { "params": "ggMPOg1uX2x4" } }
                    }
                  }]
                }
              }]
            }
          }
        }
      }]
    }
  }
}
"""
let moodGroups = YouTube.parseMoods(try JSONSerialization.jsonObject(with: Data(moodsJSON.utf8)))
precondition(moodGroups.count == 1 && moodGroups[0].title == "Genres", "moods group failed")
precondition(moodGroups[0].items.first?.title == "Rap français" && moodGroups[0].items.first?.params == "ggMPOg1uX2x4", "mood item failed")
precondition(moodGroups[0].items.first?.colorHex == "#2a5bf0", "mood hex failed: \(moodGroups[0].items.first?.colorHex ?? "")")

// 3. Audio quality picker
let sampleStream = ResolvedStream(
    formats: [
        AudioFormat(itag: 139, url: URL(string: "https://example.com/139")!, codec: "AAC", kbps: 48, sampleRate: 22050, contentLength: 1000, isHLS: false),
        AudioFormat(itag: 140, url: URL(string: "https://example.com/140")!, codec: "AAC", kbps: 128, sampleRate: 44100, contentLength: 2000, isHLS: false),
        AudioFormat(itag: 141, url: URL(string: "https://example.com/141")!, codec: "AAC", kbps: 256, sampleRate: 44100, contentLength: 4000, isHLS: false),
    ],
    loudnessDb: -4.2,
    expiresAt: Date().addingTimeInterval(3600)
)
let lowPick = YouTube.pickFormat(from: sampleStream, quality: .low, isCellular: false, isConstrained: false)
precondition(lowPick?.0.itag == 139 && lowPick?.1 == .low, "low quality pick failed")

let normPick = YouTube.pickFormat(from: sampleStream, quality: .normal, isCellular: false, isConstrained: false)
precondition(normPick?.0.itag == 140 && normPick?.1 == .normal, "normal quality pick failed")

let zsPick = YouTube.pickFormat(from: sampleStream, quality: .zs, isCellular: false, isConstrained: false)
precondition(zsPick?.0.itag == 141 && zsPick?.1 == .zs, "zs quality pick failed")

let autoWifi = YouTube.pickFormat(from: sampleStream, quality: .auto, isCellular: false, isConstrained: false)
precondition(autoWifi?.1 == .zs && autoWifi?.0.itag == 141, "auto wifi pick failed")

let autoCell = YouTube.pickFormat(from: sampleStream, quality: .auto, isCellular: true, isConstrained: false)
precondition(autoCell?.1 == .normal && autoCell?.0.itag == 140, "auto cellular pick failed")

let autoConstrained = YouTube.pickFormat(from: sampleStream, quality: .auto, isCellular: true, isConstrained: true)
precondition(autoConstrained?.1 == .low && autoConstrained?.0.itag == 139, "auto constrained pick failed")

// 4. LRC lyrics parser
let lrc = """
[00:15.50]Deuxième ligne
[00:05.00]Première ligne
[00:25.00]
[00:10.25][00:30.00]Refrain
"""
let parsedLrc = LyricsService.parseLRC(lrc)
precondition(parsedLrc.count == 4, "lrc count failed: \(parsedLrc.count)")
precondition(parsedLrc[0].text == "Première ligne" && parsedLrc[0].time == 5.0, "lrc order failed")
precondition(parsedLrc[1].text == "Refrain" && parsedLrc[1].time == 10.25, "lrc multi-stamp failed")
precondition(parsedLrc[2].text == "Deuxième ligne", "lrc line 2 failed")
precondition(parsedLrc[3].text == "Refrain" && parsedLrc[3].time == 30.0, "lrc line 3 failed")

// 5. ZSAlgorithm (PC port)
let keySample = Track(id: "k1", title: "Mélo Décalé (Live) - Remastered", artist: "Tiakola, Leto", seconds: 180)
precondition(ZSAlgorithm.trackKey(keySample) == "melo decale|tiakola", "trackKey failed: \(ZSAlgorithm.trackKey(keySample))")

let seedTrack = Track(id: "s0", title: "Canon", artist: "La Mano 1.9", seconds: 170)
let radioA = [
    Track(id: "r1", title: "Canon (Slowed + Reverb)", artist: "La Mano 1.9", seconds: 200), // variant filtered
    Track(id: "r2", title: "Track Skip", artist: "BadArtist", seconds: 160), // skipped >= 2
    Track(id: "r3", title: "Track A", artist: "Artiste A", seconds: 170),
    Track(id: "r4", title: "Track A2", artist: "Artiste A", seconds: 175),
    Track(id: "r5", title: "Track B", artist: "Artiste B", seconds: 180),
]
let radioB = [
    Track(id: "r5", title: "Track B", artist: "Artiste B", seconds: 180), // consensus boost
    Track(id: "r6", title: "Track C", artist: "Artiste C", seconds: 190),
]
let prof = ListenerProfile(
    likedArtists: ["artiste b"],
    knownArtists: ["artiste b"],
    recentIds: [],
    skippedTracks: ["r2": 2],
    skippedArtists: [:]
)
let mix = ZSAlgorithm.buildMix(seed: seedTrack, radios: [radioA, radioB], profile: prof, mode: .balanced, limit: 10)
precondition(!mix.contains(where: { $0.id == "r1" || $0.id == "r2" }), "buildMix filter failed")
precondition(mix.first?.id == "r5", "buildMix ranking/consensus failed: \(mix.map(\.id))")
// Artist gap >= 2 in balanced mode: r3 and r4 (both Artiste A) should be separated by r6 (Artiste C)
if let i3 = mix.firstIndex(where: { $0.id == "r3" }), let i4 = mix.firstIndex(where: { $0.id == "r4" }) {
    precondition(abs(i4 - i3) >= 2, "buildMix artist gap failed")
}

let interleaved = ZSAlgorithm.interleave([1, 2, 3, 4, 5], with: [99], every: 4)
precondition(interleaved == [1, 2, 3, 4, 99, 5], "interleave failed: \(interleaved)")

let now = Date()
let log = [
    PlayRecord(track: seedTrack, at: now, secs: 120),
    PlayRecord(track: seedTrack, at: now, secs: 120),
    PlayRecord(track: seedTrack, at: now, secs: 120),
    PlayRecord(track: Track(id: "short", title: "Skip", artist: "X", seconds: 200), at: now, secs: 5),
]
precondition(ZSAlgorithm.onRepeat(log: log, now: now).map(\.id) == ["s0"], "onRepeat failed")
let summary = ZSAlgorithm.summarize(log: log, since: now.addingTimeInterval(-60))
precondition(summary.plays == 3 && summary.minutes == 6, "summarize failed: \(summary)")
precondition(ZSAlgorithm.zsMixSeeds(log: log, liked: [], recent: [], now: now).map(\.id) == ["s0"], "zsMixSeeds failed")

// 6. ZSAlgorithm v2 (Spotify-grade taste profile, co-listening graph, Discover Weekly, session rerank)
let featTrack = Track(id: "ft1", title: "Collab (feat. Niska)", artist: "Tiakola, Leto & SDM", seconds: 190)
let extracted = ZSAlgorithm.allArtists(featTrack)
precondition(extracted == ["tiakola", "leto", "sdm", "niska"], "allArtists failed: \(extracted)")

let tasteRecentTrack = Track(id: "tr1", title: "Hit Recent", artist: "Artiste Recent", seconds: 200)
let tasteOldTrack = Track(id: "tr2", title: "Hit Old", artist: "Artiste Old", seconds: 200)
let tasteSkipTrack = Track(id: "tr3", title: "Skip Track", artist: "Artiste Skip", seconds: 200)
let tasteCoTrack = Track(id: "tr4", title: "Co Listen", artist: "Artiste Graph", seconds: 200)
let dislikedTrack = Track(id: "bad1", title: "Disliked", artist: "Artiste Bad", seconds: 180)

let tasteLog = [
    PlayRecord(track: tasteRecentTrack, at: now.addingTimeInterval(-2 * 86_400), secs: 190),
    PlayRecord(track: tasteCoTrack, at: now.addingTimeInterval(-2 * 86_400 + 300), secs: 185),
    PlayRecord(track: tasteOldTrack, at: now.addingTimeInterval(-60 * 86_400), secs: 120),
    PlayRecord(track: tasteSkipTrack, at: now.addingTimeInterval(-86_400), secs: 6),
]
let tasteProfile = ZSAlgorithm.buildTasteProfile(
    log: tasteLog,
    likes: [tasteRecentTrack],
    playlists: [],
    saved: [],
    recents: [],
    skippedTracks: ["tr3": 1],
    skippedArtists: ["artiste skip": 1],
    dislikedTrackIds: [dislikedTrack.id],
    now: now
)
let affRecent = tasteProfile.artistAffinity["artiste recent"] ?? 0
let affOld = tasteProfile.artistAffinity["artiste old"] ?? 0
let affSkip = tasteProfile.artistAffinity["artiste skip"] ?? 0
precondition(affRecent > affOld && affOld > affSkip, "taste time-decay/skip failed: \(affRecent) vs \(affOld) vs \(affSkip)")
precondition((tasteProfile.artistGraph["artiste recent"]?["artiste graph"] ?? 0) > 0, "artistGraph co-listening edge failed")
precondition(tasteProfile.dislikedTrackIds.contains("bad1"), "dislikedTrackIds missing")

var mixProf = tasteProfile
mixProf.session = SessionContext(boostedArtists: ["artiste graph"], penalizedArtists: ["artiste penalise"], playedIds: ["played1"], seedArtists: ["artiste recent"])
let candPlayed = Track(id: "played1", title: "Deja Lu", artist: "Artiste Graph", seconds: 180)
let candDisliked = Track(id: "bad1", title: "Non Merci", artist: "Artiste Graph", seconds: 180)
let candPenalized = Track(id: "pen1", title: "Penalized", artist: "Artiste Penalise", seconds: 180)
let candBoosted = Track(id: "bst1", title: "Boosted", artist: "Artiste Graph", seconds: 180)
let mixV2 = ZSAlgorithm.buildMix(
    seed: tasteRecentTrack,
    radios: [[candPlayed, candDisliked, candPenalized, candBoosted]],
    profile: mixProf,
    mode: .balanced,
    limit: 10
)
precondition(!mixV2.contains(where: { $0.id == "played1" || $0.id == "bad1" }), "buildMix v2 hard filter failed")
precondition(mixV2.first?.id == "bst1", "buildMix v2 session boost/penalty failed: \(mixV2.map(\.id))")

let dw = ZSAlgorithm.buildDiscoverWeekly(
    radios: [[
        tasteRecentTrack, // excluded
        Track(id: "dw1", title: "New A1", artist: "New Artist A", seconds: 180),
        Track(id: "dw2", title: "New A2", artist: "New Artist A", seconds: 180), // same artist
        Track(id: "dw3", title: "New B1", artist: "Artiste Graph", seconds: 180),
    ]],
    profile: tasteProfile,
    excludedIds: Set([tasteRecentTrack.id]),
    limit: 10,
    weekSeed: 202650
)
precondition(!dw.contains(where: { $0.id == tasteRecentTrack.id }), "discoverWeekly excluded track failed")
let dwArtists = dw.map(ZSAlgorithm.primaryArtist)
precondition(Set(dwArtists).count == dwArtists.count, "discoverWeekly unique artist rule failed")

let reranked = ZSAlgorithm.rerankRemainingQueue([candPenalized, candDisliked, candBoosted], profile: mixProf)
precondition(reranked.map(\.id) == ["bst1", "pen1"], "rerankRemainingQueue failed: \(reranked.map(\.id))")

let clusters = ZSAlgorithm.zsMixClusters(profile: tasteProfile, log: tasteLog, liked: [tasteRecentTrack], recent: [tasteCoTrack], now: now, count: 4)
precondition(clusters.first?.relatedArtistNames.contains("Artiste Graph") == true, "zsMixClusters graph pairing failed")

precondition(ZSAlgorithm.isVariantTitle("MMA (Lyrics)"), "variantRegex failed on Lyrics")
precondition(ZSAlgorithm.isVariantTitle("MMA (TikTok Version)"), "variantRegex failed on TikTok")
precondition(!ZSAlgorithm.isVariantTitle("MMA") && !ZSAlgorithm.isVariantTitle("Mélo Décalé"), "variantRegex false positive on studio title")

let fmtCustomUA = AudioFormat(itag: 140, url: URL(string: "https://example.com/140")!, codec: "AAC", kbps: 128, sampleRate: 44100, contentLength: 2000, isHLS: false, userAgent: "CustomUA/1.0")
precondition(fmtCustomUA.userAgent == "CustomUA/1.0" && sampleStream.formats[0].userAgent == "", "AudioFormat userAgent failed")

// 7. ZSEqualizerDSP & Equal-Power Crossfade
let sr = 44100.0
let frameCount = 2048
func rms(_ buf: [Float]) -> Double {
    let sum = buf.dropFirst(256).reduce(0.0) { $0 + Double($1) * Double($1) }
    return sqrt(sum / Double(buf.count - 256))
}
func sineWave(freq: Double, amp: Float = 0.25, phaseOffset: Double = 0.0) -> [Float] {
    (0..<frameCount).map { i in amp * Float(sin(2.0 * Double.pi * freq * Double(i) / sr + phaseOffset)) }
}

var flatL = sineWave(freq: 440)
var flatR = sineWave(freq: 440)
let origRMS440 = rms(flatL)
let flatCoeffs = ZSEqualizerDSP.computeAll(bandsDb: [0, 0, 0, 0, 0, 0], bassBoostDb: 0, sampleRate: sr)
var stL1 = BiquadChannelState()
var stR1 = BiquadChannelState()
flatL.withUnsafeMutableBufferPointer { lPtr in
    flatR.withUnsafeMutableBufferPointer { rPtr in
        ZSEqualizerDSP.processStereo(
            left: lPtr.baseAddress!,
            right: rPtr.baseAddress!,
            frameCount: frameCount,
            coeffs: flatCoeffs,
            preamp: 1.0,
            eqEnabled: true,
            mono: false,
            stateL: &stL1,
            stateR: &stR1
        )
    }
}
precondition(abs(rms(flatL) - origRMS440) / origRMS440 < 0.01, "Flat EQ should preserve RMS within 1%")

var bassL = sineWave(freq: 60, amp: 0.2)
var bassR = sineWave(freq: 60, amp: 0.2)
let origRMS60 = rms(bassL)
let bassCoeffs = ZSEqualizerDSP.computeAll(bandsDb: [8, 0, 0, 0, 0, 0], bassBoostDb: 4, sampleRate: sr)
var stL2 = BiquadChannelState()
var stR2 = BiquadChannelState()
bassL.withUnsafeMutableBufferPointer { lPtr in
    bassR.withUnsafeMutableBufferPointer { rPtr in
        ZSEqualizerDSP.processStereo(
            left: lPtr.baseAddress!,
            right: rPtr.baseAddress!,
            frameCount: frameCount,
            coeffs: bassCoeffs,
            preamp: 1.0,
            eqEnabled: true,
            mono: false,
            stateL: &stL2,
            stateR: &stR2
        )
    }
}
precondition(rms(bassL) > origRMS60 * 1.4, "Bass boost should significantly boost 60 Hz RMS")

var monoL = sineWave(freq: 300, amp: 0.4)
var monoR = sineWave(freq: 500, amp: 0.2)
var stL3 = BiquadChannelState()
var stR3 = BiquadChannelState()
monoL.withUnsafeMutableBufferPointer { lPtr in
    monoR.withUnsafeMutableBufferPointer { rPtr in
        ZSEqualizerDSP.processStereo(
            left: lPtr.baseAddress!,
            right: rPtr.baseAddress!,
            frameCount: frameCount,
            coeffs: flatCoeffs,
            preamp: 1.0,
            eqEnabled: false,
            mono: true,
            stateL: &stL3,
            stateR: &stR3
        )
    }
}
for i in 0..<frameCount {
    precondition(abs(monoL[i] - monoR[i]) < 1e-6, "Mono folddown mismatch at \(i)")
}

for t in [0.0, 0.25, 0.5, 0.75, 1.0] {
    let (outG, inG) = ZSEqualizerDSP.equalPowerCrossfade(progress: t)
    let power = Double(outG * outG + inG * inG)
    precondition(abs(power - 1.0) < 0.001, "Equal-power crossfade power sum failed at \(t): \(power)")
}

// 8. ZSEditorial branding & RecentSearchItem persistence checks
let plVibes = CollectionItem(id: "RDCLAK5uy_abc", kind: .playlist, title: "Bonnes vibes", subtitle: "YouTube Music")
let plAutumn = CollectionItem(id: "VLRDCLAK5uy_def", kind: .playlist, title: "Brise d'automne", subtitle: "Playlist · Auto-generated by YouTube")
let plCustom = CollectionItem(id: "PL12345", kind: .playlist, title: "Chill Rap", subtitle: "")
let album = CollectionItem(id: "MPREb_123", kind: .album, title: "Bonnes vibes", subtitle: "Artist · 2025")
precondition(plVibes.isEditorialZS && plVibes.zsDisplayTitle == "ZS Good Vibes", "Expected ZS Good Vibes")
precondition(plAutumn.isEditorialZS && plAutumn.zsDisplayTitle == "ZS Automne", "Expected ZS Automne")
precondition(plCustom.isEditorialZS && plCustom.zsDisplayTitle == "ZS · Chill Rap", "Expected ZS · Chill Rap")
precondition(!album.isEditorialZS && album.zsDisplayTitle == "Bonnes vibes", "Albums must keep original title")
precondition(ZSEditorial.cleanSubtitle("YouTube Music · Mix") == "Sélection ZS · Mix", "Clean subtitle failed")
precondition(ZSEditorial.brandShelfTitle("Bonnes vibes") == "ZS Good Vibes", "Shelf Bonnes vibes mismatch")
precondition(ZSEditorial.brandShelfTitle("100% hits") == "ZS Hits", "Shelf 100% hits mismatch")
precondition(ZSEditorial.brandShelfTitle("Brise d'automne") == "ZS Automne", "Shelf Brise d'automne mismatch")
precondition(ZSEditorial.brandShelfTitle("Artistes") == "Artistes", "Artistes shelf title must stay unchanged")

let sampleRecentTrack = Track(id: "trk123", title: "Mélo Décalé", artist: "Tiakola", seconds: 156)
let searchItems = [
    RecentSearchItem(track: sampleRecentTrack),
    RecentSearchItem(collection: plVibes),
    RecentSearchItem(query: "Damso"),
]
let encodedSearch = try JSONEncoder().encode(searchItems)
let decodedSearch = try JSONDecoder().decode([RecentSearchItem].self, from: encodedSearch)
precondition(decodedSearch.count == 3, "RecentSearchItem count mismatch")
precondition(decodedSearch[0].kind == .track && decodedSearch[0].track?.id == "trk123", "Track search item mismatch")
precondition(decodedSearch[1].kind == .collection && decodedSearch[1].collection?.id == "RDCLAK5uy_abc", "Collection search item mismatch")
precondition(decodedSearch[2].kind == .query && decodedSearch[2].query == "Damso", "Query search item mismatch")

// 9. Multi-artist parser checks
precondition(ArtistParser.splitArtistNames("KARDO, 3robi, X WAVE") == ["KARDO", "3robi", "X WAVE"], "Comma split failed")
precondition(ArtistParser.splitArtistNames("Gazo x Tiakola") == ["Gazo", "Tiakola"], "x split failed")
precondition(ArtistParser.splitArtistNames("Tiakola feat. Hamza & SDM") == ["Tiakola", "Hamza", "SDM"], "feat/& split failed")
let multiArtistTrack = Track(id: "m1", title: "Demo", artist: "KARDO, 3robi, X WAVE", artistId: "UC1")
precondition(multiArtistTrack.resolvedArtists.map(\.name) == ["KARDO", "3robi", "X WAVE"], "resolvedArtists fallback failed")
precondition(multiArtistTrack.resolvedArtists.first?.browseId == "UC1", "Primary artistId should stay attached to first artist")
let structuredTrack = Track(
    id: "m2",
    title: "Structured",
    artist: "Artist A, Artist B",
    artistId: "UC_A",
    artists: [TrackArtist(name: "Artist A", browseId: "UC_A"), TrackArtist(name: "Artist B", browseId: "UC_B")]
)
precondition(structuredTrack.resolvedArtists.count == 2 && structuredTrack.resolvedArtists[1].browseId == "UC_B", "Structured artists must preserve browseId")

// 10. RecommendationEngine scoring, decay & 60/40 smart mix checks
var recState = RecommendationState()
let recNow = Date()
let likedTrack = Track(id: "rec_like", title: "Track A", artist: "ArtistAlpha", seconds: 180)
let listenTrack = Track(id: "rec_listen", title: "Track B", artist: "ArtistBeta", seconds: 200)
let skipTrack = Track(id: "rec_skip", title: "Track C", artist: "ArtistGamma", seconds: 210)
RecommendationEngine.recordLike(track: likedTrack, liked: true, state: &recState, now: recNow)
RecommendationEngine.recordFullListen(track: listenTrack, state: &recState, now: recNow)
RecommendationEngine.recordEarlySkip(track: skipTrack, state: &recState, now: recNow)
precondition(abs((recState.artistScores["artistalpha"] ?? 0) - 3.0) < 0.01, "Like weight should be +3.0")
precondition(abs((recState.artistScores["artistbeta"] ?? 0) - 2.0) < 0.01, "Full listen weight should be +2.0")
precondition(abs((recState.artistScores["artistgamma"] ?? 0) - (-2.0)) < 0.01, "Early skip weight should be -2.0")
let agedScore = RecommendationEngine.effectiveArtistScore("artistalpha", state: recState, now: recNow.addingTimeInterval(21 * 86_400))
precondition(agedScore > 1.4 && agedScore < 1.6, "21-day half-life decay mismatch: \(agedScore)")

let fam1 = Track(id: "f1", title: "F1", artist: "ArtistAlpha", seconds: 180)
let fam2 = Track(id: "f2", title: "F2", artist: "ArtistBeta", seconds: 180)
let fam3 = Track(id: "f3", title: "F3", artist: "ArtistAlpha", seconds: 180)
let disc1 = Track(id: "d1", title: "D1", artist: "NewOne", seconds: 180)
let disc2 = Track(id: "d2", title: "D2", artist: "NewTwo", seconds: 180)
let baseProfile = ListenerProfile(likedArtists: ["artistalpha"], knownArtists: ["artistalpha", "artistbeta"], recentIds: [], skippedTracks: [:], skippedArtists: [:])
let smartMix = RecommendationEngine.buildSmartMix(
    candidates: [likedTrack, fam1, fam2, fam3, disc1, disc2],
    seed: nil,
    state: recState,
    profile: baseProfile,
    limit: 5,
    now: recNow
)
precondition(!smartMix.isEmpty && !smartMix.contains(where: { $0.id == "rec_listen" }), "Anti-repeat should exclude recently listened track")
for i in 1..<smartMix.count {
    let prevA = ZSAlgorithm.primaryArtist(smartMix[i - 1])
    let curA = ZSAlgorithm.primaryArtist(smartMix[i])
    if prevA == curA {
        preconditionFailure("Two consecutive tracks by same artist in smartMix: \(prevA)")
    }
}

// 11. Offline models & formatting checks
precondition(formatStorageBytes(0) == "0 Mo", "formatStorageBytes(0) failed")
precondition(formatStorageBytes(5_242_880) == "5,0 Mo", "formatStorageBytes(5MB) failed: \(formatStorageBytes(5_242_880))")
precondition(formatStorageBytes(1_610_612_736) == "1,50 Go", "formatStorageBytes(1.5GB) failed: \(formatStorageBytes(1_610_612_736))")
let offlineLyrics = LyricsResult(synced: [LyricLine(id: 0, time: 1.5, text: "Test")], plain: "Test")
let offlineEntry = OfflineTrackEntry(
    track: likedTrack,
    audioFileName: "rec_like.m4a",
    coverFileName: "rec_like.cover.jpg",
    lyricsFileName: "rec_like.lyrics.json",
    codec: "AAC",
    kbps: 256,
    sampleRate: 44100,
    qualityRaw: AudioQuality.zs.rawValue,
    audioBytes: 3_500_000,
    coverBytes: 50_000,
    lyricsBytes: 1_200
)
precondition(offlineEntry.totalBytes == 3_551_200, "OfflineTrackEntry totalBytes failed")
let offlineIndex = OfflineLibraryIndex(schemaVersion: 1, entries: [offlineEntry])
let encOffline = try JSONEncoder().encode(offlineIndex)
let decOffline = try JSONDecoder().decode(OfflineLibraryIndex.self, from: encOffline)
precondition(decOffline.entries.count == 1 && decOffline.entries[0].id == "rec_like", "OfflineLibraryIndex round-trip failed")
let encLyrics = try JSONEncoder().encode(offlineLyrics)
let decLyrics = try JSONDecoder().decode(LyricsResult.self, from: encLyrics)
precondition(decLyrics.synced?.first?.text == "Test", "LyricsResult Codable round-trip failed")

// 12. DiscographyHelper & ArtistPage classification
let curYr = Calendar.current.component(.year, from: Date())
precondition(DiscographyHelper.extractYear(from: "Single • 2026") == 2026, "extractYear failed")
let featTrackSample = Track(id: "ft1", title: "Ciel", artist: "Damso, Hamza", artistId: "UC1", seconds: 190)
precondition(DiscographyHelper.isFeatTrack(featTrackSample), "isFeatTrack failed")
let dummyArtistPage = ArtistPage(
    id: "UC1",
    name: "Damso",
    subtitle: "5M abonnés",
    thumbnail: "",
    radioVideoId: nil,
    radioPlaylistId: nil,
    topSongs: [featTrackSample],
    shelves: [
        Shelf(title: "Singles", collections: [CollectionItem(id: "MPRE1", kind: .album, title: "Sortie", subtitle: "Single · \(curYr)")]),
        Shelf(title: "Albums", collections: [CollectionItem(id: "MPRE2", kind: .album, title: "QALF", subtitle: "Album · 2021")]),
    ]
)
let catResult = DiscographyHelper.categorize(artist: dummyArtistPage)
precondition(catResult.latestRelease?.id == "MPRE1", "latestRelease failed")
precondition(catResult.albumsAndEPs.count == 1 && catResult.singles.count == 1, "discog split failed")
precondition(catResult.featTracks.count == 1, "featTracks failed")
let yrGroups = DiscographyHelper.byYear(catResult.albumsAndEPs + catResult.singles)
precondition(yrGroups.first?.yearLabel == "\(curYr)", "byYear ordering failed")

// 13. PlaylistTransferParser (CSV, M3U, JSON, Provider links)
let csvSample = "\u{FEFF}Track Name,Artist Name(s),Duration (ms)\n\"Bolide Noir\",\"Central Cee, JRK 19\",182000\n\"Bande Organisée\";Jul;356000\n"
let csvDraft = PlaylistTransferParser.parseCSV(csvSample, defaultName: "Export")
precondition(csvDraft.tracks.count == 2 && csvDraft.tracks[0].title == "Bolide Noir" && csvDraft.tracks[0].durationSeconds == 182, "CSV import failed: \(csvDraft.tracks)")

let m3uSample = """
#EXTM3U
#PLAYLIST:Rap FR
#EXTINF:215,Ninho - Jefe
https://example.com/jefe
"""
let m3uDraft = PlaylistTransferParser.parseM3U(m3uSample)
precondition(m3uDraft.name == "Rap FR" && m3uDraft.tracks.count == 1 && m3uDraft.tracks[0].artist == "Ninho" && m3uDraft.tracks[0].title == "Jefe", "M3U import failed")

let exportURL = try PlaylistExporter.exportJSON(
    playlists: [LocalPlaylist(id: "pl1", title: "Ma Liste", tracks: [featTrackSample], createdAt: Date())],
    likes: [likedTrack]
)
let exportedData = try Data(contentsOf: exportURL)
let parsedBundle = PlaylistTransferParser.parseJSON(exportedData)
precondition(parsedBundle.count == 1 && parsedBundle[0].name == "Ma Liste" && parsedBundle[0].tracks.count == 1, "JSON export/import round-trip failed")

precondition(PlaylistLinkImporter.detectProviderAndId("https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M")?.provider == .spotify, "Spotify link detection failed")
precondition(PlaylistLinkImporter.detectProviderAndId("https://www.deezer.com/fr/playlist/908622995")?.provider == .deezer, "Deezer link detection failed")
precondition(PlaylistLinkImporter.detectProviderAndId("https://music.apple.com/fr/playlist/hits/pl.12345")?.provider == .appleMusic, "Apple Music link detection failed")

// 14. Feature extraction, clean collection subtitles & radar freshness rules (v0.0.10.1)
precondition(ArtistParser.extractFeaturedArtists(fromTitle: "Hans Kazan 2.0 (avec Leto et La Mano 1.9)") == ["Leto", "La Mano 1.9"], "extractFeaturedArtists failed")
let featHans = Track(id: "hk1", title: "Hans Kazan 2.0 (avec Leto et La Mano 1.9)", artist: "Dopebwoy", artistId: "UCdope", seconds: 195)
precondition(featHans.resolvedArtists.map(\.name) == ["Dopebwoy", "Leto", "La Mano 1.9"], "Track resolvedArtists title feats failed: \(featHans.resolvedArtists.map(\.name))")
let colSingle26 = CollectionItem(id: "MPREs1", kind: .album, title: "Hans Kazan 2.0", subtitle: "Single · 2026")
precondition(colSingle26.displaySubtitle == "Single · 2026", "displaySubtitle should not duplicate Album · Single: \(colSingle26.displaySubtitle)")
precondition(DiscographyHelper.releaseTypeLabel(for: colSingle26) == "Single", "releaseTypeLabel failed")
precondition(DiscographyHelper.relativeDateLabel(from: Date(), year: 2026) == "Sorti aujourd'hui", "relativeDateLabel today failed")
let old2022Date = Calendar.current.date(byAdding: .year, value: -4, to: Date())!
precondition(!DiscographyHelper.isWithinFreshnessWindow(date: old2022Date, year: 2022, maxDays: 30), "2022 release must fail freshness filter")
precondition(!DiscographyHelper.isWithinFreshnessWindow(date: nil, year: 2022, maxDays: 30), "Undated 2022 release must fail freshness filter")
precondition(DiscographyHelper.isWithinFreshnessWindow(date: Date(), year: curYr, maxDays: 30), "Today release must pass freshness filter")

// 15. Studio Audio Filter (ATV vs OMV Clip Officiel) & Top Result Song parsing (v0.0.10.2)
precondition(AudioVersionFilter.isClipTitle("Hans Kazan 2.0 (Clip Officiel)"), "isClipTitle failed on Clip Officiel")
precondition(AudioVersionFilter.isClipTitle("Track (Official Music Video)"), "isClipTitle failed on Official Music Video")
precondition(!AudioVersionFilter.isClipTitle("Hans Kazan 2.0 (Official Audio)"), "isClipTitle false positive on Official Audio")
precondition(AudioVersionFilter.cleanTitle("Hans Kazan 2.0 (Clip Officiel)") == "Hans Kazan 2.0", "cleanTitle failed")

let clipVer = Track(
    id: "clip1",
    title: "Hans Kazan 2.0 (Clip Officiel)",
    artist: "Dopebwoy",
    album: "",
    seconds: 195,
    thumbnail: "https://i.ytimg.com/vi/clip1/hqdefault.jpg",
    isMusicVideo: true
)
let studioVer = Track(
    id: "atv1",
    title: "Hans Kazan 2.0",
    artist: "Dopebwoy",
    album: "Hans Kazan 2.0",
    albumId: "MPREs1",
    seconds: 195,
    thumbnail: "https://lh3.googleusercontent.com/art1=w544-h544",
    isMusicVideo: false
)
let rankedVer = AudioVersionFilter.filterAndRankStudio([clipVer, studioVer], query: "Hans Kazan 2.0")
precondition(rankedVer.count == 1 && rankedVer.first?.id == "atv1", "filterAndRankStudio should pick ATV studio over OMV clip: \(rankedVer.map(\.id))")

let cardSongJSON = """
{
  "contents": {
    "tabbedSearchResultsRenderer": {
      "tabs": [{
        "tabRenderer": {
          "content": {
            "sectionListRenderer": {
              "contents": [{
                "musicCardShelfRenderer": {
                  "title": {
                    "runs": [{
                      "text": "Nouveau Son",
                      "navigationEndpoint": {
                        "watchEndpoint": {
                          "videoId": "newVid99",
                          "watchEndpointMusicSupportedConfigs": {
                            "watchEndpointMusicConfig": { "musicVideoType": "MUSIC_VIDEO_TYPE_ATV" }
                          }
                        }
                      }
                    }]
                  },
                  "subtitle": { "runs": [{ "text": "Artiste Test" }] }
                }
              }]
            }
          }
        }
      }]
    }
  }
}
"""
let parsedCardAll = YouTube.parseSearchAll(try JSONSerialization.jsonObject(with: Data(cardSongJSON.utf8)))
precondition(parsedCardAll.topSong?.id == "newVid99" && parsedCardAll.topSong?.isMusicVideo == false, "parseSearchAll topSong extraction failed")

// 16. Core query extraction & remix/yt3 studio prioritization (v0.0.10.3)
let coreQ = AudioVersionFilter.coreSearchQuery("hans kazan le remix avec leto et la mano")
precondition(coreQ == "hans kazan leto la mano", "coreSearchQuery failed: \(coreQ ?? "nil")")
let russRemix = Track(
    id: "6SvQqnP7LcI",
    title: "Hans Kazan (Remix) (avec Russ Millions et ArrDee)",
    artist: "Dopebwoy",
    album: "Hans Kazan",
    albumId: "MPREb_EIzlKYtfmU3",
    seconds: 148,
    thumbnail: "https://yt3.googleusercontent.com/art=w544-h544",
    isMusicVideo: false
)
let reyukUgc = Track(
    id: "pSQa-HOYXMU",
    title: "Hans Kazan ft. LaMano1.9 , Leto (REMIX)",
    artist: "Reyuk",
    seconds: 148,
    thumbnail: "https://i.ytimg.com/vi/pSQa-HOYXMU/hqdefault.jpg",
    isMusicVideo: true
)
let hans20Atv = Track(
    id: "v-cmwrv4gSE",
    title: "Hans Kazan 2.0 (avec Leto et La Mano 1.9)",
    artist: "Dopebwoy",
    album: "Hans Kazan",
    albumId: "MPREb_EIzlKYtfmU3",
    seconds: 148,
    thumbnail: "https://yt3.googleusercontent.com/art2=w544-h544",
    isMusicVideo: false
)
let rankedHK = AudioVersionFilter.filterAndRankStudio([reyukUgc, russRemix, hans20Atv], query: "hans kazan le remix avec leto et la mano")
precondition(rankedHK.first?.id == "v-cmwrv4gSE", "Hans Kazan 2.0 ATV must rank #1 over UGC and Russ remix: \(rankedHK.map(\.id))")
precondition(!rankedHK.contains(where: { $0.id == "pSQa-HOYXMU" }), "Reyuk UGC clip should be filtered out")

// 17. OLED Metadata, Strict Release Dates, Collab Dedup & Lossless Bitrate Routing (v0.0.10.4)
let mergedCollab = ArtistParser.merge([
    [TrackArtist(name: "PLK & Hamza", browseId: nil)],
    [TrackArtist(name: "Hamza", browseId: "UC_HAMZA")],
])
precondition(mergedCollab.map(\.name) == ["PLK", "Hamza"] && mergedCollab[1].browseId == "UC_HAMZA", "ArtistParser.merge collab dedup failed: \(mergedCollab)")

let calCheck = Calendar.current
let todayRef = Date()
let yesterdayRef = calCheck.date(byAdding: .day, value: -1, to: todayRef)!
let threeDaysAgoRef = calCheck.date(byAdding: .day, value: -3, to: todayRef)!
precondition(DiscographyHelper.isReleasedToday(date: todayRef, subtitle: "", now: todayRef), "isReleasedToday must match exact today")
precondition(!DiscographyHelper.isReleasedToday(date: yesterdayRef, subtitle: "", now: todayRef), "isReleasedToday must reject yesterday")
precondition(!DiscographyHelper.isReleasedToday(date: threeDaysAgoRef, subtitle: "", now: todayRef), "isReleasedToday must reject 3 days ago")
precondition(!DiscographyHelper.isReleasedToday(date: nil, subtitle: "Single · 2026", now: todayRef), "isReleasedToday must reject undated Single 2026")
precondition(DiscographyHelper.isRecentDrop(subtitle: "Single · 2026", year: curYr, isTopItem: true, now: todayRef) == .none, "Undated current-year single must not get fake today/new badge")
precondition(DiscographyHelper.relativeDateLabel(from: yesterdayRef, year: curYr, now: todayRef) == "Sorti hier", "relativeDateLabel yesterday failed")
let rel3 = DiscographyHelper.relativeDateLabel(from: threeDaysAgoRef, year: curYr, now: todayRef)
precondition(rel3 == "Sorti vendredi" || rel3 == "Sorti il y a 3 jours", "relativeDateLabel 3 days failed: \(rel3)")

let losslessStream = ResolvedStream(
    formats: [
        AudioFormat(itag: 140, url: URL(string: "https://example.com/140")!, codec: "AAC", kbps: 130, sampleRate: 44100, contentLength: 2000, isHLS: false),
        AudioFormat(itag: 141, url: URL(string: "https://example.com/141")!, codec: "AAC", kbps: 256, sampleRate: 48000, contentLength: 4000, isHLS: false),
        AudioFormat(itag: 901, url: URL(string: "https://example.com/flac")!, codec: "FLAC", kbps: 1411, sampleRate: 48000, contentLength: 18000, isHLS: false, bitDepth: 24),
    ],
    loudnessDb: -3.0,
    expiresAt: Date().addingTimeInterval(3600)
)
let pickedLossless = YouTube.pickFormat(from: losslessStream, quality: .zs, isCellular: false, isConstrained: false)
precondition(pickedLossless?.0.codec == "FLAC" && pickedLossless?.0.bitDepth == 24, "ZS Quality must prioritize lossless FLAC over AAC")

let noFlacStream = ResolvedStream(
    formats: [
        AudioFormat(itag: 140, url: URL(string: "https://example.com/140")!, codec: "AAC", kbps: 130, sampleRate: 44100, contentLength: 2000, isHLS: false),
        AudioFormat(itag: 141, url: URL(string: "https://example.com/141")!, codec: "AAC", kbps: 256, sampleRate: 48000, contentLength: 4000, isHLS: false),
    ],
    loudnessDb: -3.0,
    expiresAt: Date().addingTimeInterval(3600)
)
let pickedHighAAC = YouTube.pickFormat(from: noFlacStream, quality: .zs, isCellular: false, isConstrained: false)
precondition(pickedHighAAC?.0.itag == 141 && pickedHighAAC?.0.kbps == 256, "ZS Quality must pick 256 kbps over 130 kbps")

let flacMeta = StreamMeta(requestedQuality: .zs, effectiveQuality: .zs, codec: "FLAC", kbps: 1411, sampleRate: 48000, itag: 901, loudnessDb: nil, networkLabel: "Wi-Fi", bitDepth: 24)
precondition(flacMeta.honestBadgeText == "FLAC · 24-bit / 48 kHz", "honestBadgeText lossless failed: \(flacMeta.honestBadgeText)")
let aacMeta = StreamMeta(requestedQuality: .zs, effectiveQuality: .zs, codec: "AAC", kbps: 256, sampleRate: 48000, itag: 141, loudnessDb: nil, networkLabel: "Wi-Fi")
precondition(aacMeta.honestBadgeText == "AAC 256 kbps · 48 kHz", "honestBadgeText AAC failed: \(aacMeta.honestBadgeText)")

// 18. Liquid Glass v0.0.10.5: AudioExtractor bestaudio, strict deduplication & Friday week key
let dupClip = Track(id: "d-clip", title: "Vampire (Clip officiel)", artist: "Favé", seconds: 181, thumbnail: "https://i.ytimg.com/vi/d-clip/hqdefault.jpg", isMusicVideo: true)
let dupViz = Track(id: "d-viz", title: "Vampire (Visualizer)", artist: "Favé", seconds: 182, thumbnail: "https://i.ytimg.com/vi/d-viz/hqdefault.jpg", isMusicVideo: false)
let dupLyrics = Track(id: "d-lyr", title: "Vampire (Lyrics)", artist: "Favé", seconds: 180, thumbnail: "https://i.ytimg.com/vi/d-lyr/hqdefault.jpg", isMusicVideo: false)
let dupOfficial = Track(id: "d-off", title: "Vampire", artist: "Favé", album: "Vampire - Single", seconds: 181, thumbnail: "https://lh3.googleusercontent.com/cover=w544-h544", isMusicVideo: false)
let dedupedVamp = AudioVersionFilter.deduplicateTracks([dupClip, dupViz, dupLyrics, dupOfficial], preserveOrder: true)
precondition(dedupedVamp.count == 1 && dedupedVamp[0].id == "d-off" && dedupedVamp[0].title == "Vampire", "Strict dedup failed: \(dedupedVamp)")

let dupAltDur = Track(id: "d-live", title: "Vampire", artist: "Favé", album: "Vampire Live", seconds: 215, thumbnail: "https://lh3.googleusercontent.com/cover2=w544-h544", isMusicVideo: false)
let dedupedKeepDiff = AudioVersionFilter.deduplicateTracks([dupOfficial, dupAltDur], preserveOrder: true)
precondition(dedupedKeepDiff.count == 2, "Tracks differing by > 3s must be preserved separately")

let cleanedLyricsTitle = AudioVersionFilter.cleanTitle("Fin Décembre (Lyrics)")
precondition(cleanedLyricsTitle == "Fin Décembre", "cleanTitle failed on (Lyrics): \(cleanedLyricsTitle)")
precondition(AudioVersionFilter.isOfficialSquareThumb("https://lh3.googleusercontent.com/abc=w544-h544"), "isOfficialSquareThumb failed")
precondition(AudioVersionFilter.isVideoThumb("https://i.ytimg.com/vi/abc/hqdefault.jpg"), "isVideoThumb failed")

let extractorStream = ResolvedStream(
    formats: [
        AudioFormat(itag: 234, url: URL(string: "https://example.com/hls")!, codec: "AAC HLS", kbps: 128, sampleRate: 44100, contentLength: 0, isHLS: true),
        AudioFormat(itag: 140, url: URL(string: "https://example.com/140")!, codec: "AAC", kbps: 128, sampleRate: 44100, contentLength: 2000, isHLS: false),
        AudioFormat(itag: 774, url: URL(string: "https://example.com/774")!, codec: "Opus", kbps: 256, sampleRate: 48000, contentLength: 4000, isHLS: false),
    ],
    loudnessDb: -2.0,
    expiresAt: Date().addingTimeInterval(3600)
)
let pickedBestAudio = ZsoundAudioExtractor.pickFormat(from: extractorStream, quality: .zs, isCellular: false, isConstrained: false)
precondition(pickedBestAudio?.0.itag == 774 && pickedBestAudio?.0.kbps == 256 && pickedBestAudio?.0.codec == "Opus", "ZsoundAudioExtractor.pickFormat must select bestaudio native without transcoding")

let testFmt = DateFormatter()
testFmt.locale = Locale(identifier: "en_US_POSIX")
testFmt.dateFormat = "yyyy-MM-dd"
let friDec18 = testFmt.date(from: "2026-12-18")!
let satDec19 = testFmt.date(from: "2026-12-19")!
let thuDec17 = testFmt.date(from: "2026-12-17")!
precondition(DiscographyHelper.fridayWeekKey(for: friDec18) == "2026-12-18", "fridayWeekKey Fri failed")
precondition(DiscographyHelper.fridayWeekKey(for: satDec19) == "2026-12-18", "fridayWeekKey Sat failed")
precondition(DiscographyHelper.fridayWeekKey(for: thuDec17) == "2026-12-11", "fridayWeekKey Thu failed")

// 19. Multi-artist picker & parseSearchAll top-artist resolution (no duplicate avatars)
let niskaSearchJSON: [String: Any] = [
    "contents": [
        "tabbedSearchResultsRenderer": [
            "tabs": [[
                "tabRenderer": [
                    "content": [
                        "sectionListRenderer": [
                            "contents": [
                                [
                                    "musicCardShelfRenderer": [
                                        "title": ["runs": [[
                                            "text": "Niska",
                                            "navigationEndpoint": ["browseEndpoint": ["browseId": "UC2ISePqOr39OQ90kNN1WLjA"]],
                                        ]]],
                                        "subtitle": ["runs": [["text": "Artiste"]]],
                                        "thumbnail": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [
                                            ["url": "https://yt3.googleusercontent.com/niska=w120-h120-p-l90-rj"]
                                        ]]]],
                                    ]
                                ],
                                [
                                    "itemSectionRenderer": [
                                        "contents": [
                                            [
                                                "musicResponsiveListItemRenderer": [
                                                    "navigationEndpoint": ["browseEndpoint": [
                                                        "browseId": "UCBNTNHPngOpC-yeC8VpAPJQ",
                                                        "browseEndpointContextSupportedConfigs": [
                                                            "browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_ARTIST"]
                                                        ],
                                                    ]],
                                                    "flexColumns": [
                                                        ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": "Ninho"]]]]],
                                                        ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": "Artiste"]]]]],
                                                    ],
                                                    "thumbnail": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [
                                                        ["url": "https://yt3.googleusercontent.com/ninho=w120-h120-l90-rj"]
                                                    ]]]],
                                                ]
                                            ],
                                            [
                                                "musicResponsiveListItemRenderer": [
                                                    "navigationEndpoint": ["browseEndpoint": [
                                                        "browseId": "UCfUa7vrSP4lQFBC7iGGVOSA",
                                                        "browseEndpointContextSupportedConfigs": [
                                                            "browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_ARTIST"]
                                                        ],
                                                    ]],
                                                    "flexColumns": [
                                                        ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": "Klas Wahl and Anders Niska"]]]]],
                                                        ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": "Artiste"]]]]],
                                                    ],
                                                    "thumbnail": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [
                                                        ["url": "https://yt3.googleusercontent.com/klas=w120-h120-l90-rj"]
                                                    ]]]],
                                                ]
                                            ],
                                        ]
                                    ]
                                ],
                            ]
                        ]
                    ]
                ]
            ]]
        ]
    ]
]
let parsedNiska = YouTube.parseSearchAll(niskaSearchJSON)
precondition(parsedNiska.top?.id == "UC2ISePqOr39OQ90kNN1WLjA", "parseSearchAll top Niska failed")
precondition(parsedNiska.artists.first?.id == "UC2ISePqOr39OQ90kNN1WLjA", "parseSearchAll must include top artist at index 0")
precondition(
    ArtistParser.bestArtistMatch(named: "Niska", top: parsedNiska.top, artists: parsedNiska.artists)?.id == "UC2ISePqOr39OQ90kNN1WLjA",
    "bestArtistMatch must resolve Niska to UC2ISePqOr39OQ90kNN1WLjA"
)
let ninhoColOnly = CollectionItem(id: "UCBNTNHPngOpC-yeC8VpAPJQ", kind: .artist, title: "Ninho", subtitle: "Artiste", thumbnail: "https://yt3.googleusercontent.com/ninho=w120-h120-l90-rj")
let klasColOnly = CollectionItem(id: "UCfUa7vrSP4lQFBC7iGGVOSA", kind: .artist, title: "Klas Wahl and Anders Niska", subtitle: "Artiste", thumbnail: "https://yt3.googleusercontent.com/klas=w120-h120-l90-rj")
precondition(
    ArtistParser.bestArtistMatch(named: "Niska", top: nil, artists: [ninhoColOnly, klasColOnly]) == nil,
    "bestArtistMatch must NEVER fall back to Ninho or unrelated artist"
)
precondition(
    ArtistParser.canonicalThumbKey("https://yt3.googleusercontent.com/abc=w120-h120-p-l90-rj")
        == ArtistParser.canonicalThumbKey("https://yt3.googleusercontent.com/abc=w1080-h1080-l90-rj"),
    "canonicalThumbKey must normalize Google image resize suffixes"
)
precondition(
    ArtistParser.namesMatch("La Mano 1.9", "La Mano 19") && ArtistParser.namesMatch("Niska - Topic", "Niska"),
    "namesMatch failed for punctuation or Topic suffix"
)
let mamanTrack = Track(
    id: "maman-vid",
    title: "Maman ne le sait pas (avec Niska)",
    artist: "Ninho",
    artistId: "UCBNTNHPngOpC-yeC8VpAPJQ",
    artists: [TrackArtist(name: "Ninho", browseId: "UCBNTNHPngOpC-yeC8VpAPJQ")]
)
let mamanArtists = mamanTrack.resolvedArtists
precondition(
    mamanArtists.count == 2
        && mamanArtists[0].name == "Ninho" && mamanArtists[0].browseId == "UCBNTNHPngOpC-yeC8VpAPJQ"
        && mamanArtists[1].name == "Niska" && mamanArtists[1].browseId == nil,
    "Maman ne le sait pas resolvedArtists mismatch: \(mamanArtists)"
)

// 20. v0.0.11 Zero-loading cache, LRU eviction & fast fallback format selection
let lruEntries = [
    CachedAudioEntry(id: "old", fileName: "old.m4a", sizeBytes: 400, lastAccessedAt: 100, codec: "AAC", kbps: 256, sampleRate: 48000, bitDepth: nil, qualityRaw: "zs"),
    CachedAudioEntry(id: "mid", fileName: "mid.m4a", sizeBytes: 350, lastAccessedAt: 200, codec: "AAC", kbps: 256, sampleRate: 48000, bitDepth: nil, qualityRaw: "zs"),
    CachedAudioEntry(id: "new", fileName: "new.m4a", sizeBytes: 300, lastAccessedAt: 300, codec: "AAC", kbps: 256, sampleRate: 48000, bitDepth: nil, qualityRaw: "zs"),
]
let lruPlan = ZsoundAudioDiskCache.evictLRU(entries: lruEntries, maxBytes: 700)
precondition(lruPlan.kept.map(\.id) == ["new", "mid"] && lruPlan.evicted.map(\.id) == ["old"], "LRU eviction failed: kept=\(lruPlan.kept.map(\.id)) evicted=\(lruPlan.evicted.map(\.id))")

let fallbackStream = ResolvedStream(
    formats: [
        AudioFormat(itag: 141, url: URL(string: "https://example.com/141")!, codec: "AAC", kbps: 256, sampleRate: 48000, contentLength: 8000, isHLS: false),
        AudioFormat(itag: 140, url: URL(string: "https://example.com/140")!, codec: "AAC", kbps: 128, sampleRate: 44100, contentLength: 4000, isHLS: false),
        AudioFormat(itag: 249, url: URL(string: "https://example.com/249")!, codec: "Opus", kbps: 50, sampleRate: 48000, contentLength: 1500, isHLS: false),
    ],
    loudnessDb: -1.0,
    expiresAt: Date().addingTimeInterval(3600)
)
let pickedFallback = ZsoundAudioExtractor.pickFastFallbackFormat(from: fallbackStream, excluding: 141)
precondition(pickedFallback?.itag == 140, "pickFastFallbackFormat should pick itag 140 over 141")
precondition(ZsoundAudioExtractor.refreshMarginSeconds == 600, "refreshMarginSeconds should be 600s")

print("all iOS core checks ok")
