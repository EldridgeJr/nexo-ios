import SwiftUI
import PhotosUI
import Photos

/// The card preview plus actions (share / save to Photos). Reused both as a pushed
/// step right after creating a trade and as a standalone sheet from the history list.
struct PnLCardContent: View {
    @EnvironmentObject private var store: TradesStore
    @AppStorage("nexo_user_name") private var storedName: String = ""

    private var nickname: String {
        let trimmed = storedName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Nexo Trader" : trimmed
    }

    /// Local, mutable copy so edits reflect immediately without re-presenting.
    @State private var trade: Trade

    @State private var rendered: UIImage?
    @State private var showSaved = false
    @State private var toastText = "In Fotos gesichert"
    @State private var backgroundImage: UIImage?
    @State private var inColor = false
    @State private var grain = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var showEdit = false

    init(trade: Trade) {
        _trade = State(initialValue: trade)
    }

    /// Height reserved for the control rows below the card (incl. spacing). When a
    /// custom photo is set an extra row of style toggles (color · grain) appears.
    private var controlsHeight: CGFloat { backgroundImage == nil ? 132 : 188 }

    /// Fit the tall 9:16 card within the available area (both width and height).
    private func scale(in size: CGSize) -> CGFloat {
        let availW = size.width - 48
        let availH = size.height - controlsHeight - 48   // room for controls + breathing space
        return min(1, min(availW / PnLCard.size.width, availH / PnLCard.size.height))
    }

    var body: some View {
        GeometryReader { geo in
            let s = scale(in: geo.size)
            VStack(spacing: 20) {
                Spacer(minLength: 0)

                PnLCard(trade: trade, nickname: nickname, backgroundImage: backgroundImage,
                        backgroundInColor: inColor, backgroundGrain: grain)
                    .scaleEffect(s, anchor: .center)
                    .frame(width: PnLCard.size.width * s,
                           height: PnLCard.size.height * s)
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 12)

                Spacer(minLength: 0)

                controls
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .padding(.vertical, 20)
        .background(NexoColor.background.ignoresSafeArea())
        .task {
            backgroundImage = store.backgroundImage(for: trade)
            inColor = trade.backgroundInColor ?? false
            grain = trade.backgroundGrain ?? false
            render()
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await loadPicked(item) }
        }
        .sheet(isPresented: $showEdit) {
            AddTradeSheet(editingTrade: trade, onSaved: { updated in
                trade = updated
                render()
            })
            .environmentObject(store)
        }
        .overlay(alignment: .top) {
            if showSaved {
                savedToast.padding(.top, 12).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            // Secondary row: edit · background (· reset when a photo is set).
            HStack(spacing: 12) {
                Button { showEdit = true } label: {
                    actionLabel(title: "Bearbeiten", icon: "pencil", filled: false)
                }
                .buttonStyle(.plain)

                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    actionLabel(
                        title: backgroundImage == nil ? "Hintergrund" : "Bild",
                        icon: "photo", filled: false
                    )
                }

                if backgroundImage != nil {
                    Button { resetBackground() } label: {
                        actionLabel(title: "Standard", icon: "arrow.uturn.backward", filled: false)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Style toggles — only meaningful while a custom photo is set.
            if backgroundImage != nil {
                HStack(spacing: 12) {
                    Button { toggleColor() } label: {
                        actionLabel(
                            title: "Farbe",
                            icon: inColor ? "drop.fill" : "drop",
                            filled: inColor
                        )
                    }
                    .buttonStyle(.plain)

                    Button { toggleGrain() } label: {
                        actionLabel(
                            title: "Körnung",
                            icon: grain ? "circle.grid.3x3.fill" : "circle.grid.3x3",
                            filled: grain
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Primary action.
            Button { save() } label: {
                actionLabel(title: "Speichern", icon: "square.and.arrow.down", filled: true)
            }
            .buttonStyle(.plain)
            .disabled(rendered == nil)
            .opacity(rendered == nil ? 0.5 : 1)
        }
        .padding(.horizontal, 24)
    }

    private func actionLabel(title: String, icon: String, filled: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 13, weight: .bold))
            Text(title.uppercased())
                .font(NexoFont.space(11, weight: .bold))
                .tracking(0.08 * 11)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(filled ? NexoColor.onPrimaryFixed : .white)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.vertical, 14)
        .background(filled ? NexoColor.primaryFixed : NexoColor.surfaceTop)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private var savedToast: some View {
        Text(toastText)
            .font(NexoFont.space(11, weight: .bold))
            .tracking(0.15 * 11)
            .foregroundStyle(NexoColor.onPrimaryFixed)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(NexoColor.primaryFixed)
            .clipShape(Capsule())
    }

    // MARK: - Rendering & actions

    private func toggleColor() {
        inColor.toggle()
        trade.backgroundInColor = inColor
        store.setBackgroundStyle(inColor: inColor, grain: grain, for: trade)
        render()
    }

    private func toggleGrain() {
        grain.toggle()
        trade.backgroundGrain = grain
        store.setBackgroundStyle(inColor: inColor, grain: grain, for: trade)
        render()
    }

    @MainActor private func render() {
        let renderer = ImageRenderer(
            content: PnLCard(trade: trade, nickname: nickname, backgroundImage: backgroundImage,
                             backgroundInColor: inColor, backgroundGrain: grain)
        )
        // Native card is 1080×1920; scale 1 already yields a full-res share image.
        renderer.scale = 1
        // Transparent outside the rounded corners (PNG keeps the alpha; JPEG would not).
        renderer.isOpaque = false
        rendered = renderer.uiImage
    }

    private func loadPicked(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let img = UIImage(data: data) else { return }
        store.setBackgroundImage(img, for: trade)
        backgroundImage = img
        render()
    }

    private func resetBackground() {
        store.clearBackgroundImage(for: trade)
        backgroundImage = nil
        inColor = false
        grain = false
        pickerItem = nil
        render()
    }

    private func save() {
        // Use PNG data so the rounded (transparent) corners are preserved —
        // creationRequestForAsset(from: UIImage) would re-encode as opaque JPEG.
        guard let img = rendered, let png = img.pngData() else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { showSaveError() }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, data: png, options: nil)
            } completionHandler: { success, _ in
                DispatchQueue.main.async {
                    if success { showSavedToast() } else { showSaveError() }
                }
            }
        }
    }

    @MainActor private func showSavedToast() {
        toastText = "In Fotos gesichert"
        withAnimation { showSaved = true }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { showSaved = false }
        }
    }

    @MainActor private func showSaveError() {
        toastText = "Speichern nicht erlaubt – Fotozugriff prüfen"
        withAnimation { showSaved = true }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation { showSaved = false }
        }
    }
}

/// Standalone presentation of a card (from the history list).
struct PnLCardSheet: View {
    let trade: Trade
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PnLCardContent(trade: trade)
                .navigationTitle("PnL-Karte")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Schließen") { dismiss() }
                            .foregroundStyle(NexoColor.primaryFixed)
                    }
                }
        }
        .preferredColorScheme(.dark)
    }
}
