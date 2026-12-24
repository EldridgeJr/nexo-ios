import AuthenticationServices
import Foundation
import SwiftUI

extension Notification.Name {
    /// Posted after the local session is cleared (sign-out, account deletion, expiry),
    /// so user-scoped caches like the alerts list can reset.
    static let nexoDidSignOut = Notification.Name("nexoDidSignOut")
}

/// Owns the signed-in state. Sign in with Apple → backend `/auth/apple` → Nexo session token
/// in the Keychain (`SessionStore`). All backend calls read the token from there.
@MainActor
final class AuthStore: ObservableObject {
    @Published private(set) var isSignedIn: Bool
    @Published private(set) var isWorking = false
    @Published var errorMessage: String?

    /// Last APNs token iOS gave us; re-registered with the backend after each sign-in.
    static let apnsTokenKey = "nexo_apns_token"

    private let client = NexoBackendClient.shared
    private var expiryObserver: NSObjectProtocol?

    init() {
        isSignedIn = SessionStore.shared.current != nil
        expiryObserver = NotificationCenter.default.addObserver(
            forName: .nexoSessionExpired, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.clearLocalSession() }
        }
    }

    deinit {
        if let expiryObserver { NotificationCenter.default.removeObserver(expiryObserver) }
    }

    // MARK: - Sign in

    func configure(_ request: ASAuthorizationAppleIDRequest) {
        request.requestedScopes = [.fullName]
    }

    func handle(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled { return }
            errorMessage = error.localizedDescription
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let identityToken = String(data: tokenData, encoding: .utf8) else {
                errorMessage = "Apple hat kein gültiges Token geliefert."
                return
            }
            await signIn(identityToken: identityToken, credential: credential)
        }
    }

    private func signIn(identityToken: String, credential: ASAuthorizationAppleIDCredential) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await client.signInWithApple(identityToken: identityToken)
            SessionStore.shared.save(.init(
                token: response.token,
                userId: response.userId,
                appleUserId: credential.user
            ))
            // Apple only sends the name on the very first authorization; keep it as the greeting name.
            let defaults = UserDefaults.standard
            if let given = credential.fullName?.givenName, !given.isEmpty,
               (defaults.string(forKey: "nexo_user_name") ?? "").isEmpty {
                defaults.set(given, forKey: "nexo_user_name")
            }
            errorMessage = nil
            isSignedIn = true
            await Self.registerStoredPushToken()
        } catch {
            errorMessage = "Anmeldung fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    /// Signs out if the user revoked Nexo under Settings → Apple ID → Sign in with Apple.
    func verifyAppleCredential() async {
        guard let appleUserId = SessionStore.shared.current?.appleUserId else { return }
        let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: appleUserId)
        if state == .revoked || state == .notFound {
            clearLocalSession()
        }
    }

    // MARK: - Sign out / delete

    func signOut() async {
        // Stop pushes to this phone for this account; best effort.
        if let token = UserDefaults.standard.string(forKey: Self.apnsTokenKey) {
            try? await client.unregisterDevice(token: token)
        }
        clearLocalSession()
    }

    /// Deletes the account and all server-side data. Throws so the UI can show the failure.
    func deleteAccount() async throws {
        isWorking = true
        defer { isWorking = false }
        try await client.deleteAccount()
        clearLocalSession()
    }

    private func clearLocalSession() {
        guard isSignedIn || SessionStore.shared.current != nil else { return }
        SessionStore.shared.clear()
        isSignedIn = false
        NotificationCenter.default.post(name: .nexoDidSignOut, object: nil)
    }

    // MARK: - Push token

    /// Called by the app delegate when iOS issues a token, and after each sign-in.
    static func registerStoredPushToken() async {
        guard SessionStore.shared.token != nil,
              let token = UserDefaults.standard.string(forKey: apnsTokenKey) else { return }
        do {
            try await NexoBackendClient.shared.registerDevice(token: token)
        } catch {
            print("Failed to register APNs token with backend: \(error.localizedDescription)")
        }
    }
}
