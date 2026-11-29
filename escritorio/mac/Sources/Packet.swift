import CryptoKit
import Foundation

/// Paquete ya autenticado. Formato en PROTOCOLO.md.
struct Packet {
    let seq: UInt64
    let type: UInt8
    let payload: [UInt8]

    /// `f32 dx, f32 dy` de mover y scroll. `nil` si la carga es corta o trae NaN, infinito o un
    /// valor absurdo: convertirlos a entero (`Int32(dy * 2)` en el scroll) cierra la app.
    var xy: (Float, Float)? {
        guard payload.count >= 8 else { return nil }
        let f = [0, 4].map { i in Float(bitPattern: payload[i..<i + 4].reduce(0) { $0 << 8 | UInt32($1) }) }
        // NaN no cumple ninguna comparación, así que también queda fuera.
        guard f.allSatisfy({ abs($0) <= 100_000 }) else { return nil }
        return (f[0], f[1])
    }
}

/// Firma y verifica paquetes con la clave derivada del código de emparejamiento.
/// Rechaza repeticiones: `seq` debe crecer y estar a menos de 30 s del reloj local.
final class Sealer {
    private let key: SymmetricKey
    private var lastSeq: UInt64 = 0

    init(code: String) {
        key = SymmetricKey(data: SHA256.hash(data: Data("mando:\(code)".utf8)))
    }

    /// `now`: microsegundos desde 1970; los tests lo fijan para abrir paquetes con `seq` antiguo.
    func open(_ data: Data, now: UInt64 = UInt64(Date().timeIntervalSince1970 * 1_000_000)) -> Packet? {
        let b = [UInt8](data)
        guard b.count >= 17 else { return nil }
        let body = b[..<(b.count - 8)]
        guard constantTimeEqual(tag(body), b[(b.count - 8)...]) else { return nil }
        let seq = body[..<8].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard seq > lastSeq, (seq > now ? seq - now : now - seq) < 30_000_000 else { return nil }
        lastSeq = seq
        return Packet(seq: seq, type: body[8], payload: Array(body[9...]))
    }

    func seal(seq: UInt64, type: UInt8, payload: [UInt8] = []) -> Data {
        var body = (0..<8).map { UInt8(truncatingIfNeeded: seq >> (56 - 8 * $0)) }
        body.append(type)
        body += payload
        return Data(body + tag(body[...]))
    }

    private func tag(_ body: ArraySlice<UInt8>) -> [UInt8] {
        Array(HMAC<SHA256>.authenticationCode(for: Data(body), using: key).prefix(8))
    }

    private func constantTimeEqual(_ a: [UInt8], _ b: ArraySlice<UInt8>) -> Bool {
        zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
