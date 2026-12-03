import Foundation

// Este archivo debe estar en LOS DOS targets (la app y la extensión de difusión).
enum Shared {
    /// Grupo de datos compartido entre la app y la extensión. Al instalar con Sideloadly/AltStore
    /// el identificador puede cambiar: AltStore lo deja en la clave ALTAppGroups del Info.plist.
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

    /// false si el sistema no concede el grupo de datos (entonces la extensión no podría leer el código).
    static var groupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
    }

    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }
}
