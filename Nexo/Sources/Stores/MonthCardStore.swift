import UIKit

/// Card backgrounds per month ("2026-04") or year ("2026"): one photo and one small style file each, in Documents/month_card_bg.
struct MonthCardStore {
    private struct Style: Codable {
        var inColor: Bool
        var grain: Bool
    }

    var directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        .appendingPathComponent("month_card_bg", isDirectory: true)

    func background(for id: String) -> CardBackground {
        guard let data = try? Data(contentsOf: photo(id)), let image = UIImage(data: data) else {
            return CardBackground()
        }
        let saved = (try? Data(contentsOf: style(id))).flatMap { try? JSONDecoder().decode(Style.self, from: $0) }
        return CardBackground(image: image, inColor: saved?.inColor ?? false, grain: saved?.grain ?? false)
    }

    /// Stores a new photo, or removes photo and style when `image` is nil.
    func setPhoto(_ image: UIImage?, for id: String) {
        guard let image else {
            try? FileManager.default.removeItem(at: photo(id))
            try? FileManager.default.removeItem(at: style(id))
            return
        }
        write(image.jpegData(compressionQuality: 0.9), to: photo(id))
    }

    func setStyle(inColor: Bool, grain: Bool, for id: String) {
        write(try? JSONEncoder().encode(Style(inColor: inColor, grain: grain)), to: style(id))
    }

    private func photo(_ id: String) -> URL { directory.appendingPathComponent("\(id).jpg") }
    private func style(_ id: String) -> URL { directory.appendingPathComponent("\(id).json") }

    private func write(_ data: Data?, to url: URL) {
        guard let data else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic])
        } catch {
            print("card bg save failed: \(error.localizedDescription)")
        }
    }
}
