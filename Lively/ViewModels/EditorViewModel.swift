// EditorViewModel.swift
// Own a single local edit session, its preview and one cancellable export at a time.
import SwiftUI
import Observation
import AVFoundation
import Photos
import PhotosUI

/// The output sheet is reachable from any tool.
enum EditorTool: String, CaseIterable, Identifiable {
    case trim, filters, adjust, crop, audio
    var id: String { rawValue }
    var title: String {
        switch self {
        case .trim: return "Clip"
        case .filters: return "Looks"
        case .adjust: return "Adjust"
        case .crop: return "Crop"
        case .audio: return "Audio"
        }
    }
    var icon: String {
        switch self {
        case .trim: return "timeline.selection"
        case .filters: return "camera.filters"
        case .adjust: return "slider.horizontal.3"
        case .crop: return "crop"
        case .audio: return "waveform"
        }
    }
}

/// Once Photos has begun saving, it must be allowed to finish.
enum ExportPhase: Equatable {
    case idle, rendering(Double), saving, saved, failed(String)
    var isBusy: Bool {
        switch self {
        case .rendering, .saving: return true
        default: return false
        }
    }
}

@MainActor @Observable
final class EditorViewModel {
    // MARK: - Session

    private(set) var source: ClipSource?
    private(set) var isLoadingSource = false
    private(set) var filmstrip: [UIImage] = []
    private(set) var filterThumbnails: [FilterPreset: UIImage] = [:]
    private(set) var soundtrackWaveform: [Float] = []
    var activeTool: EditorTool = .trim
    var errorMessage: String?
    var hasSource: Bool { source != nil }
    var videoDuration: Double { source?.duration ?? 0 }
    var originalHasAudio: Bool { source?.hasAudio == true }
    var hasEdits: Bool { source.map { $0.initial != document } ?? false }
    var trim: TrimSettings { document.trim ?? TrimSettings(end: 0) }

    @ObservationIgnored private var directory: URL?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    @ObservationIgnored private var waveformTask: Task<Void, Never>?
    @ObservationIgnored private var rebuildTask: Task<Void, Never>?
    @ObservationIgnored private var posterTask: Task<Void, Never>?
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var session = UUID()

    /// With Reduce Motion enabled, start on the key photo until the first tap.
    func open(_ input: ClipInput, autoplay: Bool = true) async {
        guard !isLoadingSource, source == nil else { return }
        isLoadingSource = true
        defer { isLoadingSource = false }
        let token = UUID()
        session = token
        do {
            let folder = try LivePhotoLoader.makeWorkingDirectory()
            var installed = false
            defer { if !installed { try? FileManager.default.removeItem(at: folder) } }
            let clip = try await ClipSource.prepare(input, in: folder)
            try Task.checkCancellation()
            let box = VisualStateBox()
            let bundle = try await builder.makeBundle(pair: clip.pair, editState: clip.initial, visualBox: box)
            guard session == token, !Task.isCancelled else { return }
            directory = folder
            installed = true
            visualBox = box
            document = clip.initial
            source = clip
            history = EditHistory()
            activeTool = .trim
            poster = clip.thumbnail
            playhead = autoplay ? trim.start : document.cover
            install(bundle)
            if autoplay { play() }
            thumbnailTask = Task { [weak self] in
                async let frames = clip.strip()
                let looks = await FilterEngine.shared.presetThumbnails(from: clip.thumbnail,
                                                                       size: CGSize(width: 144, height: 144))
                guard !Task.isCancelled, self?.session == token else { return }
                self?.filterThumbnails = looks
                let strip = await frames
                guard !Task.isCancelled, self?.session == token else { return }
                self?.filmstrip = strip
            }
        } catch is CancellationError {
        } catch { if token == session { errorMessage = error.localizedDescription } }
    }

    /// The picker retains ownership until transfer completes.
    func pick(_ item: PhotosPickerItem, live: Bool, autoplay: Bool) async {
        guard !isLoadingSource, source == nil else { return }
        isLoadingSource = true
        do {
            let input: ClipInput
            if live {
                guard let photo = try await item.loadTransferable(type: PHLivePhoto.self) else {
                    throw LivePhotoLoaderError.notALivePhoto
                }
                input = .live(photo)
            } else {
                guard let movie = try await item.loadTransferable(type: PickedVideo.self) else {
                    throw CompositionError.noVideoTrack
                }
                input = .video(movie)
            }
            isLoadingSource = false
            await open(input, autoplay: autoplay)
        } catch {
            isLoadingSource = false
            errorMessage = error.localizedDescription
        }
    }

    func reset() {
        guard exportPhase != .saving else { return }
        session = UUID()
        thumbnailTask?.cancel()
        waveformTask?.cancel()
        rebuildTask?.cancel()
        posterTask?.cancel()
        renderTask?.cancel()
        jobID = UUID()
        renderTask = nil
        recorder.cancel()
        player.pause()
        isPlaying = false
        removeObservers()
        player.replaceCurrentItem(with: nil)
        currentBundle = nil
        source = nil
        document = EditState()
        history = EditHistory()
        filmstrip = []
        filterThumbnails = [:]
        soundtrackWaveform = []
        poster = nil
        livePreview = nil
        cachedPair = nil
        shareURL = nil
        exportPhase = .idle
        showExport = false
        comparing = false
        format = .live
        bounce = false
        isPreparingAudio = false
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Transactional edits

    private var document = EditState()
    private var history = EditHistory()
    var editState: EditState {
        get { document }
        set { apply(newValue) }
    }
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    func group(_ active: Bool) { history.group(active, current: document) }
    func undo() { if let edit = history.undo(document) { apply(edit, restoring: true) } }
    func redo() { if let edit = history.redo(document) { apply(edit, restoring: true) } }
    func resetEdits() { if let source { apply(source.initial) } }
    func resetAdjustments() { editState.adjustments = .identity }
    func select(preset: FilterPreset) {
        var next = document
        next.filter = preset
        if preset == .original { next.filterIntensity = 1 }
        apply(next)
    }
    func setCover(_ seconds: Double) {
        var next = document
        next.cover = seconds
        next.keepOriginalStill = false
        next.normalize(duration: videoDuration)
        if next == document { seek(to: next.cover) } else { apply(next) }
    }
    func restoreCover() {
        guard let source else { return }
        var next = document
        next.cover = source.initial.cover
        next.keepOriginalStill = source.initial.keepOriginalStill
        if !(trim.start..<trim.end).contains(next.cover) {
            next.centerClip(length: trim.duration, duration: videoDuration)
        }
        apply(next)
        seek(to: document.cover)
    }

    /// Normalize once, even when a trim also invalidates the key frame or soundtrack offset.
    private func apply(_ value: EditState, restoring: Bool = false) {
        guard let source, !exportPhase.isBusy else { return }
        var next = value
        next.normalize(duration: source.duration)
        let old = document
        guard old != next else { return }
        if !restoring { history.record(old) }
        document = next
        discardPair()
        exportPhase = .idle
        visualBox.value = comparing ? VisualState() : VisualState(from: next)
        let a = old.audio.soundtrack, b = next.audio.soundtrack
        if a?.id != b?.id { loadWaveform(b) }
        let structural = old.trim != next.trim || old.speed != next.speed || old.framing != next.framing
            || a?.id != b?.id || a?.trimStart != b?.trimStart || a?.trimEnd != b?.trimEnd
            || a?.startOffset != b?.startOffset
        if next.cover != old.cover || old.keepOriginalStill != next.keepOriginalStill {
            playhead = next.cover
            if !structural { seek(to: playhead) }
        } else {
            playhead = next.sourceTime(at: next.outputTime(at: playhead))
        }
        if structural { scheduleRebuild() }
        else if old.audio != next.audio { refreshMix() }
        let restyled = old.filter != next.filter || old.filterIntensity != next.filterIntensity
            || old.adjustments != next.adjustments || old.framing != next.framing
        if !isPlaying && (structural || restyled) { refreshPoster() }
    }

    // MARK: - Player

    let player = AVPlayer()
    private(set) var isPlaying = false
    private(set) var comparing = false
    private(set) var poster: UIImage?
    private(set) var playhead: Double = 0
    private(set) var livePreview: PHLivePhoto?
    @ObservationIgnored private let builder = CompositionBuilder()
    @ObservationIgnored private var visualBox = VisualStateBox()
    @ObservationIgnored private var currentBundle: CompositionBundle?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var failureObserver: NSKeyValueObservation?
    @ObservationIgnored private var clockObserver: Any?

    private func configurePlayback() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .moviePlayback)
        try? audio.setActive(true)
    }

    private func scheduleRebuild() {
        rebuildTask?.cancel()
        let token = session
        rebuildTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(130))
                guard let self, let source = self.source, self.session == token else { return }
                let bundle = try await self.builder.makeBundle(pair: source.pair, editState: self.document,
                                                              visualBox: self.visualBox)
                guard !Task.isCancelled, self.session == token else { return }
                self.install(bundle)
            } catch {
                if !Task.isCancelled, self?.session == token { self?.errorMessage = error.localizedDescription }
            }
        }
    }

    private func install(_ bundle: CompositionBundle) {
        removeObservers()
        currentBundle = bundle
        let item = AVPlayerItem(asset: bundle.composition)
        item.videoComposition = bundle.videoComposition
        item.audioTimePitchAlgorithm = .timeDomain
        failureObserver = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            guard observed.status == .failed else { return }
            Task { @MainActor [weak observed] in
                guard let self, let observed, self.player.currentItem === observed else { return }
                self.pause()
                self.errorMessage = observed.error?.localizedDescription ?? String(localized: "Cannot play this clip.")
            }
        }
        player.replaceCurrentItem(with: item)
        refreshMix()
        positionPlayer(at: playhead)
        if isPlaying { player.play() }
        clockObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) {
            [weak self, weak item] time in
            Task { @MainActor in
                guard let self, self.isPlaying, self.player.currentItem === item, time.seconds.isFinite else { return }
                self.playhead = self.document.sourceTime(at: time.seconds)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                              object: item, queue: .main) { [weak self, weak item] _ in
            Task { @MainActor in
                guard let self, self.isPlaying, self.player.currentItem === item else { return }
                self.positionPlayer(at: self.trim.start)
                self.player.play()
            }
        }
    }

    private func removeObservers() {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let clockObserver { player.removeTimeObserver(clockObserver) }
        endObserver = nil
        failureObserver = nil
        clockObserver = nil
    }

    private func refreshMix() {
        guard let bundle = currentBundle else { return }
        let mix = builder.makeAudioMix(for: bundle, audio: document.audio)
        player.currentItem?.audioMix = mix
        currentBundle?.audioMix = mix
    }

    private func positionPlayer(at sourceTime: Double) {
        let seconds = min(document.outputTime(at: sourceTime), max(0, document.playbackDuration - 1/30))
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func play() {
        guard !recorder.isRecording, !exportPhase.isBusy else { return }
        livePreview = nil
        configurePlayback()
        posterTask?.cancel()
        if playhead >= trim.end - 0.02 { positionPlayer(at: trim.start) }
        player.play()
        isPlaying = true
    }
    func pause() {
        player.pause()
        if isPlaying {
            isPlaying = false
            refreshPoster()
        }
    }
    func togglePlayback() { isPlaying ? pause() : play() }
    func seek(to seconds: Double) {
        livePreview = nil
        pause()
        playhead = min(max(trim.start, seconds), max(trim.start, trim.end - 1/600))
        positionPlayer(at: playhead)
        refreshPoster()
    }
    func compare(_ enabled: Bool) {
        comparing = enabled
        visualBox.value = enabled ? VisualState() : VisualState(from: document)
        if !isPlaying { refreshPoster() }
    }
    private func refreshPoster() {
        guard let source else { return }
        posterTask?.cancel()
        let time = playhead, snapshot = document, original = comparing
        posterTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(35))
                let frame = try await source.poster(at: time, edit: snapshot, original: original)
                guard !Task.isCancelled, self?.isPlaying == false else { return }
                self?.poster = frame
            } catch {
                if !Task.isCancelled { self?.poster = nil }
            }
        }
    }

    // MARK: - Sound and recording

    let recorder = AudioRecorder()
    private(set) var isPreparingAudio = false
    var recording: Bool { recorder.isRecording || isPreparingAudio }

    private func loadWaveform(_ track: Soundtrack?) {
        waveformTask?.cancel()
        soundtrackWaveform = []
        guard let track else { return }
        waveformTask = Task { [weak self] in
            let samples = try? await WaveformExtractor.samples(from: track.url, desiredCount: 140)
            guard !Task.isCancelled, self?.document.audio.soundtrack?.id == track.id else { return }
            self?.soundtrackWaveform = samples ?? []
        }
    }

    func setSoundtrackFile(url: URL, title: String, source: Soundtrack.Source) async {
        guard let directory, !recording else { return }
        let token = session
        isPreparingAudio = true
        defer { if token == session { isPreparingAudio = false } }
        do {
            let localURL: URL
            if source == .voiceover { localURL = url }
            else {
                localURL = directory.appendingPathComponent("Music-\(UUID().uuidString).\(url.pathExtension)")
                try await Self.importAudio(url, to: localURL)
            }
            let duration = await WaveformExtractor.duration(of: localURL)
            guard token == session else { return }
            guard duration.isFinite, duration > 0 else { throw WaveformError.unreadableAudio }
            var track = Soundtrack(url: localURL, title: title, duration: duration, source: source)
            track.trimEnd = min(duration, document.playbackDuration)
            editState.audio.soundtrack = track
        } catch { if token == session { errorMessage = error.localizedDescription } }
    }

    private nonisolated static func importAudio(_ url: URL, to destination: URL) async throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try FileManager.default.copyItem(at: url, to: destination)
    }

    func removeSoundtrack() { editState.audio.soundtrack = nil }

    func startVoiceover() async {
        guard let directory, !recording else { return }
        let token = session
        isPreparingAudio = true
        defer { if token == session { isPreparingAudio = false } }
        let allowed = await recorder.requestPermission()
        guard token == session else { return }
        guard allowed else {
            errorMessage = String(localized: "Enable microphone access in Settings to record a voiceover.")
            return
        }
        pause()
        livePreview = nil
        do { try recorder.start(in: directory) }
        catch { errorMessage = error.localizedDescription }
    }

    func stopVoiceover() async {
        guard recorder.isRecording, !isPreparingAudio else { return }
        let token = session
        isPreparingAudio = true
        let url = await recorder.stop()
        guard token == session else { return }
        isPreparingAudio = false
        guard let url else {
            errorMessage = String(localized: "No audio was recorded.")
            return
        }
        await setSoundtrackFile(url: url, title: String(localized: "Voiceover"), source: .voiceover)
    }

    // MARK: - Export

    var showExport = false
    var format: OutputKind = .live
    var bounce = false
    private(set) var shareURL: URL?
    var exportPhase: ExportPhase = .idle
    @ObservationIgnored private let exporter = LivePhotoExporter()
    @ObservationIgnored private var cachedPair: RenderedPair?
    @ObservationIgnored private var jobID = UUID()

    private func discardPair() {
        livePreview = nil
        if let pair = cachedPair { try? FileManager.default.removeItem(at: pair.videoURL.deletingLastPathComponent()) }
        cachedPair = nil
    }

    func clearShare() {
        if let url = shareURL { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        shareURL = nil
    }

    func cancelRender() {
        guard case .rendering = exportPhase else { return }
        renderTask?.cancel()
        jobID = UUID()
        renderTask = nil
        exportPhase = .idle
    }

    func togglePreview() {
        if livePreview != nil { livePreview = nil; return }
        render(.live, preview: true)
    }

    /// The ID protects a new job against delayed progress and cancellation callbacks.
    func render(_ kind: OutputKind, preview: Bool = false) {
        guard let source, let directory, !recording, !exportPhase.isBusy else { return }
        pause()
        compare(false)
        let id = UUID()
        jobID = id
        let folder = directory.appendingPathComponent(id.uuidString, isDirectory: true)
        let snapshot = document
        exportPhase = .rendering(0)
        renderTask = Task { [weak self] in
            guard let self else { return }
            var retainOutput = false
            defer {
                if !retainOutput { try? FileManager.default.removeItem(at: folder) }
                if self.jobID == id { self.renderTask = nil }
            }
            do {
                let output: RenderedOutput
                if kind == .live, let cachedPair = self.cachedPair {
                    output = .pair(cachedPair)
                } else {
                    output = try await self.exporter.render(pair: source.pair, edit: snapshot, kind: kind,
                                                            bounce: self.bounce, in: folder) { [weak self] percent in
                        Task { @MainActor in
                            guard let self, self.jobID == id, case .rendering(let old) = self.exportPhase,
                                  percent > old else { return }
                            self.exportPhase = .rendering(percent)
                        }
                    }
                }
                try Task.checkCancellation()
                guard self.jobID == id else { return }
                switch output {
                case .pair(let pair):
                    self.cachedPair = pair
                    retainOutput = true
                    if preview {
                        let live = try await self.exporter.requestLivePhoto(pair)
                        guard self.jobID == id else { return }
                        self.livePreview = live
                        self.exportPhase = .idle
                    } else {
                        self.exportPhase = .saving
                        try await self.exporter.saveToPhotoLibrary(pair)
                        if self.jobID == id { self.exportPhase = .saved }
                    }
                case .file(let url):
                    retainOutput = true
                    self.shareURL = url
                    self.exportPhase = .idle
                }
            } catch {
                guard self.jobID == id else { return }
                if preview {
                    self.exportPhase = .idle
                    self.errorMessage = error.localizedDescription
                } else {
                    self.exportPhase = .failed(error.localizedDescription)
                }
            }
        }
    }
}
