import AppKit
import Network

setvbuf(stdout, nil, _IOLBF, 0)

let port: NWEndpoint.Port = 47123
let defaults = UserDefaults.standard

/// 8 caracteres sin ambiguos (0/O, 1/I/L): unos 40 bits.
func newCode() -> String {
    let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    let code = String((0..<8).map { _ in alphabet.randomElement()! })
    defaults.set(code, forKey: "code")
    return code
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let halo = Halo(size: CGFloat(defaults.object(forKey: "haloSize") as? Double ?? 120))
    private var sensitivity = defaults.object(forKey: "sensitivity") as? Double ?? 2500 // puntos por radián
    private var code = defaults.string(forKey: "code") ?? newCode()
    private lazy var sealer = Sealer(code: code)
    private var listener: NWListener!

    func applicationDidFinishLaunching(_ note: Notification) {
        status.button?.image = NSImage(systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: "Mando")
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        buildMenu()
        listen()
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
            let s = CGFloat(sensitivity)
            halo.show(at: Actions.move(by: CGPoint(x: CGFloat(p.f32(at: 0)) * s, y: CGFloat(p.f32(at: 4)) * s)))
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
        let menu = NSMenu()
        let shown = "\(code.prefix(4))-\(code.suffix(4))"
        menu.addItem(NSMenuItem(title: "Código: \(shown)", action: nil, keyEquivalent: ""))
        menu.addItem(item("Nuevo código", #selector(regenerate)))
        menu.addItem(.separator())
        menu.addItem(slider("Tamaño del puntero", value: Double(halo.size), range: 40...400, action: #selector(haloChanged)))
        menu.addItem(slider("Sensibilidad", value: sensitivity, range: 500...6000, action: #selector(sensitivityChanged)))
        menu.addItem(.separator())
        if !AXIsProcessTrusted() {
            menu.addItem(item("Dar permiso de Accesibilidad…", #selector(openAccessibility)))
        }
        menu.addItem(item("Salir", #selector(NSApplication.terminate(_:)), key: "q"))
        menu.delegate = self
        status.menu = menu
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

    @objc private func regenerate() {
        code = newCode()
        sealer = Sealer(code: code)
        buildMenu()
    }

    @objc private func haloChanged(_ s: NSSlider) {
        halo.size = s.doubleValue
        defaults.set(s.doubleValue, forKey: "haloSize")
        halo.show(at: Actions.cursor)
    }

    @objc private func sensitivityChanged(_ s: NSSlider) {
        sensitivity = s.doubleValue
        defaults.set(sensitivity, forKey: "sensitivity")
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

extension AppDelegate: NSMenuDelegate {
    // El permiso puede cambiar con la app abierta; el ítem aparece solo mientras falte.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let hasItem = menu.items.contains { $0.action == #selector(openAccessibility) }
        if hasItem == AXIsProcessTrusted() { buildMenu() }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
