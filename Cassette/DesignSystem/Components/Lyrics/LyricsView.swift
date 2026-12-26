// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import SwiftSonic

/// Full-player lyrics panel. Displays all five ViewModel states with tiered blur on lines.
struct LyricsView: View {
    @Bindable var viewModel: LyricsViewModel
    @State private var choosingFile = false

    var body: some View {
        Group {
            switch viewModel.state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .loaded(let structured):
                loadedContent(structured)

            case .empty:
                emptyState

            case .unsupported:
                unsupportedState

            case .error(let message):
                errorState(message)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if case .loaded = viewModel.state {
                header
            } else if !viewModel.rawFiles.isEmpty {
                header
            }
        }
        .sheet(isPresented: $choosingFile) {
            filePicker
        }
        .onAppear { viewModel.setVisible(true) }
        .onDisappear { viewModel.setVisible(false) }
        // A track change hands this view a brand-new view model, which starts out believing it is
        // not on screen — and `onAppear` does not fire again, because the view itself never left.
        // Without this, the line tracking stopped at the end of the first song and only came back
        // by hiding and showing the panel.
        .onChange(of: ObjectIdentifier(viewModel)) { _, _ in
            choosingFile = false
            viewModel.setVisible(true)
        }
        .onChange(of: viewModel.isPlaying) { _, _ in viewModel.reconcileTracking() }
        .onChange(of: viewModel.pausedPosition) { _, position in
            if let position { viewModel.update(elapsedMs: Int(position * 1000)) }
        }
    }

    // MARK: - Loaded

    @ViewBuilder
    private func loadedContent(_ structured: StructuredLyrics) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 32) {
                    ForEach(Array(structured.line.enumerated()), id: \.offset) { index, line in
                        LyricsLineView(
                            value: line.value,
                            index: index,
                            currentIndex: viewModel.currentLineIndex,
                            isSynced: structured.synced,
                            isTappable: structured.synced && line.start != nil,
                            onTap: { viewModel.userTapped(lineIndex: index) }
                        )
                        .id(index)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 200)
            }
            .scrollIndicators(.hidden)
            .onChange(of: viewModel.currentLineIndex, initial: true) { _, newIndex in
                guard viewModel.autoScrollEnabled,
                      !viewModel.isUserScrolling,
                      let newIndex else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(newIndex, anchor: .center)
                }
            }
            .onScrollPhaseChange { _, newPhase in
                switch newPhase {
                case .interacting:
                    viewModel.userStartedScrolling()
                case .decelerating, .idle:
                    guard viewModel.isUserScrolling else { return }
                    viewModel.userStoppedScrolling()
                default:
                    break
                }
            }
        }
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 16) {
            if !viewModel.rawFiles.isEmpty {
                Button {
                    choosingFile = true
                } label: {
                    Label("Choose lyrics", systemImage: "doc.text.magnifyingglass")
                        .font(.cassetteCellTitle)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.state == .loading)
            }
            if viewModel.availableLanguages.count > 1 {
                Menu {
                    ForEach(viewModel.availableLanguages, id: \.self) { lang in
                        Button(displayName(for: lang)) {
                            viewModel.selectLanguage(lang)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                        Text(displayName(for: viewModel.selectedLanguage ?? "und"))
                    }
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.8))
                }
            }

            Spacer()

            Button {
                viewModel.autoScrollEnabled.toggle()
            } label: {
                Image(systemName: viewModel.autoScrollEnabled
                    ? "arrow.up.arrow.down.circle.fill"
                    : "arrow.up.arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.autoScrollEnabled ? Text("Disable auto-scroll") : Text("Enable auto-scroll"))
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 12)
    }

    private var filePicker: some View {
        NavigationStack {
            List {
                Button {
                    choose(nil)
                } label: {
                    HStack {
                        Label("Server lyrics", systemImage: "music.note.list")
                        Spacer()
                        if viewModel.selectedFile == nil, case .loaded = viewModel.state {
                            Image(systemName: "checkmark")
                        }
                    }
                    .contentShape(Rectangle())
                }
                Section("Original files") {
                    ForEach(Array(viewModel.rawFiles.enumerated()), id: \.element.id) { index, file in
                        Button {
                            choose(file)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
                                    Text(verbatim: file.label ?? "LRC #\(index + 1)")
                                        .font(.cassetteCellTitle)
                                    let hint = file.charset.map { String(localized: "Encoding hint: \($0)") }
                                    Text(verbatim: ["#\(index + 1)", "LRC", hint, file.primaryLang,
                                                    "\(file.size) B"].compactMap { $0 }.joined(separator: " · "))
                                        .font(.cassetteCaption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if viewModel.selectedFile?.id == file.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                            .contentShape(Rectangle())
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .navigationTitle("Choose lyrics")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { choosingFile = false }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: CassetteLayout.lyricsPickerWidth, minHeight: CassetteLayout.lyricsPickerHeight)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }

    private func choose(_ file: RawLyricsFile?) {
        choosingFile = false
        Task { [viewModel] in await viewModel.selectFile(file) }
    }

    // MARK: - Empty states

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note.list")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No lyrics available")
                .font(.cassetteDetailTitle)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var unsupportedState: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Lyrics not supported")
                .font(.cassetteDetailTitle)
                .foregroundStyle(.secondary)
            Text("Update your Navidrome server to enable the songLyrics extension")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.octagon")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Failed to load lyrics")
                .font(.cassetteDetailTitle)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private func displayName(for lang: String) -> String {
        guard lang != "und", lang != "xxx" else { return "—" }
        return Locale.current.localizedString(forLanguageCode: lang)?.capitalized ?? lang.uppercased()
    }
}
