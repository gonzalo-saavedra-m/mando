import Network
import Security
import SwiftUI
import VisionKit

// Todo es del sistema (barras, menú, hojas, vidrio): iOS las dibuja a su manera. Solo el pad es propio.

@main
struct MandoApp: App {
    @State private var savedPairing = PairingStore.load()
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
            .onChange(of: savedPairing) { _, raw in PairingStore.save(raw) }
            .preferredColorScheme(.dark)
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        }
    }
}

/// El vínculo trae el código, que es la clave: va al Keychain solo de este dispositivo, fuera de respaldos y sin migrar a otro.
enum PairingStore {
    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.mando", kSecAttrAccount as String: "pairing",
    ]

    static func load() -> String {
        // Antes vivía en UserDefaults (@AppStorage), que sí entra al respaldo: se pasa una vez al Keychain.
        if let old = UserDefaults.standard.string(forKey: "pairing") {
            if save(old) { UserDefaults.standard.removeObject(forKey: "pairing") }
            return old
        }
        var data: CFTypeRef?
        guard SecItemCopyMatching(item.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &data) == errSecSuccess,
              let data = data as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// `""` borra el vínculo.
    @discardableResult
    static func save(_ raw: String) -> Bool {
        SecItemDelete(item as CFDictionary)
        if raw.isEmpty { return true }
        let attributes: [String: Any] = [
            kSecValueData as String: Data(raw.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        return SecItemAdd(item.merging(attributes) { $1 } as CFDictionary, nil) == errSecSuccess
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
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Group {
                    if notMando {
                        Text("Ese QR no es de Mando.").foregroundStyle(.red)
                    } else if let pairing, failed {
                        Text("No se pudo conectar con \(pairing.name). Revisa que esté encendido y en la misma red, o escanea su QR de nuevo.")
                            .foregroundStyle(.red)
                    } else if let pairing {
                        Text("Conectando con \(pairing.name)…").foregroundStyle(.secondary)
                    } else {
                        Text("Abre Mando en el computador y escanea el QR que aparece.")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if (pairing == nil || failed || notMando) && DataScannerViewController.isSupported {
                    Button { notMando = false; scanning = true } label: {
                        Label("Escanear QR", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glassProminent)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .navigationTitle("Mando")
        }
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

/// Velocidades que ofrece el menú; 1,5× es la de partida, igual que en Android.
private let speeds = [0.5, 1, 1.5, 2, 2.5, 3, 4, 5]

/**
 El pad ocupa todo entre la barra de navegación (nombre del computador y gestos) y la barra de
 herramientas (teclado, música y el menú "…" con velocidad, energía y desvincular). Mientras se
 escribe, la barra de herramientas se cambia por el campo de texto.
 */
struct RemoteScreen: View {
    let session: Session
    let onForget: () -> Void
    @AppStorage("speed") private var speed = 1.5
    @State private var typing = false
    @State private var gestures = false
    @State private var askShutdown = false

    var body: some View {
        let link = session.link
        NavigationStack {
            Pad(link: link, speed: speed)
                .padding(.horizontal, 12)
                .navigationTitle(session.pairing.name)
                .navigationSubtitle(session.pairing.desktop.label)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Gestos de \(session.pairing.desktop.label)", systemImage: "hand.tap") { gestures = true }
                    }
                    if !typing {
                        ToolbarItem(placement: .bottomBar) {
                            Button("Teclado", systemImage: "keyboard") { typing = true }
                        }
                        ToolbarSpacer(.flexible, placement: .bottomBar)
                        ToolbarItemGroup(placement: .bottomBar) {
                            Button("Anterior", systemImage: "backward.fill") { link.key(.previous) }
                            Button("Reproducir o pausar", systemImage: "playpause.fill") { link.key(.playPause) }
                            Button("Siguiente", systemImage: "forward.fill") { link.key(.next) }
                        }
                        ToolbarSpacer(.flexible, placement: .bottomBar)
                        ToolbarItem(placement: .bottomBar) {
                            Menu("Más", systemImage: "ellipsis") {
                                Picker(selection: $speed) {
                                    ForEach(speeds, id: \.self) { Text("\($0.formatted())×") }
                                } label: {
                                    Text("Velocidad del cursor")
                                    Text("\(speed.formatted())×")
                                }
                                .pickerStyle(.menu)
                                Section {
                                    Button("Suspender", systemImage: "moon") { link.power(shutdown: false) }
                                    Button("Apagar…", systemImage: "power", role: .destructive) { askShutdown = true }
                                }
                                Button("Desvincular", systemImage: "personalhotspot.slash", action: onForget)
                            }
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if typing {
                        TypingField(link: link, onClose: { typing = false })
                            .frame(height: 52)
                            .padding(.horizontal, 16)
                            .glassEffect(in: Capsule())
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                    }
                }
        }
        .sheet(isPresented: $gestures) { GesturesSheet(desktop: session.pairing.desktop) }
        .alert("¿Apagar el computador?", isPresented: $askShutdown) {
            Button("Cancelar", role: .cancel) {}
            Button("Apagar", role: .destructive) { link.power(shutdown: true) }
        }
    }
}

struct GesturesSheet: View {
    let desktop: Desktop
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section { rows(desktop.gestures.filter { $0.fingers < 3 }) }
                Section { rows(desktop.gestures.filter { $0.fingers == 3 }) }
            }
            .navigationTitle("Gestos de \(desktop.label)")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", systemImage: "xmark", role: .close) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func rows(_ gestures: [Gesture]) -> some View {
        ForEach(gestures, id: \.self) { gesture in
            HStack(spacing: 14) {
                HStack(spacing: 4) {
                    ForEach(0..<gesture.fingers, id: \.self) { _ in Circle().frame(width: 7, height: 7) }
                }
                .frame(width: 34)
                .accessibilityLabel("\(gesture.fingers) dedos")
                Text(gesture.motion)
                Spacer()
                Text(gesture.result).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            }
        }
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
        field.placeholder = "Escribe en el computador"
        field.font = .preferredFont(forTextStyle: .body)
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
