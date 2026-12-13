import SwiftUI

@main
struct NazzelOneApp: App {
    @StateObject private var manager = DownloadManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(manager)
                .preferredColorScheme(colorScheme)
                .environment(\.layoutDirection, manager.settings.language == .ar ? .rightToLeft : .leftToRight)
        }
    }

    private var colorScheme: ColorScheme? {
        switch manager.settings.themeMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
