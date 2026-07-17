import SwiftUI
import UIKit
import ImageIO

/// Bounded NSCache for downsampled logos. Caps total memory ~30 MB.
private enum LogoCache {
    static let shared: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.countLimit = 200
        c.totalCostLimit = 30 * 1024 * 1024
        return c
    }()
}

/// Drop-in replacement for `AsyncImage` that downsamples to the display size
/// before caching, avoiding the giant decoded UIImage problem.
///
/// Finnhub/Yahoo serve logos up to 1000×1000 PNGs — decoded at native size that's
/// ~4 MB each, and with ~50+ AsyncImages in the watchlist + briefing + chancen +
/// alerts views, memory blows up quickly. This view decodes at the actual display
/// size (e.g. 44pt × 3x = 132×132 px) — typically ~70 KB per image.
struct CachedRemoteImage<Placeholder: View>: View {
    let url: URL?
    let pointSize: CGFloat
    @ViewBuilder var placeholder: () -> Placeholder

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                placeholder()
            }
        }
        .task(id: url) { await load() }
    }

    private func load() async {
        guard let url else {
            await MainActor.run { image = nil }
            return
        }
        let key = url as NSURL
        if let cached = LogoCache.shared.object(forKey: key) {
            await MainActor.run { image = cached }
            return
        }
        let scale = displayScale > 0 ? displayScale : 3
        let target = CGSize(width: pointSize, height: pointSize)
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let downsampled = Self.downsample(data: data, to: target, scale: scale) else { return }
            LogoCache.shared.setObject(downsampled, forKey: key, cost: data.count)
            await MainActor.run { image = downsampled }
        } catch {
            // silent — placeholder stays
        }
    }

    private static func downsample(data: Data, to pointSize: CGSize, scale: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let maxDim = max(pointSize.width, pointSize.height) * scale
        let opts: CFDictionary = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDim,
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, opts) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
