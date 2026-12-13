import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject var manager: DownloadManager

    @State private var searchText: String = ""
    @State private var selectedFilter: DownloadFilterTab = .all
    @State private var recordPendingDelete: DownloadRecord?
    @State private var playingItem: (title: String, url: URL)?
    @State private var shareURL: URL?

    private var filteredRecords: [DownloadRecord] {
        manager.records.filter { rec in
            let matchesTab: Bool
            switch selectedFilter {
            case .all:
                matchesTab = true
            case .active:
                matchesTab = rec.status == .downloading || rec.status == .queued || rec.status == .processing || rec.status == .paused
            case .completed:
                matchesTab = rec.status == .completed
            case .failed:
                matchesTab = rec.status == .failed
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchesQuery = q.isEmpty ||
                rec.title.lowercased().contains(q) ||
                rec.platform.displayName.lowercased().contains(q)
            return matchesTab && matchesQuery
        }
    }

    var body: some View {
        let t = manager.l10n

        VStack(spacing: 12) {
            // Header
            HStack {
                Text(t.downloadsTitle)
                    .font(.title2.weight(.bold))
                    .foregroundColor(AppTheme.textPrimary)
                Spacer()
                Text("\(filteredRecords.count)")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AppTheme.primaryContainer))
                    .foregroundColor(AppTheme.textPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            // Search bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(AppTheme.textTertiary)
                TextField(t.hintSearchDownloads, text: $searchText)
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textPrimary)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(AppTheme.textTertiary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AppTheme.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.borderSubtle, lineWidth: 1))
            .padding(.horizontal, 16)

            // Filter Chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    FilterChip(title: t.tabAll, isSelected: selectedFilter == .all) { selectedFilter = .all }
                    FilterChip(title: t.tabActive, isSelected: selectedFilter == .active) { selectedFilter = .active }
                    FilterChip(title: t.tabCompleted, isSelected: selectedFilter == .completed) { selectedFilter = .completed }
                    FilterChip(title: t.tabFailed, isSelected: selectedFilter == .failed) { selectedFilter = .failed }
                }
                .padding(.horizontal, 16)
            }

            if filteredRecords.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 44))
                        .foregroundColor(AppTheme.textTertiary)
                    Text(t.emptyDownloadsTitle)
                        .font(.headline)
                        .foregroundColor(AppTheme.textPrimary)
                    Text(t.emptyDownloadsSubtitle)
                        .font(.subheadline)
                        .foregroundColor(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                }
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredRecords) { rec in
                            downloadRow(rec: rec, t: t)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 100)
                }
            }
        }
        .background(AppTheme.background.ignoresSafeArea())
        .confirmationDialog(
            t.deleteSheetTitle,
            isPresented: Binding(
                get: { recordPendingDelete != nil },
                set: { if !$0 { recordPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let rec = recordPendingDelete {
                Button(t.deleteHistoryOnly) {
                    manager.deleteRecord(id: rec.id, deleteFile: false)
                    recordPendingDelete = nil
                }
                Button(t.deleteFileAndHistory, role: .destructive) {
                    manager.deleteRecord(id: rec.id, deleteFile: true)
                    recordPendingDelete = nil
                }
            }
            Button(t.actionCancel, role: .cancel) {
                recordPendingDelete = nil
            }
        }
        .sheet(item: Binding(
            get: { playingItem.map { PlayableItem(title: $0.title, url: $0.url) } },
            set: { if $0 == nil { playingItem = nil } }
        )) { item in
            MediaPlayerSheet(title: item.title, fileURL: item.url)
        }
        .sheet(item: Binding(
            get: { shareURL.map { ShareableItem(url: $0) } },
            set: { if $0 == nil { shareURL = nil } }
        )) { item in
            ShareSheet(items: [item.url])
        }
    }

    private func downloadRow(rec: DownloadRecord, t: L10n) -> some View {
        NazzelCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AppTheme.cardElevated)
                        Image(systemName: rec.kind == .audio ? "music.note" : "film")
                            .font(.title3)
                            .foregroundColor(AppTheme.textPrimary)
                    }
                    .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(rec.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(AppTheme.textPrimary)
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            Text(statusText(for: rec.status, t: t))
                                .font(.caption2.weight(.bold))
                                .foregroundColor(statusColor(for: rec.status))
                            Text("•")
                                .foregroundColor(AppTheme.textTertiary)
                            Text(rec.qualityLabel)
                                .font(.caption2)
                                .foregroundColor(AppTheme.textSecondary)
                            Text("• \(rec.formattedFileSize)")
                                .font(.caption2)
                                .foregroundColor(AppTheme.textSecondary)
                        }
                    }

                    Spacer()

                    Button {
                        recordPendingDelete = rec
                    } label: {
                        Image(systemName: "trash")
                            .font(.subheadline)
                            .foregroundColor(AppTheme.textTertiary)
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                }

                if rec.status == .downloading || rec.status == .processing || rec.status == .paused || rec.status == .queued {
                    VStack(spacing: 4) {
                        ProgressView(value: rec.progress)
                            .tint(rec.status == .paused ? AppTheme.statusWarning : AppTheme.primary)
                        HStack {
                            Text("\(Int(rec.progress * 100))%")
                            Spacer()
                            if !rec.formattedSpeed.isEmpty {
                                Text(rec.formattedSpeed)
                            }
                            if !rec.formattedETA.isEmpty {
                                Text("• \(rec.formattedETA)")
                            }
                        }
                        .font(.caption2)
                        .foregroundColor(AppTheme.textSecondary)
                    }
                }

                if let err = rec.errorMessage, rec.status == .failed {
                    Text(err)
                        .font(.caption2)
                        .foregroundColor(AppTheme.statusError)
                        .lineLimit(2)
                }

                // Action buttons
                HStack(spacing: 8) {
                    switch rec.status {
                    case .downloading, .queued, .processing:
                        actionPill(title: t.actionPause, icon: "pause.fill") {
                            manager.pauseDownload(id: rec.id)
                        }
                        actionPill(title: t.actionCancel, icon: "xmark", isDestructive: true) {
                            manager.cancelDownload(id: rec.id)
                        }
                    case .paused:
                        actionPill(title: t.actionResume, icon: "play.fill", isPrimary: true) {
                            manager.resumeOrRetryDownload(id: rec.id)
                        }
                        actionPill(title: t.actionCancel, icon: "xmark", isDestructive: true) {
                            manager.cancelDownload(id: rec.id)
                        }
                    case .failed:
                        actionPill(title: t.actionRetry, icon: "arrow.clockwise", isPrimary: true) {
                            manager.resumeOrRetryDownload(id: rec.id)
                        }
                    case .completed:
                        if let fileURL = manager.fileURL(for: rec) {
                            actionPill(title: t.actionPlay, icon: "play.fill", isPrimary: true) {
                                playingItem = (rec.title, fileURL)
                            }
                            if rec.kind == .video {
                                actionPill(title: t.actionSaveToPhotos, icon: "photo.badge.plus") {
                                    manager.saveToPhotos(record: rec)
                                }
                            }
                            actionPill(title: t.actionShare, icon: "square.and.arrow.up") {
                                shareURL = fileURL
                            }
                        }
                    }
                    Spacer()
                }
            }
        }
    }

    private func actionPill(
        title: String,
        icon: String,
        isPrimary: Bool = false,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(
                    isPrimary ? AppTheme.primary :
                    (isDestructive ? AppTheme.statusErrorContainer : AppTheme.cardElevated)
                )
            )
            .foregroundColor(
                isPrimary ? AppTheme.onPrimary :
                (isDestructive ? AppTheme.statusError : AppTheme.textPrimary)
            )
        }
        .buttonStyle(.plain)
    }

    private func statusText(for status: DownloadStatus, t: L10n) -> String {
        switch status {
        case .queued: return t.statusQueued
        case .downloading: return t.statusDownloading
        case .processing: return t.statusProcessing
        case .paused: return t.statusPaused
        case .completed: return t.statusCompleted
        case .failed: return t.statusFailed
        }
    }

    private func statusColor(for status: DownloadStatus) -> Color {
        switch status {
        case .completed: return AppTheme.statusSuccess
        case .failed: return AppTheme.statusError
        case .paused: return AppTheme.statusWarning
        default: return AppTheme.textPrimary
        }
    }
}

private struct PlayableItem: Identifiable {
    let id = UUID()
    let title: String
    let url: URL
}

private struct ShareableItem: Identifiable {
    let id = UUID()
    let url: URL
}
