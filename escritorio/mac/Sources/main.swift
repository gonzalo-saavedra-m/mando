import AppKit
import Network

setvbuf(stdout, nil, _IOLBF, 0)

let port: NWEndpoint.Port = 47123
let defaults = UserDefaults.standard

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let pointer = RemoteCursor(size: CGFloat(defaults.object(forKey: "cursorSize") as? Double ?? 72))
    private let menu = NSMenu()
    private let pairing = PairingWindow()
    private let phones = Phones()
    private var listener: NWListener!
    /// Suelta el botón si el teléfono deja de hablar en medio de un arrastre (se cortó el wifi,
    /// se cerró la app): sin esto el Mac quedaría con el clic pegado.
    private var stuckButton: DispatchWorkItem?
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
        // Las filas de teléfonos solo abren su submenú; sin esto se verían deshabilitadas.
        menu.autoenablesItems = false
        status.menu = menu
        listen()
        // Cada vez que se abre la ventana hay un código nuevo; el que quedó sin escanear ya no sirve.
        pairing.onClose = { [weak self] in self?.phones.dropPending() }
        if phones.named.isEmpty { showPairing() }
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
            if let data, let (phone, packet, paired) = phones.open(data) {
                if packet.type == 7 {
                    // Otro tipo y no el mismo 7: si no, cualquiera que devuelva el hola tal cual pasaría por este Mac.
                    connection.send(content: phone.sealer.seal(seq: packet.seq, type: 0x87, payload: packet.payload), completion: .idempotent)
                }
                // Solo el teléfono del QR cierra la ventana; uno ya vinculado que se reconecta no.
                if paired { pairing.close() }
                handle(packet)
            }
            if error == nil { receive(on: connection) } else { connection.cancel() }
        }
    }

    private func handle(_ p: Packet) {
        switch p.type {
        case 1:
            // Viene en puntos: el teléfono ya aplicó velocidad y aceleración.
            if let d = p.xy {
                let to = Actions.move(by: CGPoint(x: CGFloat(d.0), y: CGFloat(d.1)))
                // Sin permiso macOS descarta el movimiento: dibujar la flecha haría creer que funciona.
                if trusted { pointer.show(at: to) }
            }
        case 2: Actions.click(right: p.payload.first == 1)
        case 3: p.xy.map { Actions.scroll(dx: $0.0, dy: $0.1) }
        case 4: p.payload.first.map(Actions.key)
        case 5: Actions.type(String(decoding: p.payload, as: UTF8.self))
        case 6: p.payload.first.map(Actions.power)
        case 8: Actions.button(down: p.payload.first == 1)
        case 9: p.payload.first.map(Actions.swipe)
        default: break
        }
        stuckButton?.cancel()
        if Actions.leftHeld {
            let release = DispatchWorkItem { Actions.button(down: false) }
            stuckButton = release
            DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: release)
        }
    }

    // MARK: menú

    private func buildMenu() {
        menu.removeAllItems()
        let linked = phones.named
        if !linked.isEmpty {
            menu.addItem(.sectionHeader(title: "Teléfonos"))
            let relative = RelativeDateTimeFormatter()
            relative.locale = Locale(identifier: "es")
            for phone in linked {
                let row = NSMenuItem(title: phone.name, action: nil, keyEquivalent: "")
                row.image = NSImage(systemSymbolName: "iphone", accessibilityDescription: nil)
                row.subtitle = phone.lastSeen.map {
                    Date().timeIntervalSince($0) < 60 ? "Ahora" : relative.localizedString(for: $0, relativeTo: Date())
                }
                let unlink = item("Desvincular", #selector(unlink))
                unlink.representedObject = phone.code
                row.submenu = NSMenu()
                row.submenu!.addItem(unlink)
                menu.addItem(row)
            }
            menu.addItem(.separator())
        }
        menu.addItem(item("Conectar teléfono…", #selector(showPairing)))
        menu.addItem(.separator())
        menu.addItem(slider("Tamaño del puntero", value: Double(pointer.size), range: 24...240, action: #selector(cursorSizeChanged)))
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

    @objc private func showPairing() { pairing.show(code: phones.pendingCode()) }

    /// Ese teléfono deja de funcionar hasta que escanee un QR nuevo; los demás siguen igual.
    @objc private func unlink(_ sender: NSMenuItem) {
        phones.unlink(code: sender.representedObject as! String)
    }

    @objc private func cursorSizeChanged(_ s: NSSlider) {
        pointer.size = s.doubleValue
        defaults.set(s.doubleValue, forKey: "cursorSize")
        pointer.show(at: Actions.cursor)
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

extension AppDelegate: NSMenuDelegate {
    // Se arma al abrir: depende del permiso y de cuándo habló cada teléfono, que cambian con la app abierta.
    func menuNeedsUpdate(_ menu: NSMenu) { buildMenu() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
