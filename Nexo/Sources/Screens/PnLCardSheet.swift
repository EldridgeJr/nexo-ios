import SwiftUI
import PhotosUI
import Photos

/// Custom photo behind a card and how it is treated.
struct CardBackground {
    var image: UIImage?
    var inColor = false
    var grain = false
}

/// Card for a single logged trade. Reused both as a pushed step right after creating
/// a trade and as a standalone sheet from the history list.
struct PnLCardContent: View {
    @EnvironmentObject private var store: TradesStore
    /// Local, mutable copy so edits reflect immediately without re-presenting.
    @State private var trade: Trade
    @State private var showEdit = false
    @AppStorage(PnLCardData.hidesAmountsKey) private var hidesAmounts = false

    init(trade: Trade) {
        _trade = State(initialValue: trade)
    }

    var body: some View {
        PnLCardEditor(
            data: PnLCardData(trade: trade, hidesAmounts: hidesAmounts),
            background: CardBackground(
                image: store.backgroundImage(for: trade),
                inColor: trade.backgroundInColor ?? false,
                grain: trade.backgroundGrain ?? false
            ),
            onPhoto: { image in
                if let image {
                    store.setBackgroundImage(image, for: trade)
                } else {
                    store.clearBackgroundImage(for: trade)
                }
                reload()
            },
            onStyle: { inColor, grain in
                store.setBackgroundStyle(inColor: inColor, grain: grain, for: trade)
                reload()
            },
            onEdit: { showEdit = true }
        )
        .sheet(isPresented: $showEdit) {
            AddTradeSheet(editingTrade: trade, onSaved: { trade = $0 })
                .environmentObject(store)
        }
    }

    /// Keeps the local copy in step, so a later edit does not save an outdated background.
    private func reload() {
        trade = store.trades.first { $0.id == trade.id } ?? trade
    }
}

/// The card preview plus actions: background photo, style, save to Photos.
/// Persisting the background is up to the caller.
struct PnLCardEditor: View {
    let data: PnLCardData
    /// Evaluated once on appear, since it reads the photo from disk.
    private let loadBackground: () -> CardBackground
    /// New photo, or nil when the photo is removed.
    let onPhoto: (UIImage?) -> Void
    let onStyle: (_ inColor: Bool, _ grain: Bool) -> Void
    let onEdit: (() -> Void)?

    @AppStorage("nexo_user_name") private var storedName: String = ""
    @AppStorage(PnLCardData.hidesAmountsKey) private var hidesAmounts = false

    private var nickname: String {
        let trimmed = storedName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Nexo Trader" : trimmed
    }

    @State private var rendered: UIImage?
    @State private var showSaved = false
    @State private var toastText = "In Fotos gesichert"
    @State private var backgroundImage: UIImage?
    @State private var inColor = false
    @State private var grain = false
    @State private var pickerItem: PhotosPickerItem?

    /// `background` is the starting state; later changes are reported through the callbacks.
    init(
        data: PnLCardData,
        background: @autoclosure @escaping () -> CardBackground,
        onPhoto: @escaping (UIImage?) -> Void,
        onStyle: @escaping (_ inColor: Bool, _ grain: Bool) -> Void,
        onEdit: (() -> Void)? = nil
    ) {
        self.data = data
        self.loadBackground = background
        self.onPhoto = onPhoto
        self.onStyle = onStyle
        self.onEdit = onEdit
    }

    /// Height reserved for the control rows below the card (incl. spacing).
    private let controlsHeight: CGFloat = 188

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

                PnLCard(data: data, nickname: nickname, backgroundImage: backgroundImage,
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
            let background = loadBackground()
            backgroundImage = background.image
            inColor = background.inColor
            grain = background.grain
            render()
        }
        .onChange(of: data) { _, _ in render() }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await loadPicked(item) }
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
                if let onEdit {
                    Button(action: onEdit) {
                        actionLabel(title: "Bearbeiten", icon: "pencil", filled: false)
                    }
                    .buttonStyle(.plain)
                }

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

            // Toggles; color and grain are only meaningful while a custom photo is set.
            HStack(spacing: 12) {
                Button { hidesAmounts.toggle() } label: {
                    actionLabel(
                        title: "Ohne Betrag",
                        icon: hidesAmounts ? "eye.slash.fill" : "eye.slash",
                        filled: hidesAmounts
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(hidesAmounts ? .isSelected : [])

                if backgroundImage != nil {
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
        onStyle(inColor, grain)
        render()
    }

    private func toggleGrain() {
        grain.toggle()
        onStyle(inColor, grain)
        render()
    }

    @MainActor private func render() {
        let renderer = ImageRenderer(
            content: PnLCard(data: data, nickname: nickname, backgroundImage: backgroundImage,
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
        onPhoto(img)
        backgroundImage = img
        render()
    }

    private func resetBackground() {
        onPhoto(nil)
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
