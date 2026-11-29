import AppKit
import Network

setvbuf(stdout, nil, _IOLBF, 0)

let port: NWEndpoint.Port = 47123
let defaults = UserDefaults.standard

/// 128 bits al azar en hexadecimal. Viaja en el QR, así que nadie lo escribe a mano.
func newCode() -> String {
    var rng = SystemRandomNumberGenerator()
    let code = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &rng)) }.joined()
    defaults.set(code, forKey: "code")
    defaults.set(false, forKey: "paired")
    return code
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let pointer = RemoteCursor(size: CGFloat(defaults.object(forKey: "cursorSize") as? Double ?? 72))
    /// Puntos por dp del dedo, por pantalla: una tele grande pide más que el notebook.
    private var speeds = defaults.dictionary(forKey: "speeds") as? [String: Double] ?? [:]
    private let menu = NSMenu()
    private let pairing = PairingWindow()
    private var code = defaults.string(forKey: "code") ?? newCode()
    private lazy var sealer = Sealer(code: code)
    private var listener: NWListener!
    /// Se consulta una vez por segundo: llegan ~120 movimientos por segundo y no vale preguntarle a cada uno.
    private var trusted = AXIsProcessTrusted()

    func applicationDidFinishLaunching(_ note: Notification) {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        showTrust()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, trusted != AXIsProcessTrusted() else { return }
            trusted.toggle()
            showTrust()
        }
        menu.delegate = self
        status.menu = menu
        listen()
        if !defaults.bool(forKey: "paired") { pairing.show(code: code) }
    }

    /// Sin permiso de Accesibilidad el ícono avisa: el teléfono conecta, pero el Mac ignora todo.
    private func showTrust() {
        let symbol = trusted ? "dot.radiowaves.left.and.right" : "exclamationmark.triangle"
        status.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Mando")
    }

    private func listen() {
        listener = try! NWListener(using: .udp, on: port)
        listener.service = NWListener.Service(name: Host.current().localizedName, type: "_mando._udp")
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .main)
            self?.receive(on: connection)
        }
        listener.stateUpdateHandler = { print("listener:", $0) }
        listener.start(queue: .main)
    }

    private func receive(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, let packet = sealer.open(data) {
                if packet.type == 7 {
                    connection.send(content: sealer.seal(seq: packet.seq, type: 7), completion: .idempotent)
                    defaults.set(true, forKey: "paired")
                    pairing.close()
                }
                handle(packet)
            }
            if error == nil { receive(on: connection) } else { connection.cancel() }
        }
    }

    private func handle(_ p: Packet) {
        if p.type != 1 { print("paquete", p.type, p.payload.prefix(32)) }
        switch p.type {
        case 1:
            let d = CGPoint(x: CGFloat(p.f32(at: 0)), y: CGFloat(p.f32(at: 4)))
            // Aceleración: el teléfono manda ~120 paquetes/s, así que el largo de cada uno es la velocidad
            // del dedo. Lento queda casi 1:1 para apuntar fino; rápido cruza la pantalla de una pasada.
            // calibración: 0.25 elegido a ojo, ajustar probando.
            let gain = CGFloat(speeds[Display.at(Actions.cursor).key] ?? 1.5) * (1 + hypot(d.x, d.y) * 0.25)
            let to = Actions.move(by: CGPoint(x: d.x * gain, y: d.y * gain))
            // Sin permiso macOS descarta el movimiento: dibujar la flecha haría creer que funciona.
            if trusted { pointer.show(at: to) }
        case 2: Actions.click(right: p.payload.first == 1)
        case 3: Actions.scroll(dx: p.f32(at: 0), dy: p.f32(at: 4))
        case 4: p.payload.first.map(Actions.key)
        case 5: Actions.type(String(decoding: p.payload, as: UTF8.self))
        case 6: p.payload.first.map(Actions.power)
        default: break
        }
    }

    // MARK: menú

    private func buildMenu() {
        menu.removeAllItems()
        let display = Display.at(Actions.cursor)
        menu.addItem(item("Conectar teléfono…", #selector(showPairing)))
        menu.addItem(item("Desvincular teléfonos", #selector(regenerate)))
        menu.addItem(.separator())
        menu.addItem(slider("Tamaño del puntero", value: Double(pointer.size), range: 24...240, action: #selector(cursorSizeChanged)))
        menu.addItem(slider("Velocidad en \(display.name)", value: speeds[display.key] ?? 1.5,
                            range: 0.5...5, action: #selector(speedChanged)))
        menu.addItem(.separator())
        if !trusted {
            menu.addItem(item("Dar permiso de Accesibilidad…", #selector(openAccessibility)))
        }
        menu.addItem(item("Salir", #selector(NSApplication.terminate(_:)), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = action == #selector(NSApplication.terminate(_:)) ? NSApp : self
        return item
    }

    private func slider(_ title: String, value: Double, range: ClosedRange<Double>, action: Selector) -> NSMenuItem {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 46))
        let label = NSTextField(labelWithString: title)
        label.font = .menuFont(ofSize: 0)
        label.frame = NSRect(x: 20, y: 24, width: 200, height: 18)
        let slider = NSSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound, target: self, action: action)
        slider.frame = NSRect(x: 18, y: 2, width: 204, height: 22)
        view.addSubview(label)
        view.addSubview(slider)
        let item = NSMenuItem()
        item.view = view
        return item
    }

    @objc private func showPairing() { pairing.show(code: code) }

    /// Código nuevo: los teléfonos vinculados dejan de funcionar hasta escanear el QR nuevo.
    @objc private func regenerate() {
        code = newCode()
        sealer = Sealer(code: code)
        pairing.show(code: code)
    }

    @objc private func cursorSizeChanged(_ s: NSSlider) {
        pointer.size = s.doubleValue
        defaults.set(s.doubleValue, forKey: "cursorSize")
        pointer.show(at: Actions.cursor)
    }

    @objc private func speedChanged(_ s: NSSlider) {
        speeds[Display.at(Actions.cursor).key] = s.doubleValue
        defaults.set(speeds, forKey: "speeds")
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

extension AppDelegate: NSMenuDelegate {
    // Se arma al abrir: depende de la pantalla bajo el cursor y del permiso, que cambia con la app abierta.
    func menuNeedsUpdate(_ menu: NSMenu) { buildMenu() }
}

/// Pantalla física. La clave sobrevive a reconexiones (el CGDirectDisplayID no siempre).
struct Display {
    let key: String
    let name: String

    static func at(_ p: CGPoint) -> Display {
        var id = CGMainDisplayID()
        var count: UInt32 = 0
        CGGetDisplaysWithPoint(p, 1, &id, &count)
        let screen = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == id }
        return Display(
            key: "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))",
            name: screen?.localizedName ?? "esta pantalla"
        )
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
