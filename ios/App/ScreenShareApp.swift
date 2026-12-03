import SwiftUI
import ReplayKit
import CoreImage.CIFilterBuiltins

@main
struct ScreenShareApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

/// Pregunta al servidor cada 2 s qué código tiene la emisión activa de ESTE dispositivo.
final class CodeMonitor: ObservableObject {
    @Published var code: String?
    @Published var viewerConnected = false
    @Published var serverReachable = true

    private var timer: Timer?

    func start() {
        stop()
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        guard var comps = URLComponents(string: Shared.defaultServer + "/my-code") else { return }
        comps.queryItems = [URLQueryItem(name: "device", value: Shared.deviceID)]
        guard let url = comps.url else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard error == nil, let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    self.serverReachable = false
                    return
                }
                self.serverReachable = true
                self.code = json["code"] as? String
                self.viewerConnected = (json["viewer"] as? Bool) ?? false
            }
        }.resume()
    }
}

struct ContentView: View {
    @StateObject private var monitor = CodeMonitor()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text("Compartir pantalla").font(.largeTitle.bold())

                if let code = monitor.code {
                    VStack(spacing: 8) {
                        Label("Emisión activa", systemImage: "dot.radiowaves.left.and.right")
                            .foregroundColor(.green)
                        Text("Código para el espectador")
                            .foregroundStyle(.secondary)
                        Text(code)
                            .font(.system(size: 54, weight: .bold, design: .monospaced))
                            .accessibilityLabel("Código \(code.map(String.init).joined(separator: " "))")
                        if let qr = ContentView.qrImage(for: Shared.defaultServer + "/?code=" + code) {
                            Image(uiImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 170, height: 170)
                                .accessibilityLabel("Código QR para abrir el visor")
                        }
                        Text(monitor.viewerConnected ? "Espectador conectado" : "Esperando a que alguien entre…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    VStack(spacing: 8) {
                        Text("Sin emisión activa").font(.headline)
                        Text("Pulsa el botón azul, elige «ScreenShare Emision» y pulsa «Iniciar emisión». El código aparecerá aquí cuando empiece.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                    }
                }

                // Botón grande y visible. Encima lleva el selector real de iOS, casi transparente, que es el que recibe el toque.
                ZStack {
                    RoundedRectangle(cornerRadius: 16).fill(Color.blue)
                    Text("Iniciar emisión")
                        .font(.title2.bold())
                        .foregroundColor(.white)
                    BroadcastPicker().opacity(0.02)
                }
                .frame(height: 68)

                Text("Para parar: toca la barra roja de arriba de iOS y elige «Detener», o vuelve a pulsar el botón azul.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                VStack(spacing: 4) {
                    Text("El otro dispositivo debe abrir esta dirección:")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(Shared.defaultServer)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                }

                if !monitor.serverReachable {
                    Text("No se puede contactar con el servidor. Si es la primera vez en un rato, puede estar despertando: espera medio minuto.")
                        .font(.footnote)
                        .foregroundColor(.orange)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
        }
        .onAppear { monitor.start() }
        .onDisappear { monitor.stop() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { monitor.start() } else { monitor.stop() }
        }
    }

    static func qrImage(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Selector del sistema de iOS: su botón interno ocupa todo el espacio para que se pueda tocar en cualquier parte.
final class FullSizePicker: RPSystemBroadcastPickerView {
    override func layoutSubviews() {
        super.layoutSubviews()
        for view in subviews { view.frame = bounds }
    }
}

struct BroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> FullSizePicker {
        let picker = FullSizePicker(frame: CGRect(x: 0, y: 0, width: 300, height: 68))
        picker.preferredExtension = Shared.extensionBundleID
        picker.showsMicrophoneButton = false
        return picker
    }
    func updateUIView(_ uiView: FullSizePicker, context: Context) {}
}
