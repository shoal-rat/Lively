// ClipTiming.swift
// Positions in the source stay in seconds even when playback speed changes.
import Foundation

/// A format can use a shorter window without moving the editor's trim.
struct ClipWindow: Equatable {
    let start: Double
    let duration: Double
    let marker: Double
    var end: Double { start + duration }
}

/// Formats and their actual time budgets. The movie can use the entire selection.
enum OutputKind: String, CaseIterable, Identifiable {
    case live, movie, gif, still, motion
    var id: String { rawValue }
    var title: String {
        switch self {
        case .live: return "Live Photo"
        case .movie: return "Video"
        case .gif: return "GIF"
        case .still: return "Key photo"
        case .motion: return "Motion Photo"
        }
    }
    var symbol: String {
        switch self {
        case .live: return "livephoto"
        case .movie: return "film"
        case .gif: return "repeat"
        case .still: return "photo"
        case .motion: return "photo.stack"
        }
    }
    var limit: Double? {
        switch self {
        case .live: return 3
        case .gif, .motion: return 6
        default: return nil
        }
    }
}

/// A fractional position survives a change in resolution or orientation.
struct Framing: Equatable {
    enum Aspect: String, CaseIterable {
        case original = "Original", square = "1:1", portrait = "4:5", story = "9:16", landscape = "16:9"
        var ratio: Double? {
            switch self {
            case .original: return nil
            case .square: return 1
            case .portrait: return 4 / 5
            case .story: return 9 / 16
            case .landscape: return 16 / 9
            }
        }
    }
    var aspect = Aspect.original
    var position = 0.5
    var mirrored = false

    func crop(in size: CGSize) -> CGRect {
        let w = size.width, h = size.height
        guard w > 0, h > 0 else { return .zero }
        let ratio = aspect.ratio ?? w / h
        func even(_ value: Double) -> Double { max(2, floor((value + 0.00001) / 2) * 2) }
        let width = even(min(w, h * ratio))
        let height = even(min(h, w / ratio))
        let p = min(1, max(0, position))
        return CGRect(x: ((w - width) * p).rounded(), y: ((h - height) * (1 - p)).rounded(),
                      width: width, height: height)
    }
}

extension EditState {
    /// A video enters the editor without an intermediate encode. Native stills keep their resolution.
    static func initial(duration: Double, originalMarker: Double?) -> Self {
        var state = Self()
        let end = originalMarker == nil ? min(3, duration) : duration
        state.trim = TrimSettings(end: end)
        state.cover = originalMarker ?? end / 2
        state.keepOriginalStill = originalMarker != nil
        state.normalize(duration: duration)
        return state
    }

    var playbackDuration: Double { (trim?.duration ?? 0) / speed }

    func outputTime(at source: Double) -> Double {
        min(playbackDuration, max(0, (source - (trim?.start ?? 0)) / speed))
    }

    func sourceTime(at output: Double) -> Double {
        (trim?.start ?? 0) + max(0, min(playbackDuration, output)) * speed
    }

    func window(for kind: OutputKind) -> ClipWindow {
        let full = playbackDuration
        let span = min(full, kind.limit ?? full)
        let key = outputTime(at: cover)
        let start = min(max(0, key - span / 2), max(0, full - span))
        return ClipWindow(start: start, duration: span,
                          marker: min(max(0, key - start), max(0, span - 1.0 / 30)))
    }

    /// Keep a full-length selection when the key photo is near either edge.
    mutating func centerClip(length: Double, duration: Double) {
        let span = min(duration, max(0.5, length))
        let start = min(max(0, cover - span / 2), duration - span)
        trim = TrimSettings(start: start, end: start + span)
        normalize(duration: duration)
    }

    mutating func moveClip(to start: Double, duration: Double) {
        guard let old = trim else { return }
        let start = min(max(start, 0), max(0, duration - old.duration))
        if abs(old.start - start) < 0.00001 { return }
        cover += start - old.start
        keepOriginalStill = false
        trim = TrimSettings(start: start, end: start + old.duration)
        normalize(duration: duration)
    }

    /// Enforce time bounds before committing history or rebuilding the player.
    mutating func normalize(duration: Double) {
        guard duration.isFinite, duration > 0, var range = trim else { return }
        let minimum = min(0.5, duration)
        range.start = min(max(0, range.start), duration - minimum)
        range.end = min(duration, max(range.start + minimum, range.end))
        trim = range
        let clamped = min(max(range.start, cover), max(range.start, range.end - 1 / 600.0))
        if clamped != cover { keepOriginalStill = false }
        cover = clamped
        speed = min(2, max(0.5, speed))
        if var track = audio.soundtrack {
            track.startOffset = min(track.startOffset, max(0, playbackDuration - 0.1))
            audio.soundtrack = track
        }
    }
}

/// One slider drag is one undo step. There is no history of player ticks or UI navigation.
struct EditHistory {
    private var past: [EditState] = []
    private var future: [EditState] = []
    private var beginning: EditState?
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    mutating func group(_ active: Bool, current: EditState) {
        if active {
            if beginning == nil { beginning = current }
        } else if let before = beginning {
            beginning = nil
            if before != current { record(before) }
        }
    }
    mutating func record(_ state: EditState) {
        guard beginning == nil else { return }
        past.append(state)
        if past.count > 60 { past.removeFirst() }
        future.removeAll()
    }
    mutating func undo(_ state: EditState) -> EditState? {
        group(false, current: state)
        guard let previous = past.popLast() else { return nil }
        future.append(state)
        return previous
    }
    mutating func redo(_ state: EditState) -> EditState? {
        group(false, current: state)
        guard let next = future.popLast() else { return nil }
        past.append(state)
        return next
    }
}
