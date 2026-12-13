import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var manager: DownloadManager

    @State private var searchText: String = ""
    @State private var filter: LibraryFilterTab = .all
    @State private var sortMode: LibrarySortMode = .newest
    @State private var playingItem: (title: String, url: URL)?
    @State private var shareURL: URL?
    @State private var recordPendingDelete: DownloadRecord?

    private var libraryItems: [DownloadRecord] {
        let filtered = manager.completedDownloads.filter { rec in
            let matchesType: Bool
            switch filter {
            case .all: matchesType = true
            case .video: matchesType = rec.kind == .video
            case .audio: matchesType = rec.kind == .audio
            }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchesQuery = q.isEmpty || rec.title.lowercased().contains(q)
            return matchesType && matchesQuery
        }

        switch sortMode {
        case .newest:
            return filtered.sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
        case .name:
            return filtered.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .size:
            return filtered.sorted { $0.totalBytes > $1.totalBytes }
        }
    }

    var body: some View {
        let t = manager.l10n

        VStack(spacing: 12) {
            HStack {
                Text(t.libraryTitle)
                    .font(.title2.weight(.bold))
                    .foregroundColor(AppTheme.textPrimary)
                Spacer()
                Menu {
                    Button {
                        sortMode = .newest
                    } label: {
                        Label(t.sortNewest, systemImage: sortMode == .newest ? "checkmark" : "clock")
                    }
                    Button {
                        sortMode = .name
                    } label: {
                        Label(t.sortName, systemImage: sortMode == .name ? "checkmark" : "textformat")
                    }
                    Button {
                        sortMode = .size
                    } label: {
                        Label(t.sortSize, systemImage: sortMode == .size ? "checkmark" : "internaldrive")
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down.circle")
                        .font(.title3)
                        .foregroundColor(AppTheme.textPrimary)
                        .padding(6)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(AppTheme.textTertiary)
                TextField(t.hintSearchLibrary, text: $searchText)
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

            HStack(spacing: 8) {
                FilterChip(title: t.tabAll, isSelected: filter == .all) { filter = .all }
                FilterChip(title: t.chipVideo, isSelected: filter == .video) { filter = .video }
                FilterChip(title: t.chipAudio, isSelected: filter == .audio) { filter = .audio }
                Spacer()
            }
            .padding(.horizontal, 16)

            if libraryItems.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(.system(size: 44))
                        .foregroundColor(AppTheme.textTertiary)
                    Text(t.emptyLibraryTitle)
                        .font(.headline)
                        .foregroundColor(AppTheme.textPrimary)
                    Text(t.emptyLibrarySubtitle)
                        .font(.subheadline)
                        .foregroundColor(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                }
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 12) {
                        ForEach(libraryItems) { rec in
                            libraryRow(rec: rec, t: t)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 100)
                }
            }
        }
        .background(AppTheme.background.ignoresSafeArea())
        .sheet(item: Binding(
            get: { playingItem.map { LibraryPlayItem(title: $0.title, url: $0.url) } },
            set: { if $0 == nil { playingItem = nil } }
        )) { item in
            MediaPlayerSheet(title: item.title, fileURL: item.url)
        }
        .sheet(item: Binding(
            get: { shareURL.map { LibraryShareItem(url: $0) } },
            set: { if $0 == nil { shareURL = nil } }
        )) { item in
            ShareSheet(items: [item.url])
        }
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
    }

    private func libraryRow(rec: DownloadRecord, t: L10n) -> some View {
        let fileURL = manager.fileURL(for: rec)

        return NazzelCard {
            HStack(spacing: 12) {
                Button {
                    if let fileURL {
                        playingItem = (rec.title, fileURL)
                    }
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppTheme.cardElevated)
                        Image(systemName: rec.kind == .audio ? "waveform" : "play.fill")
                            .font(.title3)
                            .foregroundColor(AppTheme.textPrimary)
                    }
                    .frame(width: 54, height: 54)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 4) {
                    Text(rec.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(AppTheme.textPrimary)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        Text(rec.kind == .audio ? t.chipAudio : t.chipVideo)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(AppTheme.primaryContainer))
                            .foregroundColor(AppTheme.textPrimary)

                        Text(rec.formattedFileSize)
                            .font(.caption2)
                            .foregroundColor(AppTheme.textSecondary)

                        Text("• \(rec.fileExtension.uppercased())")
                            .font(.caption2)
                            .foregroundColor(AppTheme.textTertiary)
                    }
                }

                Spacer()

                Menu {
                    if let fileURL {
                        Button {
                            playingItem = (rec.title, fileURL)
                        } label: {
                            Label(t.actionPlay, systemImage: "play.fill")
                        }
                        if rec.kind == .video {
                            Button {
                                manager.saveToPhotos(record: rec)
                            } label: {
                                Label(t.actionSaveToPhotos, systemImage: "photo.badge.plus")
                            }
                        }
                        Button {
                            shareURL = fileURL
                        } label: {
                            Label(t.actionShare, systemImage: "square.and.arrow.up")
                        }
                    }
                    Divider()
                    Button(role: .destructive) {
                        recordPendingDelete = rec
                    } label: {
                        Label(t.actionDelete, systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundColor(AppTheme.textSecondary)
                        .padding(6)
                }
            }
        }
    }
}

private struct LibraryPlayItem: Identifiable {
    let id = UUID()
    let title: String
    let url: URL
}

private struct LibraryShareItem: Identifiable {
    let id = UUID()
    let url: URL
}
