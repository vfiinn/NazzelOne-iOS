import AVKit
import SwiftUI
import UIKit

struct NazzelLogoView: View {
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.15, green: 0.15, blue: 0.16), Color(red: 0.04, green: 0.04, blue: 0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 1)
                )

            Image(systemName: "arrow.down.to.line.compact")
                .font(.system(size: size * 0.48, weight: .bold))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
    }
}

struct NazzelCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(AppTheme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(AppTheme.borderSubtle, lineWidth: 1)
            )
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(isSelected ? AppTheme.primary : AppTheme.chipInactiveBg)
                )
                .overlay(
                    Capsule()
                        .stroke(isSelected ? Color.clear : AppTheme.chipInactiveStroke, lineWidth: 1)
                )
                .foregroundColor(isSelected ? AppTheme.onPrimary : AppTheme.textSecondary)
        }
        .buttonStyle(.plain)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct MediaPlayerSheet: View {
    let title: String
    let fileURL: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let player {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        player?.pause()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .onAppear {
                let avPlayer = AVPlayer(url: fileURL)
                self.player = avPlayer
                avPlayer.play()
            }
            .onDisappear {
                player?.pause()
                player = nil
            }
        }
    }
}

struct NotificationsSheetView: View {
    @EnvironmentObject var manager: DownloadManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let t = manager.l10n
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()
                if manager.notifications.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "bell.slash")
                            .font(.system(size: 40))
                            .foregroundColor(AppTheme.textTertiary)
                        Text(t.emptyNotificationsTitle)
                            .font(.headline)
                            .foregroundColor(AppTheme.textPrimary)
                        Text(t.emptyNotificationsSubtitle)
                            .font(.subheadline)
                            .foregroundColor(AppTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                } else {
                    List {
                        ForEach(manager.notifications) { item in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: item.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                    .foregroundColor(item.isError ? AppTheme.statusError : AppTheme.statusSuccess)
                                    .font(.title3)
                                    .padding(.top, 2)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(AppTheme.textPrimary)
                                    Text(item.body)
                                        .font(.caption)
                                        .foregroundColor(AppTheme.textSecondary)
                                        .lineLimit(2)
                                    Text(item.createdAt, style: .relative)
                                        .font(.caption2)
                                        .foregroundColor(AppTheme.textTertiary)
                                }
                            }
                            .listRowBackground(AppTheme.cardBackground)
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle(t.notificationsCenterTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t.actionCancel) { dismiss() }
                }
                if !manager.notifications.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button(t.actionClearNotifications) {
                            manager.clearNotifications()
                        }
                        .foregroundColor(AppTheme.statusError)
                    }
                }
            }
            .onAppear {
                manager.markAllNotificationsRead()
            }
        }
    }
}
