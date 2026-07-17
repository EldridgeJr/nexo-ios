import Foundation
import SwiftUI
import UIKit

/// Stores the user's profile picture as a JPEG file in Documents/.
/// `@Published` so SettingsScreen + NexoHeader update reactively when changed.
@MainActor
final class AvatarStore: ObservableObject {
    @Published private(set) var image: UIImage?

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("avatar.jpg")
    }

    init() {
        load()
    }

    func setImage(_ image: UIImage) {
        if let data = image.jpegData(compressionQuality: 0.85) {
            try? data.write(to: fileURL, options: [.atomic])
        }
        self.image = image
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
        image = nil
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let img = UIImage(data: data) else { return }
        self.image = img
    }
}
