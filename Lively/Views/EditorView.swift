// EditorView.swift
// Keep playback and export in reach while the inspection tray changes.
import SwiftUI
import UIKit

struct EditorView: View {
    @Environment(EditorViewModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var discard = false
    @GestureState private var comparing = false

    var body: some View {
        @Bindable var model = model
        GeometryReader { proxy in
            VStack(spacing: 0) {
                bar
                canvas
                    .padding(.horizontal, FlatTheme.spacing)
                transport
                inspector
                    .frame(height: min(dynamicType.isAccessibilitySize ? 365 : FlatTheme.panelHeight,
                                       max(172, proxy.size.height * 0.35)))
                ToolTabBar(selection: $model.activeTool)
                    .disabled(model.recording)
            }
        }
        .background(FlatTheme.background.ignoresSafeArea())
        .foregroundStyle(FlatTheme.ink)
        .disabled(model.exportPhase.isBusy && !model.showExport)
        .overlay {
            if !model.showExport && model.exportPhase.isBusy {
                RenderProgress()
            }
        }
        .confirmationDialog("Discard this edit?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { model.reset() }
            Button("Keep editing", role: .cancel) {}
        } message: { Text("The original and any exported copies will stay in Photos.") }
        .alert("Lively", isPresented: Binding(get: { model.errorMessage != nil },
                                               set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .sheet(isPresented: $model.showExport) { ExportPanelView() }
        .onChange(of: model.activeTool) { _, _ in model.group(false) }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            FlatIconButton(systemName: "xmark", label: "Close editor") {
                if model.hasEdits { discard = true } else { model.reset() }
            }
            Spacer()
            FlatIconButton(systemName: "arrow.uturn.backward", label: "Undo", action: model.undo)
                .disabled(!model.canUndo).opacity(model.canUndo ? 1 : 0.35)
            FlatIconButton(systemName: "arrow.uturn.forward", label: "Redo", action: model.redo)
                .disabled(!model.canRedo).opacity(model.canRedo ? 1 : 0.35)
            Menu {
                Button("Reset all edits", systemImage: "arrow.counterclockwise", action: model.resetEdits)
                    .disabled(!model.hasEdits)
                Button("Restore cover", systemImage: "photo", action: model.restoreCover)
            } label: {
                Image(systemName: "ellipsis").font(FlatTheme.icon)
                    .frame(width: FlatTheme.hit, height: FlatTheme.hit)
            }.accessibilityLabel("More options")
            Spacer()
            Button {
                model.pause()
                model.exportPhase = .idle
                model.showExport = true
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .font(FlatTheme.headerFont()).foregroundStyle(.white)
                    .frame(minHeight: 40).padding(.horizontal, FlatTheme.spacing)
                    .background(FlatTheme.action, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .disabled(model.recording)
        .padding(.horizontal, FlatTheme.spacing)
        .padding(.vertical, FlatTheme.spacingTight)
    }

    private var canvas: some View {
        ZStack {
            FlatTheme.canvas
            if let live = model.livePreview {
                LivePhotoPreview(livePhoto: live)
            } else {
                if model.isPlaying || model.poster == nil {
                    PreviewPlayerView(player: model.player)
                } else if let poster = model.poster {
                    Image(uiImage: poster).resizable().scaledToFit()
                }
                Color.clear.contentShape(Rectangle()).onTapGesture { model.togglePlayback() }
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            Button(action: model.togglePreview) {
                Label {
                    if model.livePreview == nil { Text("Preview Live") } else { Text("Back to edit") }
                } icon: { Image(systemName: "livephoto") }
                .font(FlatTheme.labelFont())
                .padding(.horizontal, FlatTheme.spacing)
                .frame(minHeight: 32)
                .foregroundStyle(model.livePreview == nil ? .white : FlatTheme.canvas)
                .background(model.livePreview == nil ? FlatTheme.canvas.opacity(0.7) : FlatTheme.amber, in: Capsule())
                .frame(minHeight: FlatTheme.hit)
            }
            .disabled(model.recording)
            .padding(.leading, FlatTheme.spacing)
            .padding(.top, FlatTheme.small)
        }
        .overlay(alignment: .bottomTrailing) {
            if model.livePreview == nil {
                Image(systemName: "circle.lefthalf.filled")
                    .font(FlatTheme.icon).foregroundStyle(.white)
                    .frame(width: FlatTheme.hit, height: FlatTheme.hit)
                    .background(FlatTheme.canvas.opacity(0.72), in: Circle())
                    .gesture(DragGesture(minimumDistance: 0).updating($comparing) { _, on, _ in on = true })
                    .onChange(of: comparing) { _, value in model.compare(value) }
                    .accessibilityLabel("Hold to compare color")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.compare(!model.comparing) }
                    .padding(FlatTheme.spacing)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if model.livePreview != nil || model.comparing {
                Group {
                    if model.comparing { Text("Original color") } else { Text("Touch and hold") }
                }
                .font(FlatTheme.labelFont()).foregroundStyle(.white)
                .padding(FlatTheme.spacingTight).background(FlatTheme.canvas.opacity(0.7), in: Capsule())
                .padding(FlatTheme.spacing).allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: FlatTheme.cornerRadius))
    }

    private var transport: some View {
        HStack(spacing: FlatTheme.spacingTight) {
            Button(action: model.togglePlayback) {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(FlatTheme.icon).foregroundStyle(FlatTheme.ink)
                    .frame(width: FlatTheme.hit, height: FlatTheme.hit)
            }.accessibilityLabel(model.isPlaying ? Text("Pause") : Text("Play"))
            Text(model.editState.outputTime(at: model.playhead).livelyTimecode)
            Slider(value: Binding(get: { model.playhead }, set: model.seek),
                   in: model.trim.start...max(model.trim.start + 0.001, model.trim.end))
                .accessibilityLabel("Playhead").tint(FlatTheme.accent)
            Text(model.editState.playbackDuration.livelyTimecode)
                .foregroundStyle(FlatTheme.inkSecondary)
            Button { model.setCover(model.playhead) } label: {
                Image(systemName: "photo.badge.plus")
                    .font(FlatTheme.icon).foregroundStyle(FlatTheme.accent)
                    .frame(width: FlatTheme.hit, height: FlatTheme.hit)
            }
            .accessibilityLabel("Set cover at playhead")
        }
        .font(FlatTheme.timecodeFont())
        .disabled(model.recording)
        .padding(.horizontal, FlatTheme.spacing)
        .padding(.vertical, FlatTheme.small)
    }

    @ViewBuilder private var inspector: some View {
        switch model.activeTool {
        case .trim: TrimPanelView()
        case .filters: FiltersPanelView()
        case .adjust: AdjustPanelView()
        case .crop: CropPanelView()
        case .audio: AudioPanelView()
        }
    }
}
