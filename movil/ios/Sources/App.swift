import Network
import SwiftUI
import VisionKit

// Paleta zinc, como shadcn: un tema oscuro fijo.
extension Color {
    static let zinc950 = Color(hex: 0x09090B)
    static let zinc925 = Color(hex: 0x0F0F11)
    static let zinc900 = Color(hex: 0x18181B)
    static let zinc800 = Color(hex: 0x27272A)
    static let zinc700 = Color(hex: 0x3F3F46)
    static let zinc400 = Color(hex: 0xA1A1AA)
    static let zinc50 = Color(hex: 0xFAFAFA)
    static let lime = Color(hex: 0xA3E635)
    static let red = Color(hex: 0xF87171)

    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

func geist(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .custom("Geist", size: size).weight(weight) }

@main
struct MandoApp: App {
    @AppStorage("pairing") private var savedPairing = ""
    @State private var session: Session?

    var body: some Scene {
        WindowGroup {
            Group {
                if let session {
                    RemoteScreen(session: session, onForget: {
                        savedPairing = ""
                        session.link.close()
                        self.session = nil
                    })
                } else {
                    ConnectScreen(saved: Pairing(savedPairing), onConnected: { pairing, link in
                        savedPairing = pairing.raw
                        session = Session(pairing: pairing, link: link)
                    })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.zinc950)
            .foregroundStyle(Color.zinc50)
            .tint(.zinc50)
            .font(geist(16))
            .preferredColorScheme(.dark)
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        }
    }
}

/// Un computador vinculado con su canal abierto.
struct Session {
    let pairing: Pairing
    let link: Link
}

/// `nil` si no hay respuesta: host inalcanzable o código incorrecto (el computador no responde a firmas inválidas).
/// Prueba primero el servicio de Bonjour con ese nombre (por si cambió la IP) y después las IP del QR.
func connect(_ pairing: Pairing) async -> Link? {
    let bonjour: [NWEndpoint] = pairing.name.isEmpty ? [] : [.service(name: pairing.name, type: "_mando._udp", domain: "local.", interface: nil)]
    let hosts = pairing.hosts.map { NWEndpoint.hostPort(host: NWEndpoint.Host($0), port: port) }
    let phone = await UIDevice.current.name
    for endpoint in bonjour + hosts {
        let link = Link(endpoint: endpoint, code: pairing.code)
        if await link.hello(name: phone) { return link }
        link.close()
    }
    return nil
}

/**
 Sin vínculo: pide escanear el QR del computador, con el botón o con la cámara del iPhone (abre un
 enlace `mando://`). Con vínculo: se conecta solo, y vuelve a intentar al volver a la app.
 */
struct ConnectScreen: View {
    let onConnected: (Pairing, Link) -> Void
    @State private var pairing: Pairing?
    @State private var failed = false
    @State private var notMando = false
    @State private var scanning = false
    @State private var attempt = 0
    @Environment(\.scenePhase) private var scenePhase

    init(saved: Pairing?, onConnected: @escaping (Pairing, Link) -> Void) {
        self.onConnected = onConnected
        _pairing = State(initialValue: saved)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Mando").font(geist(32))
            Group {
                if notMando {
                    Text("Ese QR no es de Mando.").foregroundStyle(Color.red)
                } else if let pairing, failed {
                    Text("No se pudo conectar con \(pairing.name). Revisa que esté encendido y en la misma red, o escanea su QR de nuevo.")
                        .foregroundStyle(Color.red)
                } else if let pairing {
                    Text("Conectando con \(pairing.name)…").foregroundStyle(Color.zinc400)
                } else {
                    Text("Abre Mando en el computador y escanea el QR que aparece.")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if (pairing == nil || failed || notMando) && DataScannerViewController.isSupported {
                Button { notMando = false; scanning = true } label: {
                    Text("Escanear QR").font(geist(14, .medium)).frame(maxWidth: .infinity, minHeight: 44)
                }
                .foregroundStyle(Color.zinc950)
                .background(Color.zinc50, in: RoundedRectangle(cornerRadius: 10))
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(pairing?.raw ?? "")#\(attempt)") {
            guard let pairing else { return }
            failed = false
            if let link = await connect(pairing) { onConnected(pairing, link) } else { failed = true }
        }
        // Al volver a la app (por ejemplo, tras el permiso de red local) reintenta.
        .onChange(of: scenePhase) { _, phase in if phase == .active && failed { attempt += 1 } }
        .onOpenURL { scanned($0.absoluteString) }
        .sheet(isPresented: $scanning) {
            QRScanner { scanning = false; scanned($0) }.ignoresSafeArea()
        }
    }

    private func scanned(_ text: String) {
        if let p = Pairing(text) { notMando = false; pairing = p; attempt += 1 } else { notMando = true }
    }
}

/// Cámara que entrega el primer QR que ve.
struct QRScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        private var done = false
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in items {
                guard !done, let text = code.payloadStringValue else { continue }
                done = true
                scanner.stopScanning()
                onCode(text)
            }
        }
    }
}

/// El pad ocupa casi todo; abajo flota el dock, o el campo de texto mientras el teclado está abierto.
struct RemoteScreen: View {
    let session: Session
    let onForget: () -> Void
    @AppStorage("speed") private var speed = 1.5
    @State private var typing = false
    @State private var settings = false
    @State private var gestures = false
    // Alto del dock (o del campo de texto) con su margen: la esquina de clic derecho va justo encima.
    @State private var dockHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Circle().fill(Color.lime).frame(width: 8, height: 8)
                Text(session.pairing.name).font(geist(16, .medium))
                Spacer()
            }
            .frame(height: 56)
            ZStack(alignment: .bottom) {
                Pad(link: session.link, speed: speed, bottomInset: dockHeight)
                Button { gestures = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "hand.tap").font(.system(size: 14))
                        Text("Gestos de \(session.pairing.desktop.label)").font(geist(14, .medium))
                    }
                    .foregroundStyle(Color.zinc400)
                    .padding(.leading, 10).padding(.trailing, 12).frame(height: 36)
                    .background(Color.zinc950, in: Capsule())
                    .overlay(Capsule().stroke(Color.zinc800))
                }
                .padding(12)
                .frame(maxHeight: .infinity, alignment: .top)
                Group {
                    if typing {
                        TypingField(link: session.link, onClose: { typing = false }).frame(height: 52)
                    } else {
                        Dock(link: session.link, onKeyboard: { typing = true }, onSettings: { settings = true })
                    }
                }
                .padding(12)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { dockHeight = $0 }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .sheet(isPresented: $gestures) { GesturesSheet(desktop: session.pairing.desktop) }
        .sheet(isPresented: $settings) {
            SettingsSheet(link: session.link, speed: $speed, onForget: onForget, onDismiss: { settings = false })
        }
    }
}

struct Dock: View {
    let link: Link
    let onKeyboard: () -> Void
    let onSettings: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            DockButton(icon: "keyboard", label: "Teclado", action: onKeyboard)
            DockDivider()
            HStack {
                DockButton(icon: "backward.fill", label: "Anterior") { link.key(.previous) }
                Spacer()
                Button { link.key(.playPause) } label: {
                    Image(systemName: "play.fill").font(.system(size: 20))
                        .frame(width: 64, height: 52)
                        .foregroundStyle(Color.zinc950)
                        .background(Color.zinc50, in: RoundedRectangle(cornerRadius: 12))
                }
                .accessibilityLabel("Reproducir o pausar")
                Spacer()
                DockButton(icon: "forward.fill", label: "Siguiente") { link.key(.next) }
            }
            .frame(maxWidth: .infinity)
            DockDivider()
            DockButton(icon: "slider.horizontal.3", label: "Ajustes", action: onSettings)
        }
        .padding(6)
        .background(Color.zinc900.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.zinc700))
        .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
    }
}

private struct DockButton: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18)).frame(width: 52, height: 52).contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }
}

private struct DockDivider: View {
    var body: some View { Rectangle().fill(Color.zinc700).frame(width: 1, height: 28) }
}

struct SettingsSheet: View {
    let link: Link
    @Binding var speed: Double
    let onForget: () -> Void
    let onDismiss: () -> Void
    @State private var askShutdown = false

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                HStack {
                    Text("Velocidad del cursor").font(geist(14, .medium))
                    Spacer()
                    Text(String(format: "%.1f×", speed)).font(.custom("Geist Mono", size: 14)).foregroundStyle(Color.zinc400)
                }
                Slider(value: $speed, in: 0.5...5)
            }
            VStack(spacing: 0) {
                SheetRow(icon: "moon", label: "Suspender", color: .zinc50) { link.power(shutdown: false); onDismiss() }
                Rectangle().fill(Color.zinc800).frame(height: 1)
                SheetRow(icon: "power", label: "Apagar", color: .red) { askShutdown = true }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.zinc800))
            Button(action: onForget) {
                Text("Desvincular este computador").font(geist(14, .medium)).foregroundStyle(Color.zinc400).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(16)
        .presentationDetents([.height(300)])
        .presentationBackground(Color.zinc950)
        .presentationCornerRadius(20)
        .alert("¿Apagar el computador?", isPresented: $askShutdown) {
            Button("Cancelar", role: .cancel) {}
            Button("Apagar", role: .destructive) { link.power(shutdown: true); onDismiss() }
        }
    }
}

private struct SheetRow: View {
    let icon: String
    let label: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 24)
                Text(label)
                Spacer()
            }
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
    }
}

struct GesturesSheet: View {
    let desktop: Desktop

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Gestos de \(desktop.label)").font(geist(16, .medium))
            VStack(spacing: 0) {
                ForEach(Array(desktop.gestures.enumerated()), id: \.offset) { i, gesture in
                    if i > 0 { Rectangle().fill(Color.zinc800).frame(height: 1) }
                    HStack(spacing: 14) {
                        HStack(spacing: 4) {
                            ForEach(0..<gesture.fingers, id: \.self) { _ in Circle().fill(Color.zinc50).frame(width: 8, height: 8) }
                        }
                        .frame(width: 44)
                        Text(gesture.motion)
                        Spacer()
                        Text(gesture.result).font(geist(14)).foregroundStyle(Color.zinc400).multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 56)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.zinc800))
        }
        .padding(16)
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.zinc950)
        .presentationCornerRadius(20)
    }
}

/**
 Lo que escribes llega al computador al tiro: se envía la diferencia entre lo escrito y lo ya
 enviado, así funcionan las sugerencias. Enter del teclado es Enter allá. Abre el teclado al
 aparecer y se cierra cuando el teclado se cierra, porque lo que ya se envió vive en el computador.
 */
struct TypingField: UIViewRepresentable {
    let link: Link
    let onClose: () -> Void

    func makeUIView(context: Context) -> EraseField {
        let field = EraseField()
        field.onEraseEmpty = { link.key(.backspace) }
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        field.returnKeyType = .send
        field.attributedPlaceholder = NSAttributedString(string: "Escribe en el computador", attributes: [.foregroundColor: UIColor(Color.zinc400)])
        field.textColor = UIColor(Color.zinc50)
        field.font = UIFont(name: "Geist", size: 16)
        field.backgroundColor = UIColor(Color.zinc900)
        field.layer.cornerRadius = 12
        field.layer.borderWidth = 1
        field.layer.borderColor = UIColor(Color.zinc700).cgColor
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 1))
        field.leftViewMode = .always
        context.coordinator.keyboardHidden = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main
        ) { [onClose] _ in onClose() }
        DispatchQueue.main.async { field.becomeFirstResponder() }
        return field
    }

    func updateUIView(_ field: EraseField, context: Context) {}

    static func dismantleUIView(_ field: EraseField, coordinator: Coordinator) {
        coordinator.keyboardHidden.map(NotificationCenter.default.removeObserver)
    }

    func makeCoordinator() -> Coordinator { Coordinator(link: link) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        let link: Link
        var keyboardHidden: NSObjectProtocol?
        private var sent = ""
        init(link: Link) { self.link = link }

        @objc func changed(_ field: UITextField) {
            let new = field.text ?? ""
            let common = sent.commonPrefix(with: new).count
            for _ in 0..<(sent.count - common) { link.key(.backspace) }
            if new.count > common { link.text(String(new.dropFirst(common))) }
            sent = new
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            link.key(.enter)
            field.text = ""
            sent = ""
            return false
        }
    }
}

/// Con el campo vacío el teclado no cambia el texto, así que borrar se manda aparte.
final class EraseField: UITextField {
    var onEraseEmpty: () -> Void = {}

    override func deleteBackward() {
        if text?.isEmpty ?? true { onEraseEmpty() }
        super.deleteBackward()
    }
}
