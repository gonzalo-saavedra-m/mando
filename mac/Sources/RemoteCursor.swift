import AppKit

// API privada de CoreGraphics. Sin "SetsCursorInBackground", macOS ignora
// CGDisplayHideCursor de una app que no está al frente.
@_silgen_name("_CGSDefaultConnection") private func CGSDefaultConnection() -> Int32
@_silgen_name("CGSSetConnectionProperty")
private func CGSSetConnectionProperty(_ cid: Int32, _ target: Int32, _ key: CFString, _ value: CFTypeRef) -> Int32

/// Mientras el teléfono mueve el cursor, lo reemplaza por una flecha grande dibujada en
/// un panel transparente que no recibe clics. Vuelve el cursor normal tras 1,5 s sin
/// movimiento del teléfono o en cuanto se mueve el mouse o trackpad físico.
final class RemoteCursor {
    /// Alto de la flecha en puntos.
    var size: CGFloat
    private let panel: NSPanel
    private var restore: DispatchWorkItem?
    private var hidden = false
    private var lastShow: TimeInterval = 0

    init(size: CGFloat) {
        self.size = size
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = ArrowView()

        let cid = CGSDefaultConnection()
        _ = CGSSetConnectionProperty(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)

        // Nuestros propios mouseMoved también llegan acá, con retraso y sin marca confiable
        // (macOS los reemite). Regla: con el teléfono mandando hace menos de 0,1 s, el
        // movimiento es del teléfono; si no, es el mouse o trackpad físico.
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] _ in
            guard let self, hidden, ProcessInfo.processInfo.systemUptime - lastShow > 0.1 else { return }
            end()
        }
    }

    /// `p` en coordenadas de Quartz (origen arriba a la izquierda de la pantalla principal).
    func show(at p: CGPoint) {
        lastShow = ProcessInfo.processInfo.systemUptime
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let scale = size / ArrowView.height
        let width = ArrowView.width * scale
        // La punta de la flecha está en la esquina superior izquierda del panel.
        panel.setFrame(NSRect(x: p.x - scale, y: primaryHeight - p.y - size + scale, width: width, height: size), display: true)
        panel.orderFrontRegardless()
        if !hidden {
            CGDisplayHideCursor(CGMainDisplayID())
            hidden = true
        }
        restore?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.end() }
        restore = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func end() {
        restore?.cancel()
        panel.orderOut(nil)
        if hidden {
            CGDisplayShowCursor(CGMainDisplayID())
            hidden = false
        }
    }
}

/// Flecha con las proporciones de la de macOS, en vectores para que se vea nítida a cualquier tamaño.
private final class ArrowView: NSView {
    static let width: CGFloat = 13
    static let height: CGFloat = 20

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let s = bounds.height / Self.height
        let points: [(CGFloat, CGFloat)] = [(1, 1), (1, 17), (5, 13.5), (7.8, 19.5), (10, 18.5), (7.3, 12.7), (12.5, 12.7)]
        let path = NSBezierPath()
        path.move(to: NSPoint(x: points[0].0 * s, y: points[0].1 * s))
        points.dropFirst().forEach { path.line(to: NSPoint(x: $0.0 * s, y: $0.1 * s)) }
        path.close()
        path.lineJoinStyle = .round
        path.lineWidth = 1.2 * s
        NSColor.white.setStroke()
        path.stroke()
        NSColor.black.setFill()
        path.fill()
    }
}
