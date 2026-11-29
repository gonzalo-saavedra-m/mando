import Foundation

/// Teléfonos vinculados. Cada uno tiene su propio código, el del QR que escaneó, así que
/// desvincular uno no toca a los demás. En disco: "linked" = [código: nombre]. El nombre queda
/// vacío hasta el primer `hola` del teléfono; ese es el QR que aún nadie escanea.
final class Phones {
    struct Phone {
        let code: String
        var name: String
        let sealer: Sealer
        /// Solo en memoria: los paquetes llegan ~120 por segundo.
        var lastSeen: Date?
    }

    private var phones: [Phone]

    init() {
        var linked = defaults.dictionary(forKey: "linked") as? [String: String] ?? [:]
        // Antes había un solo código para todos; ese teléfono sigue vinculado con su nombre.
        if let old = defaults.string(forKey: "code") {
            linked[old] = (defaults.dictionary(forKey: "phones") as? [String: Date])?.keys.first ?? ""
            defaults.set(linked, forKey: "linked")
            defaults.removeObject(forKey: "code")
            defaults.removeObject(forKey: "phones")
        }
        phones = linked.map { Phone(code: $0.key, name: $0.value, sealer: Sealer(code: $0.key), lastSeen: nil) }
    }

    /// Los que ya dijeron su nombre, el último que habló primero.
    var named: [Phone] {
        phones.filter { !$0.name.isEmpty }.sorted { ($0.lastSeen ?? .distantPast) > ($1.lastSeen ?? .distantPast) }
    }

    /// Código para el QR: el que nadie ha usado todavía, o uno nuevo.
    func pendingCode() -> String {
        if let pending = phones.first(where: { $0.name.isEmpty }) { return pending.code }
        // 128 bits al azar en hexadecimal. Viaja en el QR, así que nadie lo escribe a mano.
        var rng = SystemRandomNumberGenerator()
        let code = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &rng)) }.joined()
        phones.append(Phone(code: code, name: "", sealer: Sealer(code: code)))
        save()
        return code
    }

    /// Abre el paquete con la clave del teléfono que lo firmó y anota que habló.
    /// `nil` si ningún teléfono vinculado lo firmó o si es una repetición.
    func open(_ data: Data) -> (phone: Phone, packet: Packet)? {
        for i in phones.indices {
            guard let packet = phones[i].sealer.open(data) else { continue }
            phones[i].lastSeen = Date()
            if packet.type == 7 {
                let name = String(decoding: packet.payload, as: UTF8.self)
                phones[i].name = name.isEmpty ? "Teléfono" : name
                save()
            }
            return (phones[i], packet)
        }
        return nil
    }

    func unlink(code: String) {
        phones.removeAll { $0.code == code }
        save()
    }

    private func save() {
        defaults.set(Dictionary(uniqueKeysWithValues: phones.map { ($0.code, $0.name) }), forKey: "linked")
    }
}
