import AuthenticationServices
import SwiftUI

/// Shown whenever nobody is signed in. Sign in with Apple is the only account method.
struct SignInScreen: View {
    @EnvironmentObject private var auth: AuthStore

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            Image("NexoLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)

            Text("NEXO")
                .font(NexoFont.space(34, weight: .black))
                .tracking(0.12 * 34)
                .foregroundStyle(.white)
                .padding(.top, 20)

            Text("Watchlist, Earnings-Kalender und Alarme für dein Options-Trading.")
                .font(NexoFont.manrope(15))
                .foregroundStyle(NexoColor.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .padding(.top, 12)
                .padding(.horizontal, 32)

            Spacer()

            VStack(spacing: 14) {
                SignInWithAppleButton(.signIn) { request in
                    auth.configure(request)
                } onCompletion: { result in
                    Task { await auth.handle(result) }
                }
                .signInWithAppleButtonStyle(.white)
                .frame(height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .disabled(auth.isWorking)
                .overlay {
                    if auth.isWorking {
                        ProgressView().tint(.black)
                    }
                }

                if let message = auth.errorMessage {
                    Text(message)
                        .font(NexoFont.manrope(12))
                        .foregroundStyle(NexoColor.negative)
                        .multilineTextAlignment(.center)
                }

                Text("Dein Konto speichert nur deine Alarme und Push-Geräte. Trades und Watchlist bleiben auf diesem iPhone. Keine Anlageberatung.")
                    .font(NexoFont.manrope(11))
                    .foregroundStyle(NexoColor.onSurfaceMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NexoColor.background.ignoresSafeArea())
    }
}
