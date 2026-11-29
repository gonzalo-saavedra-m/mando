import AppKit
import CoreImage.CIFilterBuiltins

/// Ventana con el QR que escanea el teléfono. El QR lleva todo lo necesario para conectarse:
/// `mando://pair?n=<nombre>&h=<ip>,<ip>&c=<código>` (formato en PROTOCOLO.md).
final class PairingWindow {
    private var window: NSWindow?

    func show(code: String) {
        var url = URLComponents()
        url.scheme = "mando"
        url.host = "pair"
        url.queryItems = [
            URLQueryItem(name: "n", value: Host.current().localizedName ?? "Mac"),
            URLQueryItem(name: "h", value: lanAddresses().joined(separator: ",")),
            URLQueryItem(name: "c", value: code),
        ]
        let qr = CIFilter.qrCodeGenerator()
        qr.message = Data(url.string!.utf8)
        qr.correctionLevel = "M"
        let modules = qr.outputImage!.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        // Margen blanco: los escáneres necesitan el borde claro también en modo oscuro.
        let framed = modules.composited(over: CIImage(color: .white).cropped(to: modules.extent.insetBy(dx: -32, dy: -32)))
        let rep = NSCIImageRep(ciImage: framed)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)

        let label = NSTextField(labelWithString: "Escanéalo con la app Mando del teléfono")
        let stack = NSStackView(views: [NSImageView(image: image), label])
        stack.orientation = .vertical
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)

        window?.close()
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Conectar teléfono"
        window.contentView = stack
        window.isReleasedWhenClosed = false
        // Una app de barra de menú no siempre logra activarse sola (macOS 14+); así igual queda a la vista.
        window.level = .floating
        window.center()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
        window = nil
    }

    /// IPv4 de wifi y ethernet (interfaces en*); el teléfono las prueba en orden.
    private func lanAddresses() -> [String] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return [] }
        defer { freeifaddrs(first) }
        return sequence(first: first, next: { $0.pointee.ifa_next }).compactMap { entry in
            let ifa = entry.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  ifa.ifa_flags & UInt32(IFF_UP) != 0, String(cString: ifa.ifa_name).hasPrefix("en") else { return nil }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            return String(cString: host)
        }
    }
}
