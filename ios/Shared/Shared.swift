import Foundation
import UIKit

// Este archivo debe estar en LOS DOS targets (la app y la extensión de difusión).
enum Shared {
    /// Servidor al que se conectan la app y la extensión.
    static let defaultServer = "https://screenshare-g5xs.onrender.com"

    /// La extensión es siempre «<bundle de la app>.broadcast», aunque la herramienta de instalación cambie el bundle.
    static var extensionBundleID: String {
        (Bundle.main.bundleIdentifier ?? "com.screenshare.app") + ".broadcast"
    }

    /// Identificador del dispositivo: es el MISMO en la app y en su extensión, sin necesidad de App Group.
    /// La extensión se lo manda al servidor al emitir, y la app se lo pregunta para saber qué código se creó.
    static var deviceID: String {
        (UIDevice.current.identifierForVendor?.uuidString ?? "00000000-0000-0000-0000-000000000000").lowercased()
    }

    static func randomCode() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }
}
