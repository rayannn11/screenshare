import ReplayKit

/// Punto de entrada de la extensión de difusión. iOS la arranca cuando el usuario
/// pulsa «Iniciar emisión» y le va pasando los fotogramas de la pantalla.
class SampleHandler: RPBroadcastSampleHandler {
    private var sender: ScreenSender?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        let defaults = Shared.defaults
        guard
            let code = defaults.string(forKey: Shared.codeKey), code.count == 6,
            let server = defaults.string(forKey: Shared.serverKey),
            let url = URL(string: server), url.scheme == "https" || url.scheme == "http"
        else {
            fail("Abre primero la app para configurar el servidor y el código.")
            return
        }
        let sender = ScreenSender(baseURL: url, room: code)
        sender.onFatal = { [weak self] message in self?.fail(message) }
        self.sender = sender
        sender.start()
    }

    override func broadcastFinished() {
        sender?.stop()
        sender = nil
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        // De momento solo se envía la imagen. El audio queda para una segunda fase.
        if sampleBufferType == .video {
            sender?.push(sampleBuffer)
        }
    }

    private func fail(_ message: String) {
        finishBroadcastWithError(NSError(
            domain: "ScreenShare", code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        ))
    }
}
