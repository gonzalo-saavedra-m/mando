import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Ventana con el QR que escanea el teléfono. El QR lleva todo lo necesario para conectarse:
/// `mando://pair?n=<nombre>&h=<ip>,<ip>&c=<código>&o=mac` (formato en PROTOCOLO.md).
final class PairingWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    /// Al cerrarse la ventana, la cierre el usuario o el código.
    var onClose: () -> Void = {}

    func show(code: String) {
        var url = URLComponents()
        url.scheme = "mando"
        url.host = "pair"
        url.queryItems = [
            URLQueryItem(name: "n", value: Host.current().localizedName ?? "Mac"),
            URLQueryItem(name: "h", value: lanAddresses().joined(separator: ",")),
            URLQueryItem(name: "c", value: code),
            URLQueryItem(name: "o", value: "mac"),
        ]
        let qr = CIFilter.qrCodeGenerator()
        qr.message = Data(url.string!.utf8)
        qr.correctionLevel = "M"
        let modules = CIContext().createCGImage(qr.outputImage!, from: qr.outputImage!.extent)!

        // Reemplazarla no es cerrarla: el código del QR sigue siendo el mismo.
        window?.delegate = nil
        window?.close()
        let window = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.title = "Conectar teléfono"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.contentView = NSHostingView(rootView: PairingView(qr: modules))
        window.isReleasedWhenClosed = false
        window.delegate = self
        // Una app de barra de menú no siempre logra activarse sola (macOS 14+); así igual queda a la vista.
        window.level = .floating
        window.center()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ note: Notification) {
        window = nil
        onClose()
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

private struct PairingView: View {
    let qr: CGImage

    var body: some View {
        VStack(spacing: 20) {
            // Margen blanco: los escáneres necesitan el borde claro también en modo oscuro.
            Image(decorative: qr, scale: 1)
                .interpolation(.none)
                .resizable()
                .frame(width: 220, height: 220)
                .padding(18)
                .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
            VStack(spacing: 6) {
                Text("Conecta tu teléfono")
                    .font(.title2.weight(.semibold))
                Text("Abre Mando en el teléfono y escanea el código.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 256)
        }
        .padding(.horizontal, 40)
        .padding(.top, 44)
        .padding(.bottom, 36)
    }
}
