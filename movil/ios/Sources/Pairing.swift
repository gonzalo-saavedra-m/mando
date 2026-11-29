import Foundation

/// Un gesto del pad y lo que hace en el computador, para la hoja de gestos.
struct Gesture: Hashable {
    let fingers: Int
    let motion: String
    let result: String
}

/**
 Sistema del computador, según el QR. El pad imita su touchpad: el clic derecho es igual en
 todos (dos dedos o la esquina inferior derecha) y los tres dedos hacen lo mismo que ahí.
 */
enum Desktop {
    case mac, windows, linux

    /// Valor de `o` en el QR. Sin `o` es un QR de antes de este campo, que solo hacía el Mac.
    init?(qr o: String?) {
        switch o {
        case nil, "mac": self = .mac
        case "windows": self = .windows
        case "linux": self = .linux
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .mac: "macOS"
        case .windows: "Windows"
        case .linux: "Ubuntu"
        }
    }

    var gestures: [Gesture] {
        let common = [
            Gesture(fingers: 1, motion: "Toca", result: "Clic"),
            Gesture(fingers: 2, motion: "Toca", result: "Clic derecho"),
            Gesture(fingers: 1, motion: "Toca la esquina inferior derecha", result: "Clic derecho"),
            Gesture(fingers: 2, motion: "Desliza", result: "Desplazar"),
            Gesture(fingers: 1, motion: "Toca dos veces y arrastra", result: "Arrastrar"),
        ]
        let threeFingers: [Gesture] = switch self {
        case .mac: [
            Gesture(fingers: 3, motion: "Desliza hacia arriba", result: "Mission Control"),
            Gesture(fingers: 3, motion: "Desliza a los lados", result: "Cambiar de escritorio"),
        ]
        case .windows: [
            Gesture(fingers: 3, motion: "Desliza hacia arriba", result: "Vista de tareas"),
            Gesture(fingers: 3, motion: "Desliza hacia abajo", result: "Mostrar el escritorio"),
            Gesture(fingers: 3, motion: "Desliza a los lados", result: "Cambiar de app"),
        ]
        case .linux: [
            Gesture(fingers: 3, motion: "Desliza hacia arriba", result: "Actividades"),
            Gesture(fingers: 3, motion: "Desliza a los lados", result: "Cambiar de espacio de trabajo"),
        ]
        }
        return common + threeFingers
    }
}

/// Deslizar con tres dedos. El valor es la carga del paquete `gesto`.
enum Swipe: UInt8 { case up, down, left, right }

/// Lo que trae el QR del computador: `mando://pair?n=<nombre>&h=<ip>,<ip>&c=<código>&o=<sistema>`.
struct Pairing: Equatable {
    let raw: String
    let name: String
    let hosts: [String]
    let code: String
    let desktop: Desktop

    /// `nil` si el texto no es un QR de Mando.
    init?(_ raw: String) {
        guard let url = URLComponents(string: raw), url.scheme == "mando", url.host == "pair" else { return nil }
        let query = Dictionary((url.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        guard let code = query["c"], !code.isEmpty, let desktop = Desktop(qr: query["o"]) else { return nil }
        self.raw = raw
        self.name = query["n"] ?? ""
        self.hosts = (query["h"] ?? "").split(separator: ",").map(String.init)
        self.code = code
        self.desktop = desktop
    }
}
