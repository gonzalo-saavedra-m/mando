import AppKit

/// Círculo grande alrededor del cursor para verlo desde lejos. No recibe clics
/// y se esconde solo cuando el teléfono deja de moverlo.
final class Halo {
    var size: CGFloat
    private let panel: NSPanel
    private var hide: DispatchWorkItem?

    init(size: CGFloat) {
        self.size = size
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let ring = NSView()
        ring.wantsLayer = true
        ring.layer?.borderWidth = 3
        ring.layer?.borderColor = NSColor.systemYellow.cgColor
        ring.layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.2).cgColor
        panel.contentView = ring
    }

    /// `p` en coordenadas de Quartz (origen arriba a la izquierda de la pantalla principal).
    func show(at p: CGPoint) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        panel.setFrame(NSRect(x: p.x - size / 2, y: primaryHeight - p.y - size / 2, width: size, height: size), display: false)
        panel.contentView?.layer?.cornerRadius = size / 2
        panel.orderFrontRegardless()
        hide?.cancel()
        let work = DispatchWorkItem { [panel] in panel.orderOut(nil) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}
