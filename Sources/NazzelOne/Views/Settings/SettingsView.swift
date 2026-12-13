import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var manager: DownloadManager
    @State private var freeSpace: String = PersistenceStore.shared.availableDiskSpaceString()

    var body: some View {
        let t = manager.l10n

        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Text(t.settingsTitle)
                    .font(.title2.weight(.bold))
                    .foregroundColor(AppTheme.textPrimary)

                // Appearance & Language
                settingsGroup(title: t.settingsGroupAppearance) {
                    VStack(spacing: 14) {
                        HStack {
                            Label(t.settingThemeTitle, systemImage: "circle.lefthalf.filled")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(AppTheme.textPrimary)
                            Spacer()
                            Picker("", selection: $manager.settings.themeMode) {
                                Text(t.themeSystem).tag(AppThemeMode.system)
                                Text(t.themeLight).tag(AppThemeMode.light)
                                Text(t.themeDark).tag(AppThemeMode.dark)
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 200)
                        }

                        Divider().background(AppTheme.divider)

                        HStack {
                            Label(t.settingLanguageTitle, systemImage: "globe")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(AppTheme.textPrimary)
                            Spacer()
                            Picker("", selection: $manager.settings.language) {
                                Text("العربية").tag(AppLanguage.ar)
                                Text("English").tag(AppLanguage.en)
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 180)
                        }
                    }
                }

                // Download Preferences
                settingsGroup(title: t.settingsGroupDownload) {
                    VStack(spacing: 14) {
                        HStack {
                            Label(t.settingDefaultQuality, systemImage: "sparkles.tv")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(AppTheme.textPrimary)
                            Spacer()
                            Picker("", selection: $manager.settings.defaultQuality) {
                                ForEach(DefaultQualityPreference.allCases, id: \.self) { q in
                                    Text(q.rawValue.uppercased()).tag(q)
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        Divider().background(AppTheme.divider)

                        Toggle(isOn: $manager.settings.audioOnlyDefault) {
                            Label(t.settingAudioOnly, systemImage: "music.note")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(AppTheme.textPrimary)
                        }
                        .tint(AppTheme.primary)

                        Divider().background(AppTheme.divider)

                        Toggle(isOn: $manager.settings.autoSaveToPhotos) {
                            Label(t.settingAutoSavePhotos, systemImage: "photo.on.rectangle")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(AppTheme.textPrimary)
                        }
                        .tint(AppTheme.primary)

                        Divider().background(AppTheme.divider)

                        Stepper(value: $manager.settings.concurrencyLimit, in: 1...5) {
                            HStack {
                                Label(t.settingConcurrency, systemImage: "arrow.down.to.line.compact")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(AppTheme.textPrimary)
                                Spacer()
                                Text("\(manager.settings.concurrencyLimit)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundColor(AppTheme.textSecondary)
                            }
                        }

                        Divider().background(AppTheme.divider)

                        Toggle(isOn: $manager.settings.notificationsEnabled) {
                            Label(t.settingNotifications, systemImage: "bell.badge")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(AppTheme.textPrimary)
                        }
                        .tint(AppTheme.primary)
                    }
                }

                // Storage
                settingsGroup(title: t.settingsGroupStorage) {
                    VStack(spacing: 14) {
                        HStack {
                            Label(t.settingStorageSpace, systemImage: "internaldrive")
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(AppTheme.textPrimary)
                            Spacer()
                            Text(freeSpace)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(AppTheme.textSecondary)
                        }

                        Divider().background(AppTheme.divider)

                        Button {
                            PersistenceStore.shared.cleanTempCache()
                            freeSpace = PersistenceStore.shared.availableDiskSpaceString()
                            manager.showToast(t.cleanCacheSuccess)
                        } label: {
                            HStack {
                                Label(t.settingCleanCache, systemImage: "trash.slash")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(AppTheme.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.forward")
                                    .font(.caption)
                                    .foregroundColor(AppTheme.textTertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                // About & Privacy
                settingsGroup(title: t.settingsGroupAbout) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            NazzelLogoView(size: 46)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Nazzel One iOS")
                                    .font(.headline.weight(.bold))
                                    .foregroundColor(AppTheme.textPrimary)
                                Text("v2.0.0 • Native Swift & AVFoundation")
                                    .font(.caption)
                                    .foregroundColor(AppTheme.textSecondary)
                            }
                        }

                        Text(t.aboutDescription)
                            .font(.caption)
                            .foregroundColor(AppTheme.textSecondary)

                        Divider().background(AppTheme.divider)

                        VStack(alignment: .leading, spacing: 4) {
                            Label(t.privacyTitle, systemImage: "lock.shield.fill")
                                .font(.caption.weight(.bold))
                                .foregroundColor(AppTheme.textPrimary)
                            Text(t.privacyDesc)
                                .font(.caption2)
                                .foregroundColor(AppTheme.textSecondary)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Label(t.drmTitle, systemImage: "exclamationmark.shield.fill")
                                .font(.caption.weight(.bold))
                                .foregroundColor(AppTheme.textPrimary)
                            Text(t.drmDesc)
                                .font(.caption2)
                                .foregroundColor(AppTheme.textSecondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 100)
        }
        .background(AppTheme.background.ignoresSafeArea())
        .onAppear {
            freeSpace = PersistenceStore.shared.availableDiskSpaceString()
        }
    }

    private func settingsGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundColor(AppTheme.textSecondary)
                .padding(.horizontal, 4)
            NazzelCard {
                content()
            }
        }
    }
}
