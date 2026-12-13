// ExportPanelView.swift
// Show the exact output range and the destination before starting a render.
import SwiftUI
import UIKit

struct ExportPanelView: View {
    @Environment(EditorViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var presentingShare = false
    private var window: ClipWindow { model.editState.window(for: model.format) }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: FlatTheme.padding) {
            HStack {
                Text("Export").font(FlatTheme.titleFont())
                Spacer()
                FlatIconButton(systemName: "xmark", label: "Close") { dismiss() }
                    .disabled(model.exportPhase.isBusy)
            }
            ScrollView {
                VStack(spacing: FlatTheme.spacingTight) {
                    ForEach(OutputKind.allCases) { kind in
                        formatRow(kind)
                    }
                    if model.format == .gif {
                        Toggle("Bounce", isOn: $model.bounce)
                            .font(FlatTheme.headerFont()).padding(.vertical, FlatTheme.spacingTight)
                    }
                    details
                }
                .disabled(model.exportPhase.isBusy)
            }
            footer
        }
        .padding(FlatTheme.inset)
        .background(FlatTheme.background.ignoresSafeArea())
        .foregroundStyle(FlatTheme.ink)
        .onChange(of: model.format) { _,_ in model.exportPhase = .idle }
        .interactiveDismissDisabled(model.exportPhase.isBusy)
        .presentationDragIndicator(.visible)
        .onChange(of: model.shareURL) { _, url in presentingShare = url != nil }
        .sheet(isPresented: $presentingShare, onDismiss: model.clearShare) {
            if let url = model.shareURL { ActivityView(url: url) }
        }
    }

    private func formatRow(_ kind: OutputKind) -> some View {
        let active = model.format == kind
        return Button {
            model.format = kind
        } label: {
            HStack(spacing: FlatTheme.spacing) {
                Image(systemName: kind.symbol).font(FlatTheme.bigIcon)
                    .foregroundStyle(active ? FlatTheme.accent : FlatTheme.inkSecondary)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(LocalizedStringKey(kind.title)).font(FlatTheme.headerFont())
                    description(kind).font(.footnote).foregroundStyle(FlatTheme.inkSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(active ? FlatTheme.accent : FlatTheme.inkSecondary)
            }
            .padding(FlatTheme.spacing)
            .background(active ? FlatTheme.accent.opacity(0.08) : FlatTheme.surface,
                        in: RoundedRectangle(cornerRadius: FlatTheme.cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: FlatTheme.cornerRadius)
                    .strokeBorder(active ? FlatTheme.accent : FlatTheme.hairline)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func description(_ kind: OutputKind) -> Text {
        switch kind {
        case .live: return Text("New item in Photos · up to 3 s")
        case .movie: return Text("MP4 · entire selection")
        case .gif: return Text("Silent loop · up to 6 s of footage")
        case .still: return Text("JPEG · edited cover")
        case .motion: return Text("Android · JPEG with up to 6 s of video")
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: FlatTheme.spacingTight) {
            if model.format != .still {
                HStack {
                    Text("Output range")
                    Spacer()
                    Text(verbatim: "\(window.start.livelyTimecode) – \(window.end.livelyTimecode)")
                        .font(FlatTheme.timecodeFont())
                }
                if window.duration < model.editState.playbackDuration - 0.001 {
                    Text("This format uses a shorter section around your cover. Choose Video to keep the full selection.")
                }
            }
            if model.format == .motion {
                Text("Send the original file. Image compression can strip motion.")
            } else if model.format == .live || model.format == .still {
                HStack {
                    Text(LocalizedStringKey(model.editState.keepOriginalStill ? "Camera still" : "Cover in clip"))
                    Spacer()
                    Text(window.marker.coverTimecode).font(FlatTheme.timecodeFont())
                }
            }
        }
        .font(.footnote).foregroundStyle(FlatTheme.inkSecondary)
        .padding(.top, FlatTheme.spacing)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var footer: some View {
        switch model.exportPhase {
        case .rendering, .saving: RenderProgress()
        case .saved:
            Button { dismiss() } label: {
                Label("Saved to Photos", systemImage: "checkmark.circle.fill")
            }.buttonStyle(FlatPrimaryButtonStyle())
        default:
            if case .failed(let reason) = model.exportPhase {
                Text(reason).foregroundStyle(FlatTheme.accent).font(.footnote)
            }
            Button { model.render(model.format) } label: {
                if model.format == .live {
                    Label("Save Live Photo", systemImage: "square.and.arrow.down")
                } else {
                    Label("Share file", systemImage: "square.and.arrow.up")
                }
            }.buttonStyle(FlatPrimaryButtonStyle())
        }
    }
}

/// Shared between the in-editor Live Photo preview and the export sheet.
struct RenderProgress: View {
    @Environment(EditorViewModel.self) private var model
    var body: some View {
        VStack(spacing: FlatTheme.spacing) {
            if case .rendering(let fraction) = model.exportPhase {
                HStack {
                    Text("Rendering").font(FlatTheme.headerFont())
                    Spacer()
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .font(FlatTheme.timecodeFont())
                }
                ProgressView(value: fraction)
                Button("Cancel", action: model.cancelRender)
            } else {
                ProgressView("Saving to Photos…")
            }
        }
        .padding(FlatTheme.padding)
        .background(FlatTheme.surface, in: RoundedRectangle(cornerRadius: FlatTheme.cornerRadius))
        .padding(.horizontal, FlatTheme.padding)
    }
}

/// Keep share items file-backed, including the MP4 trailer of an Android JPEG.
private struct ActivityView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
