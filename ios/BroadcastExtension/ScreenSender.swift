import Foundation
import ReplayKit
import WebRTC   // Swift Package: https://github.com/stasel/WebRTC

/// Envía la pantalla por WebRTC a UN visor.
/// Flujo: se une a la sala como «sender» → cuando entra un visor crea la oferta →
/// intercambia answer/candidates → el vídeo va directo (o por TURN si la red lo exige).
final class ScreenSender: NSObject {
    var onFatal: ((String) -> Void)?

    private let baseURL: URL
    private let room: String
    private let signaling = SignalingClient()

    private let factory: RTCPeerConnectionFactory
    private let videoSource: RTCVideoSource
    private let capturer: RTCVideoCapturer
    private var peer: RTCPeerConnection?
    private var iceServers: [RTCIceServer] = [RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])]
    private let queue = DispatchQueue(label: "screenshare.sender")

    init(baseURL: URL, room: String) {
        self.baseURL = baseURL
        self.room = room
        factory = RTCPeerConnectionFactory(
            encoderFactory: RTCDefaultVideoEncoderFactory(),
            decoderFactory: RTCDefaultVideoDecoderFactory()
        )
        videoSource = factory.videoSource(forScreenCast: true)
        capturer = RTCVideoCapturer(delegate: videoSource)
        // La extensión tiene muy poca memoria (~50 MB): limitamos tamaño y fps.
        videoSource.adaptOutputFormat(toWidth: 720, height: 1280, fps: 24)
        super.init()
    }

    // MARK: - Ciclo de vida

    func start() {
        loadConfig { [weak self] in
            guard let self else { return }
            self.signaling.onMessage = { [weak self] msg in self?.queue.async { self?.handle(msg) } }
            self.signaling.onClosed = { [weak self] in self?.onFatal?("Se perdió la conexión con el servidor.") }
            self.signaling.connect(baseURL: self.baseURL)
            self.signaling.send(["type": "join", "role": "sender", "room": self.room, "device": Shared.deviceID])
        }
    }

    func stop() {
        signaling.close()
        queue.sync {
            peer?.close()
            peer = nil
        }
    }

    /// Descarga la lista de servidores STUN/TURN del servidor (si falla, se usa el STUN por defecto).
    private func loadConfig(completion: @escaping () -> Void) {
        let url = baseURL.appendingPathComponent("config")
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            defer { completion() }
            guard
                let self, let data,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let list = json["iceServers"] as? [[String: Any]]
            else { return }
            let servers: [RTCIceServer] = list.compactMap { item in
                let urls: [String]
                if let many = item["urls"] as? [String] { urls = many }
                else if let one = item["urls"] as? String { urls = [one] }
                else { return nil }
                return RTCIceServer(
                    urlStrings: urls,
                    username: item["username"] as? String,
                    credential: item["credential"] as? String
                )
            }
            if !servers.isEmpty { self.iceServers = servers }
        }.resume()
    }

    // MARK: - Señalización

    private func handle(_ msg: [String: Any]) {
        switch msg["type"] as? String {
        case "viewer-joined":
            startOffer()
        case "answer":
            if let sdp = msg["sdp"] as? String {
                peer?.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: sdp)) { _ in }
            }
        case "candidate":
            if let c = msg["candidate"] as? [String: Any], let sdp = c["candidate"] as? String {
                let index = (c["sdpMLineIndex"] as? NSNumber)?.int32Value ?? 0
                peer?.add(RTCIceCandidate(sdp: sdp, sdpMLineIndex: index, sdpMid: c["sdpMid"] as? String)) { _ in }
            }
        case "viewer-left":
            peer?.close()
            peer = nil
        case "error":
            let reason = msg["reason"] as? String ?? "desconocido"
            onFatal?(reason == "code-in-use"
                ? "Ese código ya está en uso. Genera otro en la app."
                : "El servidor rechazó la conexión (\(reason)).")
        default:
            break
        }
    }

    private func startOffer() {
        peer?.close()

        let config = RTCConfiguration()
        config.iceServers = iceServers
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let pc = factory.peerConnection(with: config, constraints: constraints, delegate: self) else {
            onFatal?("No se pudo crear la conexión WebRTC.")
            return
        }
        peer = pc

        let track = factory.videoTrack(with: videoSource, trackId: "screen0")
        if let rtpSender = pc.add(track, streamIds: ["stream0"]) {
            let params = rtpSender.parameters
            for encoding in params.encodings {
                encoding.maxBitrateBps = NSNumber(value: 2_500_000)   // 2,5 Mbps: buena nitidez sin saturar el wifi
                encoding.maxFramerate = NSNumber(value: 24)
            }
            rtpSender.parameters = params
        }

        pc.offer(for: constraints) { [weak self] sdp, _ in
            guard let self, let sdp else { return }
            pc.setLocalDescription(sdp) { error in
                guard error == nil else { return }
                self.signaling.send(["type": "offer", "sdp": sdp.sdp])
            }
        }
    }

    // MARK: - Fotogramas

    func push(_ sampleBuffer: CMSampleBuffer) {
        guard
            CMSampleBufferIsValid(sampleBuffer),
            CMSampleBufferDataIsReady(sampleBuffer),
            let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return }

        var rotation = RTCVideoRotation._0
        if let attachment = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber,
           let orientation = CGImagePropertyOrientation(rawValue: attachment.uint32Value) {
            switch orientation {
            case .left: rotation = ._90
            case .right: rotation = ._270
            case .down: rotation = ._180
            default: rotation = ._0
            }
        }

        let seconds = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        let timestampNs = Int64(seconds * Double(NSEC_PER_SEC))
        let frame = RTCVideoFrame(buffer: RTCCVPixelBuffer(pixelBuffer: pixelBuffer), rotation: rotation, timeStampNs: timestampNs)
        videoSource.capturer(capturer, didCapture: frame)
    }
}

// MARK: - RTCPeerConnectionDelegate

extension ScreenSender: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        signaling.send([
            "type": "candidate",
            "candidate": [
                "candidate": candidate.sdp,
                "sdpMid": candidate.sdpMid ?? "",
                "sdpMLineIndex": candidate.sdpMLineIndex,
            ] as [String: Any],
        ])
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}
