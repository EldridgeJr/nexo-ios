import UIKit

/// Card backgrounds per month: one photo and one small style file each, in Documents/month_card_bg.
struct MonthCardStore {
    private struct Style: Codable {
        var inColor: Bool
        var grain: Bool
    }

    var directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        .appendingPathComponent("month_card_bg", isDirectory: true)

    func background(for month: YearMonth) -> CardBackground {
        guard let data = try? Data(contentsOf: photo(month)), let image = UIImage(data: data) else {
            return CardBackground()
        }
        let saved = (try? Data(contentsOf: style(month))).flatMap { try? JSONDecoder().decode(Style.self, from: $0) }
        return CardBackground(image: image, inColor: saved?.inColor ?? false, grain: saved?.grain ?? false)
    }

    /// Stores a new photo, or removes photo and style when `image` is nil.
    func setPhoto(_ image: UIImage?, for month: YearMonth) {
        guard let image else {
            try? FileManager.default.removeItem(at: photo(month))
            try? FileManager.default.removeItem(at: style(month))
            return
        }
        write(image.jpegData(compressionQuality: 0.9), to: photo(month))
    }

    func setStyle(inColor: Bool, grain: Bool, for month: YearMonth) {
        write(try? JSONEncoder().encode(Style(inColor: inColor, grain: grain)), to: style(month))
    }

    private func photo(_ month: YearMonth) -> URL { directory.appendingPathComponent("\(month.id).jpg") }
    private func style(_ month: YearMonth) -> URL { directory.appendingPathComponent("\(month.id).json") }

    private func write(_ data: Data?, to url: URL) {
        guard let data else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic])
        } catch {
            print("month card bg save failed: \(error.localizedDescription)")
        }
    }
}
