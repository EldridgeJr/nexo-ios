import SwiftUI
import UIKit

/// Lets the user pinch-zoom and pan a picked photo into a circular crop frame.
/// On save, renders the visible portion as a square JPEG written to AvatarStore.
struct AvatarCropSheet: View {
    let original: UIImage
    var onCancel: () -> Void = {}
    var onSave: (UIImage) -> Void = { _ in }

    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var gestureScale: CGFloat = 1
    @GestureState private var gestureOffset: CGSize = .zero

    private let cropDiameter: CGFloat = 280

    var body: some View {
        ZStack {
            NexoColor.background.ignoresSafeArea()

            VStack(spacing: 24) {
                Text("Bild zuschneiden")
                    .font(NexoFont.space(20, weight: .bold))
                    .tracking(-0.02 * 20)
                    .foregroundStyle(.white)
                    .padding(.top, 24)

                cropArea
                    .frame(width: cropDiameter, height: cropDiameter)
                    .clipShape(Circle())
                    .overlay(
                        Circle().stroke(NexoColor.primaryFixed, lineWidth: 2)
                    )

                Text("Pinch zum Zoomen, wischen zum Positionieren.")
                    .font(NexoFont.manrope(12))
                    .foregroundStyle(NexoColor.onSurfaceVariant)

                Spacer()

                HStack(spacing: 12) {
                    Button(action: onCancel) {
                        Text("ABBRECHEN")
                            .font(NexoFont.space(11, weight: .bold))
                            .tracking(0.18 * 11)
                            .foregroundStyle(NexoColor.onSurfaceVariant)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(NexoColor.surfaceLow)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button { onSave(renderCrop()) } label: {
                        Text("SPEICHERN")
                            .font(NexoFont.space(11, weight: .bold))
                            .tracking(0.18 * 11)
                            .foregroundStyle(NexoColor.onPrimaryFixed)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(NexoColor.primaryFixed)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Crop area + gestures

    private var cropArea: some View {
        Image(uiImage: original)
            .resizable()
            .scaledToFill()
            .scaleEffect(scale * gestureScale)
            .offset(x: offset.width + gestureOffset.width,
                    y: offset.height + gestureOffset.height)
            .gesture(
                SimultaneousGesture(
                    MagnificationGesture()
                        .updating($gestureScale) { value, state, _ in state = value }
                        .onEnded { value in
                            scale = max(1, min(scale * value, 5))
                        },
                    DragGesture()
                        .updating($gestureOffset) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            offset.width += value.translation.width
                            offset.height += value.translation.height
                        }
                )
            )
            .animation(.easeOut(duration: 0.2), value: scale)
    }

    // MARK: - Render

    /// Bakes the on-screen transform into a square UIImage.
    /// We model the crop as: the cropDiameter-square viewport over `scaledToFill` of the original.
    private func renderCrop() -> UIImage {
        let outputSize = CGSize(width: 512, height: 512)
        let renderer = UIGraphicsImageRenderer(
            size: outputSize,
            format: {
                let f = UIGraphicsImageRendererFormat.default()
                f.scale = 1
                f.opaque = true
                return f
            }()
        )

        let scaleFactor = outputSize.width / cropDiameter

        return renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: outputSize))

            ctx.cgContext.translateBy(x: outputSize.width / 2, y: outputSize.height / 2)

            // Compute the displayed image size matching SwiftUI's `.scaledToFill` inside cropDiameter.
            let imgSize = original.size
            let imgAspect = imgSize.width / imgSize.height
            var displayed = CGSize(width: cropDiameter, height: cropDiameter)
            if imgAspect > 1 {
                displayed.width = cropDiameter * imgAspect
            } else if imgAspect < 1 {
                displayed.height = cropDiameter / imgAspect
            }

            let drawWidth  = displayed.width  * scale * scaleFactor
            let drawHeight = displayed.height * scale * scaleFactor
            let drawX = offset.width  * scaleFactor - drawWidth  / 2
            let drawY = offset.height * scaleFactor - drawHeight / 2

            original.draw(in: CGRect(x: drawX, y: drawY, width: drawWidth, height: drawHeight))
        }
    }
}
