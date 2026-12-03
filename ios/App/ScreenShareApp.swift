import SwiftUI
import ReplayKit
import UserNotifications
import CoreImage.CIFilterBuiltins

@main
struct ScreenShareApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var server: String = {
        let saved = Shared.defaults.string(forKey: Shared.serverKey) ?? ""
        return saved.isEmpty ? Shared.defaultServer : saved
    }()
    @State private var code: String = Shared.defaults.string(forKey: Shared.codeKey) ?? Shared.randomCode()

    private var viewerLink: String {
        server.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/?code=" + code
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("Compartir pantalla").font(.largeTitle.bold())

                if Shared.groupAvailable {
                    // Modo normal: la app y la extensión comparten el código.
                    VStack(spacing: 6) {
                        Text("Código para el espectador").foregroundStyle(.secondary)
                        Text(code)
                            .font(.system(size: 48, weight: .bold, design: .monospaced))
                            .accessibilityLabel("Código \(code.map(String.init).joined(separator: " "))")
                        Button("Generar otro código") { code = Shared.randomCode() }
                            .font(.footnote)
                    }

                    if let qr = ContentView.qrImage(for: viewerLink) {
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 180, height: 180)
                            .accessibilityLabel("Código QR para abrir el visor")
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Servidor").font(.footnote).foregroundStyle(.secondary)
                        TextField("https://…", text: $server)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                            .keyboardType(.URL)
                            .textFieldStyle(.roundedBorder)
                    }
                } else {
                    // Modo sin grupo de datos: la extensión crea el código y lo muestra en una notificación.
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Cómo funciona en esta instalación").font(.headline)
                        Text("1. Pulsa el icono de abajo y elige «ScreenShare Emision» → «Iniciar emisión».")
                        Text("2. Te llegará una notificación con un código de 6 cifras.")
                        Text("3. En el otro dispositivo abre:")
                        Text(Shared.defaultServer)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                        Text("y escribe ese código.")
                        Text("Si no ves la notificación, actívalas en Ajustes → Notificaciones → ScreenShare.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                VStack(spacing: 8) {
                    Text("Para empezar, pulsa este icono y elige «Iniciar emisión»:")
                        .multilineTextAlignment(.center)
                    BroadcastPicker().frame(width: 72, height: 72)
                    Text("Para parar, pulsa la barra roja de iOS o vuelve a este icono.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)
            }
            .padding(24)
        }
        .onChange(of: code) { _ in save() }
        .onChange(of: server) { _ in save() }
        .onAppear {
            save()
            // La extensión usa el permiso de notificaciones de la app para mostrar el código.
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    private func save() {
        // Si hay grupo de datos, la extensión leerá estos valores al empezar la emisión.
        Shared.defaults.set(code, forKey: Shared.codeKey)
        Shared.defaults.set(server.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Shared.serverKey)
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

/// Botón del sistema que abre el selector de emisión de iOS limitado a nuestra extensión.
struct BroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 72, height: 72))
        picker.preferredExtension = Shared.extensionBundleID
        picker.showsMicrophoneButton = false
        return picker
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
