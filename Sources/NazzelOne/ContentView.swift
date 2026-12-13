import SwiftUI

struct ContentView: View {
    @EnvironmentObject var manager: DownloadManager
    @State private var selectedTab: Int = 0

    var body: some View {
        let t = manager.l10n

        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case 0:
                    HomeView(selectedTab: $selectedTab)
                case 1:
                    DownloadsView()
                case 2:
                    LibraryView()
                default:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Floating Nazzel monochrome navigation pill
            HStack(spacing: 4) {
                navTabButton(index: 0, title: t.navHome, icon: "house.fill")
                navTabButton(index: 1, title: t.navDownloads, icon: "arrow.down.circle.fill", badge: manager.activeDownloads.count)
                navTabButton(index: 2, title: t.navLibrary, icon: "play.square.stack.fill")
                navTabButton(index: 3, title: t.navSettings, icon: "gearshape.fill")
            }
            .padding(6)
            .background(
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().stroke(AppTheme.borderSubtle, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.14), radius: 14, y: 6)
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            // Toast notification banner
            if let toast = manager.toastMessage {
                VStack {
                    Text(toast)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(AppTheme.primary))
                        .foregroundColor(AppTheme.onPrimary)
                        .shadow(color: Color.black.opacity(0.2), radius: 10, y: 4)
                        .padding(.top, 12)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.3), value: manager.toastMessage)
            }
        }
        .background(AppTheme.background.ignoresSafeArea())
    }

    private func navTabButton(index: Int, title: String, icon: String, badge: Int = 0) -> some View {
        let isSelected = selectedTab == index
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedTab = index
            }
        } label: {
            HStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                    if badge > 0 && !isSelected {
                        Circle()
                            .fill(AppTheme.statusSuccess)
                            .frame(width: 7, height: 7)
                            .offset(x: 3, y: -2)
                    }
                }
                if isSelected {
                    Text(title)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, isSelected ? 14 : 12)
            .padding(.vertical, 10)
            .frame(maxWidth: isSelected ? .infinity : nil)
            .background(
                Capsule()
                    .fill(isSelected ? AppTheme.primary : Color.clear)
            )
            .foregroundColor(isSelected ? AppTheme.onPrimary : AppTheme.textSecondary)
        }
        .buttonStyle(.plain)
    }
}
