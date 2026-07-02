import Foundation
import ServiceManagement

/// Manages jk-notify's "Open at Login" registration via `SMAppService` (macOS 13+,
/// the modern API — no separate helper bundle). The OS persists the registration
/// across launches, so this is the single source of truth: we never store a duplicate
/// preference that could drift out of sync with what the system actually does.
enum LoginItem {
    /// The app is registered and will actually open at login.
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Registration succeeded but the user must still approve it in
    /// System Settings › General › Login Items before it takes effect.
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    /// Register or unregister the main app so its login-item state matches `enabled`.
    /// Returns `false` (and logs) if the system call throws, so a toggle can never crash
    /// the app. Callers should re-read `isEnabled`/`needsApproval` afterward to reflect
    /// the real status rather than assuming success.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled { try service.register() }
            } else {
                if service.status == .enabled { try service.unregister() }
            }
            return true
        } catch {
            Log.app("login item \(enabled ? "register" : "unregister") failed: \(error.localizedDescription)")
            return false
        }
    }
}
