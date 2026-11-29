import CryptoKit
import Foundation
import Network

let port: NWEndpoint.Port = 47123

/// El valor de cada caso es su carga en el paquete `tecla`.
enum Key: UInt8 { case playPause, next, previous, volumeUp, volumeDown, mute, backspace, enter }

/**
 Canal UDP firmado hacia el computador (formato en PROTOCOLO.md). Todo el envío pasa por una
 sola cola, así que `seq` y el HMAC nunca se usan en paralelo y nada bloquea la UI.
 */
final class Link: @unchecked Sendable {
    private let sealer: Sealer
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "mando.link")
    private var lastSeq: UInt64 = 0

    /// `endpoint` puede ser un servicio de Bonjour: NWConnection lo resuelve solo.
    init(endpoint: NWEndpoint, code: String) {
        sealer = Sealer(code: code)
        connection = NWConnection(to: endpoint, using: .udp)
        connection.start(queue: queue)
    }

    func move(_ dx: Float, _ dy: Float) { send(1, floats(dx, dy)) }
    func click(right: Bool) { send(2, [right ? 1 : 0], copies: 3) }
    /// Botón izquierdo presionado o suelto, para arrastrar.
    func button(down: Bool) { send(8, [down ? 1 : 0], copies: 3) }
    func scroll(_ dx: Float, _ dy: Float) { send(3, floats(dx, dy)) }
    func key(_ key: Key) { send(4, [key.rawValue], copies: 3) }
    func text(_ text: String) { send(5, Array(text.utf8), copies: 3) }
    func power(shutdown: Bool) { send(6, [shutdown ? 1 : 0], copies: 3) }
    func swipe(_ swipe: Swipe) { send(9, [swipe.rawValue], copies: 3) }

    /// Espera hasta 1,5 s. `true` si el computador respondió, o sea, si el código es correcto. `name` aparece en su menú.
    func hello(name: String) async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in
                let seq = nextSeq(), payload = Array(name.utf8)
                let packet = sealer.seal(seq: seq, type: 7, payload: payload)
                // El computador responde con otro tipo: devolver el `hola` tal cual no basta para hacerse pasar por él.
                let expected = sealer.seal(seq: seq, type: 0x87, payload: payload)
                // Todo corre en `queue`, así que `answered` no necesita candado.
                var answered = false
                func finish(_ ok: Bool) {
                    if answered { return }
                    answered = true
                    done.resume(returning: ok)
                }
                connection.send(content: packet, completion: .idempotent)
                connection.receiveMessage { reply, _, _, _ in finish(reply == expected) }
                queue.asyncAfter(deadline: .now() + 1.5) { finish(false) }
            }
        }
    }

    func close() { connection.cancel() }

    private func send(_ type: UInt8, _ payload: [UInt8], copies: Int = 1) {
        queue.async { [self] in
            let packet = sealer.seal(seq: nextSeq(), type: type, payload: payload)
            // Si falla un envío (wifi caída un instante) se pierde ese paquete; el próximo movimiento lo reemplaza.
            for _ in 0..<copies { connection.send(content: packet, completion: .idempotent) }
        }
    }

    // Crece aunque dos paquetes caigan en el mismo microsegundo o el reloj retroceda.
    private func nextSeq() -> UInt64 {
        lastSeq = max(lastSeq + 1, UInt64(Date().timeIntervalSince1970 * 1_000_000))
        return lastSeq
    }

    private func floats(_ a: Float, _ b: Float) -> [UInt8] {
        withUnsafeBytes(of: a.bitPattern.bigEndian, Array.init) + withUnsafeBytes(of: b.bitPattern.bigEndian, Array.init)
    }
}

struct Sealer {
    private let key: SymmetricKey

    init(code: String) {
        key = SymmetricKey(data: SHA256.hash(data: Data("mando:\(code)".utf8)))
    }

    func seal(seq: UInt64, type: UInt8, payload: [UInt8]) -> Data {
        var body = Data(withUnsafeBytes(of: seq.bigEndian, Array.init))
        body.append(type)
        body.append(contentsOf: payload)
        return body + Data(HMAC<SHA256>.authenticationCode(for: body, using: key)).prefix(8)
    }
}
