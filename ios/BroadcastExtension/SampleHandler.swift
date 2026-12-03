import ReplayKit
import UserNotifications

/// Punto de entrada de la extensión de difusión. iOS la arranca cuando el usuario
/// pulsa «Iniciar emisión» y le va pasando los fotogramas de la pantalla.
class SampleHandler: RPBroadcastSampleHandler {
    private var sender: ScreenSender?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        let defaults = Shared.defaults

        // Código: el de la app si hay grupo de datos; si no, la extensión crea uno y lo anuncia.
        var code = defaults.string(forKey: Shared.codeKey) ?? ""
        var announceCode = false
        if code.count != 6 {
            code = Shared.randomCode()
            announceCode = true
        }

        // Servidor: el de la app si lo hay; si no, el que va incluido en el programa.
        var server = (defaults.string(forKey: Shared.serverKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if server.isEmpty { server = Shared.defaultServer }

        guard let url = URL(string: server), url.scheme == "https" || url.scheme == "http" else {
            fail("La dirección del servidor no es válida: \(server)")
            return
        }

        if announceCode { notify(code: code) }

        let sender = ScreenSender(baseURL: url, room: code)
        sender.onFatal = { [weak self] message in self?.fail(message) }
        self.sender = sender
        sender.start()
    }

    override func broadcastFinished() {
        sender?.stop()
        sender = nil
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications() // el código es de un solo uso
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        // De momento solo se envía la imagen. El audio queda para una segunda fase.
        if sampleBufferType == .video {
            sender?.push(sampleBuffer)
        }
    }

    /// Muestra el código en una notificación (y la repite, para que dé tiempo a verla).
    private func notify(code: String) {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = "Código de la emisión: \(code)"
        content.body = "Escríbelo en el otro dispositivo."
        content.sound = .default
        let delays: [TimeInterval?] = [nil, 8, 20]
        for (index, delay) in delays.enumerated() {
            let trigger = delay.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
            let request = UNNotificationRequest(identifier: "code-\(index)", content: content, trigger: trigger)
            center.add(request) { _ in }
        }
    }

    private func fail(_ message: String) {
        finishBroadcastWithError(NSError(
            domain: "ScreenShare", code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        ))
    }
}
