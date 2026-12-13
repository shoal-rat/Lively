// HomeView.swift
// Three import routes and a locally generated, editable scene.
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct HomeView: View {
    @Environment(EditorViewModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var movie: PhotosPickerItem?
    @State private var photo: PhotosPickerItem?
    @State private var files = false
    @State private var help = false
    @State private var paused = false
    @State private var epoch = Date()
    @State private var frozen: TimeInterval = 0

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: FlatTheme.inset) {
                    masthead
                    VStack(alignment: .leading, spacing: FlatTheme.small) {
                        Text("Make a Live Photo")
                            .font(FlatTheme.display).minimumScaleFactor(0.75)
                        Text("Pick a frame. Keep the motion and sound.")
                            .font(.subheadline).foregroundStyle(FlatTheme.inkSecondary)
                    }
                    sampleCard(height: min(335, max(198, proxy.size.height * 0.37)))
                    importActions
                    HStack(spacing: FlatTheme.small) {
                        Image(systemName: "lock.fill")
                        Text("Edited on this iPhone. Originals stay intact.")
                    }
                    .font(.footnote).foregroundStyle(FlatTheme.inkSecondary)
                    .frame(maxWidth: .infinity)
                }
                .padding(FlatTheme.inset)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .top)
            }
        }
        .background(FlatTheme.background.ignoresSafeArea())
        .foregroundStyle(FlatTheme.ink)
        .disabled(model.isLoadingSource)
        .overlay {
            if model.isLoadingSource {
                ZStack {
                    FlatTheme.canvas.opacity(0.45).ignoresSafeArea()
                    ProgressView("Opening clip…")
                        .padding(FlatTheme.inset)
                        .background(FlatTheme.surface, in: RoundedRectangle(cornerRadius: FlatTheme.cornerRadius))
                }
            }
        }
        .onChange(of: movie) { _, value in
            if let value { movie = nil; Task { await model.pick(value, live: false, autoplay: !reduceMotion) } }
        }
        .onChange(of: photo) { _, value in
            if let value { photo = nil; Task { await model.pick(value, live: true, autoplay: !reduceMotion) } }
        }
        .fileImporter(isPresented: $files, allowedContentTypes: [.movie, .jpeg]) { result in
            switch result {
            case .success(let url): Task { await model.open(.file(url), autoplay: !reduceMotion) }
            case .failure(let error): model.errorMessage = error.localizedDescription
            }
        }
        .alert("Couldn’t open clip", isPresented: Binding(get: { model.errorMessage != nil && !model.hasSource },
                                                         set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .sheet(isPresented: $help) { StudioHelp() }
    }

    private var masthead: some View {
        HStack(spacing: FlatTheme.spacingTight) {
            Image(systemName: "livephoto").font(FlatTheme.wordmark).foregroundStyle(FlatTheme.accent)
            Text(verbatim: "Lively").font(FlatTheme.wordmark)
            Spacer()
            FlatIconButton(systemName: "questionmark", label: "How to use Lively") { help = true }
        }
    }

    private func sampleCard(height: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            TimelineView(.animation(minimumInterval: 1/24, paused: paused || reduceMotion || model.isLoadingSource)) { tick in
                let t = reduceMotion ? 1.5 : (paused ? frozen : tick.date.timeIntervalSince(epoch))
                Canvas { context, size in
                    context.withCGContext { Harbor.paint($0, size: size, phase: t.truncatingRemainder(dividingBy: 3)/3) }
                }
            }
            .accessibilityHidden(true)
            LinearGradient(colors: [.clear, FlatTheme.canvas.opacity(0.78)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: FlatTheme.small) {
                    Text("SAMPLE  /  03 S").font(FlatTheme.eyebrow).tracking(1)
                    Text("Sundown").font(FlatTheme.titleFont())
                }
                .foregroundStyle(.white)
                Spacer(minLength: FlatTheme.small)
                Button { Task { await model.open(.sample, autoplay: !reduceMotion) } } label: {
                    Label("Try sample", systemImage: "play.fill")
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .font(FlatTheme.headerFont()).foregroundStyle(FlatTheme.canvas)
                        .padding(.horizontal, FlatTheme.spacing).frame(minHeight: FlatTheme.hit)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(FlatTheme.padding)
        }
        .frame(height: height)
        .overlay(alignment: .topTrailing) {
            if !reduceMotion {
                Button {
                    if paused { epoch = Date().addingTimeInterval(-frozen) }
                    else { frozen = Date().timeIntervalSince(epoch) }
                    paused.toggle()
                } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill")
                        .foregroundStyle(.white).font(FlatTheme.headerFont())
                        .frame(width: 34, height: 34).background(FlatTheme.canvas.opacity(0.5), in: Circle())
                        .frame(width: FlatTheme.hit, height: FlatTheme.hit)
                }
                .accessibilityLabel(paused ? Text("Play sample") : Text("Pause sample"))
                .padding(FlatTheme.spacingTight)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: FlatTheme.heroRadius, style: .continuous))
    }

    private var importActions: some View {
        VStack(spacing: FlatTheme.spacing) {
            PhotosPicker(selection: $movie, matching: .videos, preferredItemEncoding: .current) {
                action("Open video", "film")
            }.buttonStyle(FlatPrimaryButtonStyle())
            PhotosPicker(selection: $photo, matching: .livePhotos, preferredItemEncoding: .current) {
                action("Edit Live Photo", "livephoto")
            }.buttonStyle(FlatSecondaryButtonStyle())
            Button { files = true } label: {
                Label("Open from Files", systemImage: "folder")
                    .font(FlatTheme.headerFont()).frame(minHeight: FlatTheme.hit)
            }.foregroundStyle(FlatTheme.accent)
        }
    }

    private func action(_ title: LocalizedStringKey, _ symbol: String) -> some View {
        HStack(spacing: FlatTheme.spacing) {
            Image(systemName: symbol).font(FlatTheme.bigIcon).frame(width: 28)
            Text(title)
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.right").font(FlatTheme.icon)
        }.frame(minHeight: 34)
    }
}

/// Explain the difference between a Photos save and a portable file at the point of entry.
private struct StudioHelp: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("Choose a clip") {
                    Text("Open a video or Live Photo from Photos. From Files you can also open an original Android Motion Photo JPEG.")
                    Text("Try Sundown to explore the editor without picking a personal video.")
                }
                Section("Choose a cover") {
                    Text("Move the clip to find your moment. Drag the cover slider or step one frame at a time. Hold the comparison button to see the original color.")
                }
                Section("Save or share") {
                    Text("Live Photo saves a new item in Photos with up to three seconds of motion around the cover. Video shares the entire selection.")
                    Text("For Android, share the Motion Photo as a file. Some messaging apps remove video when they resize images.")
                }
                Section("Privacy") {
                    Text("Processing stays on your device. Photos may download selected items from iCloud. Lively asks to add to your library only when you save.")
                }
            }
            .navigationTitle("Lively")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
