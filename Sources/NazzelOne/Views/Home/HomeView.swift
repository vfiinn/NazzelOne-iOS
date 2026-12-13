import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject var manager: DownloadManager
    @Binding var selectedTab: Int

    @State private var urlInput: String = ""
    @State private var clipboardURL: String?
    @State private var isAnalyzing: Bool = false
    @State private var analysisError: String?
    @State private var analyzedMedia: AnalyzedMedia?
    @State private var selectedKind: MediaKind = .video
    @State private var selectedFormat: MediaFormatOption?

    @State private var showNotificationsSheet = false
    @State private var duplicateRecord: DownloadRecord?
    @State private var pendingFormatForDuplicate: MediaFormatOption?
    @State private var previewPlayerFile: (title: String, url: URL)?

    var body: some View {
        let t = manager.l10n

        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                headerBar(t: t)

                if let clip = clipboardURL, !clip.isEmpty, clip != urlInput {
                    clipboardBanner(clip: clip, t: t)
                }

                smartInputCard(t: t)

                if isAnalyzing {
                    NazzelCard {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(t.analyzingWait)
                                .font(.subheadline)
                                .foregroundColor(AppTheme.textSecondary)
                            Spacer()
                        }
                    }
                }

                if let errorText = analysisError {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(AppTheme.statusError)
                        Text(errorText)
                            .font(.footnote)
                            .foregroundColor(AppTheme.statusError)
                        Spacer()
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(AppTheme.statusErrorContainer)
                    )
                }

                if let media = analyzedMedia {
                    mediaPreviewCard(media: media, t: t)
                }

                activeDownloadSection(t: t)
                quickOverviewSection(t: t)
                supportedPlatformsSection(t: t)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 100)
        }
        .background(AppTheme.background.ignoresSafeArea())
        .onAppear {
            selectedKind = manager.settings.audioOnlyDefault ? .audio : .video
            checkClipboard()
        }
        .sheet(isPresented: $showNotificationsSheet) {
            NotificationsSheetView()
                .environmentObject(manager)
        }
        .sheet(item: Binding(
            get: { previewPlayerFile.map { IdentifiableURL(title: $0.title, url: $0.url) } },
            set: { if $0 == nil { previewPlayerFile = nil } }
        )) { item in
            MediaPlayerSheet(title: item.title, fileURL: item.url)
        }
        .alert(t.duplicateTitle, isPresented: Binding(
            get: { duplicateRecord != nil },
            set: { if !$0 { duplicateRecord = nil; pendingFormatForDuplicate = nil } }
        )) {
            if let existing = duplicateRecord, let fileURL = manager.fileURL(for: existing) {
                Button(t.actionOpenExisting) {
                    previewPlayerFile = (existing.title, fileURL)
                }
            }
            Button(t.actionDownloadAgain) {
                if let media = analyzedMedia, let fmt = pendingFormatForDuplicate {
                    startDownloadNow(media: media, format: fmt)
                }
            }
            Button(t.actionCancel, role: .cancel) {}
        } message: {
            Text(t.duplicateMessage)
        }
    }

    // MARK: - Subviews

    private func headerBar(t: L10n) -> some View {
        HStack(spacing: 12) {
            NazzelLogoView(size: 44)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(t.appBrand)
                        .font(.title2.weight(.bold))
                        .foregroundColor(AppTheme.textPrimary)

                    Text("iOS")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(AppTheme.primary))
                        .foregroundColor(AppTheme.onPrimary)
                }
                Text(t.appSlogan)
                    .font(.caption)
                    .foregroundColor(AppTheme.textSecondary)
            }

            Spacer()

            Button {
                showNotificationsSheet = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 18))
                        .foregroundColor(AppTheme.textPrimary)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(AppTheme.cardBackground))
                        .overlay(Circle().stroke(AppTheme.borderSubtle, lineWidth: 1))

                    if manager.unreadNotificationsCount > 0 {
                        Circle()
                            .fill(AppTheme.statusError)
                            .frame(width: 10, height: 10)
                            .offset(x: -2, y: 2)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func clipboardBanner(clip: String, t: L10n) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "link.badge.plus")
                .foregroundColor(AppTheme.textPrimary)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.clipboardDetectedTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppTheme.textPrimary)
                Text(clip)
                    .font(.caption2)
                    .foregroundColor(AppTheme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(t.actionAnalyze) {
                urlInput = clip
                clipboardURL = nil
                analyzeCurrentURL(quickDownload: false)
            }
            .font(.caption.weight(.bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(AppTheme.primary))
            .foregroundColor(AppTheme.onPrimary)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AppTheme.clipboardBannerBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppTheme.borderSubtle, lineWidth: 1)
        )
    }

    private func smartInputCard(t: L10n) -> some View {
        NazzelCard {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.smartInputTitle)
                        .font(.headline.weight(.bold))
                        .foregroundColor(AppTheme.textPrimary)
                    Text(t.smartInputSubtitle)
                        .font(.caption)
                        .foregroundColor(AppTheme.textSecondary)
                }

                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .foregroundColor(AppTheme.textTertiary)

                    TextField(t.hintPasteLink, text: $urlInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .environment(\.layoutDirection, .leftToRight)
                        .font(.subheadline)
                        .foregroundColor(AppTheme.textPrimary)
                        .submitLabel(.go)
                        .onSubmit {
                            dismissKeyboard()
                            analyzeCurrentURL(quickDownload: false)
                        }

                    if !urlInput.isEmpty {
                        Button {
                            urlInput = ""
                            analyzedMedia = nil
                            analysisError = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(AppTheme.textTertiary)
                        }
                    }

                    Button {
                        if let paste = UIPasteboard.general.string {
                            urlInput = MediaExtractorService.shared.extractFirstURLString(from: paste)
                            clipboardURL = nil
                        }
                    } label: {
                        Text(t.actionPaste)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 10).fill(AppTheme.cardElevated))
                            .foregroundColor(AppTheme.textPrimary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(AppTheme.inputBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AppTheme.inputStroke, lineWidth: 1)
                )

                HStack(spacing: 10) {
                    Button {
                        analyzeCurrentURL(quickDownload: false)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                            Text(t.actionAnalyze)
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AppTheme.primary))
                        .foregroundColor(AppTheme.onPrimary)
                    }
                    .disabled(isAnalyzing)

                    Button {
                        analyzeCurrentURL(quickDownload: true)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bolt.fill")
                            Text(t.actionQuickDownload)
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AppTheme.cardElevated))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(AppTheme.borderSubtle, lineWidth: 1)
                        )
                        .foregroundColor(AppTheme.textPrimary)
                    }
                    .disabled(isAnalyzing)
                }
            }
        }
    }

    private func mediaPreviewCard(media: AnalyzedMedia, t: L10n) -> some View {
        let options = selectedKind == .video ? media.videoFormats : media.audioFormats

        return NazzelCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    AsyncImage(url: media.thumbnailURL) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            ZStack {
                                AppTheme.cardElevated
                                Image(systemName: media.platform.systemImage)
                                    .font(.title2)
                                    .foregroundColor(AppTheme.textTertiary)
                            }
                        }
                    }
                    .frame(width: 92, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(media.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(AppTheme.textPrimary)
                            .lineLimit(2)

                        HStack(spacing: 8) {
                            Label(media.platform.displayName, systemImage: media.platform.systemImage)
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(AppTheme.textSecondary)

                            if let dur = media.formattedDuration {
                                Text("• \(dur)")
                                    .font(.caption2)
                                    .foregroundColor(AppTheme.textTertiary)
                            }
                        }
                    }
                    Spacer()
                }

                // Video / Audio Segmented Picker
                HStack(spacing: 8) {
                    FilterChip(title: t.typeVideo, isSelected: selectedKind == .video) {
                        selectedKind = .video
                        selectedFormat = pickPreferredFormat(from: media.videoFormats)
                    }
                    if !media.audioFormats.isEmpty {
                        FilterChip(title: t.typeAudio, isSelected: selectedKind == .audio) {
                            selectedKind = .audio
                            selectedFormat = media.audioFormats.first
                        }
                    }
                }

                // Quality list
                if !options.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(t.availableQualities)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppTheme.textSecondary)

                        ForEach(options) { fmt in
                            let chosen = selectedFormat?.id == fmt.id
                            Button {
                                selectedFormat = fmt
                            } label: {
                                HStack {
                                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(chosen ? AppTheme.primary : AppTheme.textTertiary)
                                    Text(fmt.label)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundColor(AppTheme.textPrimary)
                                    Spacer()
                                    if let sz = fmt.formattedSize {
                                        Text(sz)
                                            .font(.caption)
                                            .foregroundColor(AppTheme.textSecondary)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(chosen ? AppTheme.primaryContainer : AppTheme.inputBackground)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(chosen ? AppTheme.primary : AppTheme.borderSubtle, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button {
                    if let fmt = selectedFormat ?? options.first {
                        attemptStartDownload(media: media, format: fmt)
                    }
                } label: {
                    HStack {
                        Image(systemName: "arrow.down.circle.fill")
                        Text(t.actionStartDownload)
                    }
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AppTheme.primary))
                    .foregroundColor(AppTheme.onPrimary)
                }
            }
        }
    }

    private func activeDownloadSection(t: L10n) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(t.sectionActiveDownload)
                    .font(.headline.weight(.bold))
                    .foregroundColor(AppTheme.textPrimary)
                Spacer()
                Button(t.actionViewAll) {
                    selectedTab = 1
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(AppTheme.textSecondary)
            }

            if let active = manager.activeDownloads.first {
                NazzelCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(active.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(AppTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text("\(Int(active.progress * 100))%")
                                .font(.caption.weight(.bold))
                                .foregroundColor(AppTheme.textPrimary)
                        }
                        ProgressView(value: active.progress)
                            .tint(AppTheme.primary)
                        HStack {
                            Text(active.qualityLabel)
                            Spacer()
                            if !active.formattedSpeed.isEmpty {
                                Text(active.formattedSpeed)
                            }
                            if !active.formattedETA.isEmpty {
                                Text("• \(active.formattedETA)")
                            }
                        }
                        .font(.caption2)
                        .foregroundColor(AppTheme.textSecondary)
                    }
                }
            } else {
                NazzelCard {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal")
                            .foregroundColor(AppTheme.textTertiary)
                        Text(t.noActiveDownload)
                            .font(.subheadline)
                            .foregroundColor(AppTheme.textSecondary)
                        Spacer()
                    }
                }
            }
        }
    }

    private func quickOverviewSection(t: L10n) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t.sectionQuickOverview)
                .font(.headline.weight(.bold))
                .foregroundColor(AppTheme.textPrimary)

            HStack(spacing: 10) {
                statTile(value: "\(manager.completedDownloads.count)", title: t.statCompleted, icon: "checkmark.circle.fill")
                statTile(value: "\(manager.completedVideosCount)", title: t.statVideos, icon: "film.fill")
                statTile(value: "\(manager.completedAudiosCount)", title: t.statAudios, icon: "waveform")
            }
        }
    }

    private func statTile(value: String, title: String, icon: String) -> some View {
        Button {
            selectedTab = 2
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textSecondary)
                Text(value)
                    .font(.title2.weight(.bold))
                    .foregroundColor(AppTheme.textPrimary)
                Text(title)
                    .font(.caption)
                    .foregroundColor(AppTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppTheme.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.borderSubtle, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func supportedPlatformsSection(t: L10n) -> some View {
        let items: [(String, String, String)] = [
            (t.platformYouTube, t.quickYouTubeSub, "play.rectangle.fill"),
            (t.platformFacebook, t.quickFacebookSub, "play.tv.fill"),
            (t.platformTikTok, t.quickTikTokSub, "music.note"),
            (t.platformInstagram, t.quickInstagramSub, "camera.fill")
        ]

        return VStack(alignment: .leading, spacing: 10) {
            Text(t.quickActionsTitle)
                .font(.headline.weight(.bold))
                .foregroundColor(AppTheme.textPrimary)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(items, id: \.0) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: item.2)
                            .font(.title3)
                            .foregroundColor(AppTheme.textPrimary)
                        Text(item.0)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(AppTheme.textPrimary)
                        Text(item.1)
                            .font(.caption2)
                            .foregroundColor(AppTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(AppTheme.cardBackground))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.borderSubtle, lineWidth: 1))
                }
            }
        }
    }

    // MARK: - Actions

    private func checkClipboard() {
        guard UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings,
              let raw = UIPasteboard.general.string else { return }
        let extracted = MediaExtractorService.shared.extractFirstURLString(from: raw)
        if extracted.lowercased().hasPrefix("http://") || extracted.lowercased().hasPrefix("https://") {
            clipboardURL = extracted
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func analyzeCurrentURL(quickDownload: Bool) {
        dismissKeyboard()
        let trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = manager.l10n
        guard !trimmed.isEmpty else {
            analysisError = t.errorEmptyUrl
            return
        }

        analysisError = nil
        isAnalyzing = true
        analyzedMedia = nil

        Task {
            do {
                let media = try await MediaExtractorService.shared.analyze(rawInput: trimmed)
                isAnalyzing = false
                analyzedMedia = media

                let preferAudio = manager.settings.audioOnlyDefault && !media.audioFormats.isEmpty
                selectedKind = preferAudio ? .audio : (media.videoFormats.isEmpty ? .audio : .video)
                let chosen = selectedKind == .audio
                    ? media.audioFormats.first
                    : pickPreferredFormat(from: media.videoFormats)
                selectedFormat = chosen

                if quickDownload, let chosen {
                    attemptStartDownload(media: media, format: chosen)
                }
            } catch ExtractorError.invalidURL {
                isAnalyzing = false
                analysisError = t.errorInvalidUrl
            } catch {
                isAnalyzing = false
                analysisError = t.errorUnsupportedUrl
            }
        }
    }

    private func pickPreferredFormat(from formats: [MediaFormatOption]) -> MediaFormatOption? {
        let target = manager.settings.defaultQuality.targetHeight
        if let bestUnder = formats.first(where: { $0.resolutionHeight <= target }) {
            return bestUnder
        }
        return formats.first
    }

    private func attemptStartDownload(media: AnalyzedMedia, format: MediaFormatOption) {
        if let existing = manager.findExistingCompletedDownload(for: media.canonicalKey) {
            duplicateRecord = existing
            pendingFormatForDuplicate = format
            return
        }
        startDownloadNow(media: media, format: format)
    }

    private func startDownloadNow(media: AnalyzedMedia, format: MediaFormatOption) {
        manager.enqueue(media: media, format: format)
        manager.showToast(manager.l10n.statusDownloading)
        selectedTab = 1
    }
}

private struct IdentifiableURL: Identifiable {
    let id = UUID()
    let title: String
    let url: URL
}
