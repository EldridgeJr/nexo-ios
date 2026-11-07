import SwiftUI
import UIKit
import PhotosUI

struct SettingsScreen: View {
    @EnvironmentObject private var watchlist: WatchlistStore
    @EnvironmentObject private var avatar: AvatarStore
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    @AppStorage("nexo_user_name") private var userName: String = ""
    @AppStorage("nexo_default_sort") private var defaultSortRaw: String = WatchlistSortMode.tickerAZ.rawValue

    @State private var notificationsEnabled = false
    @State private var photosItem: PhotosPickerItem?
    @State private var pendingImage: UIImage?
    @State private var usage: NexoBackendClient.MeResponse?
    @State private var showDeleteConfirm = false
    @State private var accountError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    profileSection
                    watchlistSection
                    notificationsSection
                    accountSection
                    aboutSection
                }
                .padding(20)
            }
            .background(NexoColor.background.ignoresSafeArea())
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await refreshNotificationStatus() }
        .task { usage = try? await NexoBackendClient.shared.me() }
        .confirmationDialog(
            "Konto löschen?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Konto endgültig löschen", role: .destructive) {
                Task {
                    do {
                        try await auth.deleteAccount()
                        dismiss()
                    } catch {
                        accountError = "Löschen fehlgeschlagen: \(error.localizedDescription)"
                    }
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Dein Konto und alle Alarme werden vom Server gelöscht. Das kann nicht rückgängig gemacht werden. Trades und Watchlist bleiben lokal auf diesem iPhone.")
        }
        .sheet(item: Binding(
            get: { pendingImage.map { ImageWrapper(image: $0) } },
            set: { if $0 == nil { pendingImage = nil } }
        )) { wrapper in
            AvatarCropSheet(
                original: wrapper.image,
                onCancel: {
                    pendingImage = nil
                    photosItem = nil
                },
                onSave: { cropped in
                    avatar.setImage(cropped)
                    pendingImage = nil
                    photosItem = nil
                }
            )
        }
    }

    /// Identifiable wrapper so we can use `.sheet(item:)` with a UIImage.
    private struct ImageWrapper: Identifiable {
        let image: UIImage
        var id: ObjectIdentifier { ObjectIdentifier(image) }
    }

    // MARK: - Profile

    private var profileSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NexoLabel(text: "Profil", color: NexoColor.primaryFixed)

            HStack(spacing: 16) {
                avatarThumbnail
                VStack(alignment: .leading, spacing: 8) {
                    PhotosPicker(selection: $photosItem, matching: .images) {
                        Text("FOTO ÄNDERN")
                            .font(NexoFont.space(10, weight: .bold))
                            .tracking(0.18 * 10)
                            .foregroundStyle(NexoColor.primaryFixed)
                    }
                    if avatar.image != nil {
                        Button { avatar.clear() } label: {
                            Text("ENTFERNEN")
                                .font(NexoFont.space(10, weight: .bold))
                                .tracking(0.18 * 10)
                                .foregroundStyle(NexoColor.negative)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .onChange(of: photosItem) { _, newItem in
                Task { await loadPhoto(from: newItem) }
            }

            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Name", size: 9)
                TextField("Name", text: $userName)
                    .font(NexoFont.space(20, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(NexoColor.surfaceLow)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            Text(userName.isEmpty ? "Wird im Briefing-Gruß und auf der PnL-Karte verwendet." : "Wird im Briefing-Gruß verwendet (\"Guten Tag, \(userName)\").")
                .font(NexoFont.manrope(11))
                .foregroundStyle(NexoColor.onSurfaceMuted)
        }
    }

    @ViewBuilder
    private var avatarThumbnail: some View {
        Group {
            if let image = avatar.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(String(userName.first ?? "N").uppercased())
                    .font(NexoFont.space(20, weight: .black))
                    .foregroundStyle(NexoColor.onSurfaceMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        LinearGradient(
                            colors: [NexoColor.surfaceTop, NexoColor.surfaceHigh],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(Circle())
    }

    private func loadPhoto(from item: PhotosPickerItem?) async {
        guard let item,
              let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return }
        await MainActor.run { pendingImage = image }
    }

    // MARK: - Watchlist

    private var watchlistSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NexoLabel(text: "Watchlist", color: NexoColor.primaryFixed)
            VStack(alignment: .leading, spacing: 8) {
                NexoLabel(text: "Standard-Sortierung", size: 9)
                Menu {
                    ForEach(WatchlistSortMode.allCases.filter { $0 != .manual }) { mode in
                        Button {
                            defaultSortRaw = mode.rawValue
                            watchlist.sortMode = mode
                        } label: {
                            Label(mode.label, systemImage: mode.icon)
                        }
                    }
                } label: {
                    HStack {
                        Text(currentSortMode.label)
                            .font(NexoFont.space(15, weight: .bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(NexoColor.onSurfaceVariant)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(NexoColor.surfaceLow)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
        }
    }

    private var currentSortMode: WatchlistSortMode {
        WatchlistSortMode(rawValue: defaultSortRaw) ?? .tickerAZ
    }

    // MARK: - Notifications

    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NexoLabel(text: "Benachrichtigungen", color: NexoColor.primaryFixed)
            HStack(alignment: .center, spacing: 14) {
                Circle()
                    .fill(notificationsEnabled ? NexoColor.positive : NexoColor.negative)
                    .frame(width: 8, height: 8)
                    .shadow(color: notificationsEnabled ? NexoColor.positive : NexoColor.negative, radius: 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(notificationsEnabled ? "Aktiviert" : "Deaktiviert")
                        .font(NexoFont.space(15, weight: .bold))
                        .foregroundStyle(.white)
                    Text(notificationsEnabled
                         ? "Push-Benachrichtigungen für ausgelöste Alarme."
                         : "In den iOS-Einstellungen aktivieren, um Push zu erhalten.")
                        .font(NexoFont.manrope(11))
                        .foregroundStyle(NexoColor.onSurfaceMuted)
                }
                Spacer()
            }
            .padding(16)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 13, weight: .bold))
                    Text("iOS-Einstellungen öffnen")
                        .font(NexoFont.space(11, weight: .bold))
                        .tracking(0.18 * 11)
                }
                .foregroundStyle(NexoColor.primaryFixed)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(NexoColor.primaryFixed.opacity(0.4), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        await MainActor.run {
            notificationsEnabled = settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
        }
    }

    // MARK: - Account

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NexoLabel(text: "Konto", color: NexoColor.primaryFixed)

            if let usage {
                VStack(alignment: .leading, spacing: 0) {
                    aboutRow(label: "KI-Anfragen heute", value: "\(usage.aiRequestsToday) / \(usage.aiDailyLimit)")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(NexoColor.surfaceLow)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }

            accountButton(title: "Abmelden", icon: "rectangle.portrait.and.arrow.right", color: NexoColor.primaryFixed) {
                Task {
                    await auth.signOut()
                    dismiss()
                }
            }

            accountButton(title: "Konto löschen", icon: "trash", color: NexoColor.negative) {
                showDeleteConfirm = true
            }
            .disabled(auth.isWorking)

            if let accountError {
                Text(accountError)
                    .font(NexoFont.manrope(11))
                    .foregroundStyle(NexoColor.negative)
            }
        }
    }

    private func accountButton(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                Text(title.uppercased())
                    .font(NexoFont.space(11, weight: .bold))
                    .tracking(0.18 * 11)
            }
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(color.opacity(0.4), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - About

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NexoLabel(text: "Über", color: NexoColor.primaryFixed)
            VStack(alignment: .leading, spacing: 0) {
                aboutRow(label: "Version", value: appVersion)
                Divider().background(NexoColor.outlineVariant.opacity(0.3))
                aboutRow(label: "Build", value: appBuild)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(NexoColor.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private func aboutRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(NexoFont.manrope(13))
                .foregroundStyle(NexoColor.onSurfaceVariant)
            Spacer()
            Text(value)
                .font(NexoFont.space(13, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.vertical, 12)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    private var appBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }
}
