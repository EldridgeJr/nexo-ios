import SwiftUI

struct NexoHeader: View {
    let route: Route
    var onAvatar: () -> Void = {}
    var onSettings: () -> Void = {}
    var onCalculator: () -> Void = {}

    @EnvironmentObject private var avatar: AvatarStore
    @AppStorage("nexo_user_name") private var userName: String = "Eldridge"

    private var avatarLetter: String {
        String(userName.first ?? "E").uppercased()
    }

    var body: some View {
        HStack {
            HStack(spacing: 12) {
                Button(action: onAvatar) {
                    Group {
                        if let image = avatar.image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Text(avatarLetter)
                                .font(NexoFont.space(12, weight: .black))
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
                    .frame(width: 36, height: 36)
                    .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Text("NEXO")
                    .font(NexoFont.space(22, weight: .black))
                    .tracking(-0.04 * 22)
                    .foregroundStyle(NexoColor.primaryFixed)
            }
            Spacer()
            HStack(spacing: 4) {
                Button(action: onCalculator) {
                    Image(systemName: "function")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                Button(action: onSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(NexoColor.background.ignoresSafeArea(edges: .top))
    }
}
