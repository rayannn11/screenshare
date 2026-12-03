import ReplayKit

/// Punto de entrada de la extensión de difusión. iOS la arranca cuando el usuario
/// pulsa «Iniciar emisión» y le va pasando los fotogramas de la pantalla.
class SampleHandler: RPBroadcastSampleHandler {
    private var sender: ScreenSender?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard let url = URL(string: Shared.defaultServer) else {
            fail("La dirección del servidor no es válida.")
            return
        }
        // El código lo crea la extensión. La app lo consulta al servidor con el identificador del dispositivo.
        let sender = ScreenSender(baseURL: url, room: Shared.randomCode())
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
