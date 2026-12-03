import Foundation

/// Cliente WebSocket mínimo para hablar con el servidor de señalización.
final class SignalingClient {
    var onMessage: (([String: Any]) -> Void)?
    var onClosed: (() -> Void)?

    private var task: URLSessionWebSocketTask?
    private var closedByUs = false

    func connect(baseURL: URL) {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return }
        comps.scheme = (comps.scheme == "http") ? "ws" : "wss"
        comps.path = "/ws"
        guard let url = comps.url else { return }
        let task = URLSession.shared.webSocketTask(with: url)
        self.task = task
        task.resume()
        receive()
    }

    func send(_ object: [String: Any]) {
        guard
            let data = try? JSONSerialization.data(withJSONObject: object),
            let text = String(data: data, encoding: .utf8)
        else { return }
        task?.send(.string(text)) { _ in }
    }

    func close() {
        closedByUs = true
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }

    private func receive() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                if case .string(let text) = message,
                   let data = text.data(using: .utf8),
                   let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    self.onMessage?(object)
                }
                self.receive()
            case .failure:
                if !self.closedByUs { self.onClosed?() }
            }
        }
    }
}
