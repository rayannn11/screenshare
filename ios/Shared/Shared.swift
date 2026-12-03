import Foundation

// Este archivo debe estar en LOS DOS targets (la app y la extensión de difusión).
enum Shared {
    /// Servidor por defecto. Se usa si la app no puede pasar su configuración a la extensión.
    static let defaultServer = "https://screenshare-g5xs.onrender.com"

    /// Grupo de datos compartido entre la app y la extensión. Con instalaciones gratuitas (Sideloadly/AltStore)
    /// iOS a veces no lo concede; entonces la extensión genera su propio código y lo muestra en una notificación.
    private static let defaultAppGroup = "group.com.screenshare.app"

    static var appGroup: String {
        if let groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
           let first = groups.first {
            return first
        }
        return defaultAppGroup
    }

    /// La extensión es siempre «<bundle de la app>.broadcast», aunque la herramienta de instalación cambie el bundle.
    static var extensionBundleID: String {
        (Bundle.main.bundleIdentifier ?? "com.screenshare.app") + ".broadcast"
    }

    static let codeKey = "roomCode"
    static let serverKey = "serverURL"

    /// false si el sistema no concede el grupo de datos.
    static var groupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
    }

    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }

    static func randomCode() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }
}
