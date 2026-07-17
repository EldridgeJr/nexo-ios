import SwiftUI

/// Full-screen preview of the user's profile picture. Tap anywhere to dismiss.
struct AvatarPreviewSheet: View {
    @EnvironmentObject private var avatar: AvatarStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                if let image = avatar.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 280, height: 280)
                        .clipShape(Circle())
                        .overlay(
                            Circle()
                                .stroke(NexoColor.primaryFixed.opacity(0.2), lineWidth: 2)
                        )
                        .shadow(color: NexoColor.primaryFixed.opacity(0.15), radius: 30)
                }

                Spacer()
            }

            VStack {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(NexoColor.surfaceLow)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(20)
                }
                Spacer()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .preferredColorScheme(.dark)
    }
}
