// TrimPanelView.swift
// The filmstrip addresses the whole file. Fine controls address just the selected range.
import SwiftUI

struct TrimPanelView: View {
    @Environment(EditorViewModel.self) private var model

    var body: some View {
        PanelContainer {
            ScrollView {
                VStack(spacing: FlatTheme.spacingTight) {
                    HStack {
                        SectionHeader("Key photo")
                        Spacer()
                        Button { model.seek(to: model.editState.cover) } label: {
                            Label(model.editState.outputTime(at: model.editState.cover).coverTimecode, systemImage: "diamond.fill")
                                .font(FlatTheme.timecodeFont())
                        }.accessibilityLabel("Go to cover")
                    }
                    strip
                    HStack(spacing: FlatTheme.spacingTight) {
                        step(-1)
                        Slider(value: Binding(get: { model.editState.cover }, set: model.setCover),
                               in: model.trim.start...max(model.trim.start + 0.001, model.trim.end),
                               onEditingChanged: model.group)
                            .accessibilityLabel("Key photo")
                            .accessibilityValue(model.editState.outputTime(at: model.editState.cover).coverTimecode)
                        step(1)
                    }
                    HStack(spacing: FlatTheme.small) {
                        ForEach([1.5, 2, 3, 5], id: \.self) { seconds in
                            let label = seconds.formatted(.number.precision(.fractionLength(0...1))) + " s"
                            let full = model.trim.isFullRange(of: model.videoDuration)
                            ChoicePill(title: label, selected: !full && abs(model.trim.duration - seconds) < 0.001) {
                                model.editState.centerClip(length: seconds, duration: model.videoDuration)
                                model.seek(to: model.editState.cover)
                            }
                            .disabled(seconds > model.videoDuration + 0.001)
                            .opacity(seconds > model.videoDuration + 0.001 ? 0.4 : 1)
                        }
                        ChoicePill(title: "Full", selected: model.trim.isFullRange(of: model.videoDuration)) {
                            model.editState.trim = TrimSettings(end: model.videoDuration)
                        }
                    }
                    if model.videoDuration - model.trim.duration > 0.01 {
                        FlatSlider(label: "Clip start", value: Binding(get: { model.trim.start }, set: move),
                                   range: 0...max(0.01, model.videoDuration-model.trim.duration),
                                   format: { $0.livelyTimecode })
                    }
                    Divider()
                    HStack {
                        SectionHeader("Speed")
                        Spacer()
                        Text(model.editState.playbackDuration.livelyTimecode).font(FlatTheme.timecodeFont())
                    }
                    HStack(spacing: FlatTheme.small) {
                        ForEach([0.5, 0.75, 1, 1.5, 2], id: \.self) { rate in
                            ChoicePill(title: rate.formatted() + "×", selected: model.editState.speed == rate) {
                                model.editState.speed = rate
                            }
                        }
                    }
                    Text("Drag the handles to trim. Tap the strip to move the cover or jump to another scene.")
                        .font(.footnote).foregroundStyle(FlatTheme.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func move(_ start: Double) {
        model.editState.moveClip(to: start, duration: model.videoDuration)
        model.seek(to: model.editState.cover)
    }

    private func step(_ delta: Double) -> some View {
        Button {
            model.setCover(model.editState.cover + delta * model.editState.speed / 30)
        } label: {
            Image(systemName: delta < 0 ? "backward.frame.fill" : "forward.frame.fill")
                .font(FlatTheme.icon)
                .frame(width: FlatTheme.hit, height: FlatTheme.hit)
        }.accessibilityLabel(delta < 0 ? Text("Previous frame") : Text("Next frame"))
    }

    private var strip: some View {
        GeometryReader { proxy in
            let length = max(0.001, model.videoDuration)
            let width = max(1, proxy.size.width - 14)
            let x = 7 + width * model.editState.cover / length
            ZStack(alignment: .leading) {
                FilmstripView(frames: model.filmstrip)
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        let time = min(1, max(0, (location.x - 7) / width)) * length
                        if time < model.trim.start || time > model.trim.end {
                            move(time - model.trim.duration / 2)
                        } else { model.setCover(time) }
                    }
                RangeSlider(lowerValue: Binding(get: { model.trim.start }, set: { value in
                    model.editState.trim?.start = value
                    model.seek(to: value)
                }), upperValue: Binding(get: { model.trim.end }, set: { value in
                    model.editState.trim?.end = value
                    model.seek(to: value)
                }), bounds: 0...length, minimumGap: min(0.5, length), onEditingChanged: model.group)
                Rectangle().fill(.white).frame(width: 2)
                    .overlay(alignment: .top) {
                        Image(systemName: "diamond.fill").font(.caption2).foregroundStyle(.white).offset(y: -4)
                    }.offset(x: x-1).shadow(radius: 1).allowsHitTesting(false)
            }
        }.frame(height: 52)
    }
}

/// A flexible segment with a real selection trait for VoiceOver.
struct ChoicePill: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .font(FlatTheme.labelFont()).lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 36)
                .foregroundStyle(selected ? .white : FlatTheme.ink)
                .background(selected ? FlatTheme.action : FlatTheme.surfaceSecondary,
                            in: RoundedRectangle(cornerRadius: FlatTheme.chipRadius))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Frame presets use a single axis of travel, matching the unused width or height.
struct CropPanelView: View {
    @Environment(EditorViewModel.self) private var model
    var body: some View {
        @Bindable var model = model
        let frame = model.editState.framing
        let size = model.source?.size ?? .zero
        let crop = frame.crop(in: size)
        PanelContainer {
            ScrollView {
                VStack(spacing: FlatTheme.spacing) {
                    HStack {
                        SectionHeader("Framing")
                        Spacer()
                        Text("\(Int(crop.width)) × \(Int(crop.height))").font(FlatTheme.timecodeFont())
                        Button("Reset") { model.editState.framing = Framing() }
                            .font(FlatTheme.labelFont()).disabled(frame == Framing())
                    }
                    HStack(spacing: FlatTheme.small) {
                        ForEach(Framing.Aspect.allCases, id: \.self) { aspect in
                            ChoicePill(title: aspect.rawValue, selected: frame.aspect == aspect) {
                                var next = frame
                                next.aspect = aspect
                                next.position = 0.5
                                model.editState.framing = next
                            }
                        }
                    }
                    if size.width - crop.width > 1 || size.height - crop.height > 1 {
                        FlatSlider(label: size.width - crop.width > 1 ? "Horizontal" : "Vertical",
                                   value: $model.editState.framing.position, range: 0...1, defaultValue: 0.5,
                                   format: { String(format: "%.0f%%", $0 * 100) })
                    }
                    Toggle(isOn: $model.editState.framing.mirrored) {
                        Label("Mirror horizontally", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                    }.font(FlatTheme.headerFont())
                }
            }
        }
    }
}
