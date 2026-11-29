import Foundation

// Abre cada paquete de protocolo/vectores.txt y revisa que lo acepte con el tipo y la carga esperados.
let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../protocolo/vectores.txt")
let lines = try! String(contentsOf: path, encoding: .utf8).split(separator: "\n")
    .map { $0.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0].trimmingCharacters(in: .whitespaces) }
    .filter { !$0.isEmpty }
func bytes(_ hex: Substring) -> [UInt8] {
    hex == "-" ? [] : stride(from: 0, to: hex.count, by: 2).map {
        UInt8(hex.dropFirst($0).prefix(2), radix: 16)!
    }
}

let sealer = Sealer(code: lines[0])
var failures = 0
for line in lines.dropFirst() {
    let f = line.split(separator: " ")
    let seq = UInt64(f[0])!, packet = Data(bytes(f[3]))
    let opened = sealer.open(packet, now: seq)
    var tampered = packet
    tampered[9] ^= 1
    let ok = opened?.seq == seq && opened?.type == UInt8(f[1])! && opened?.payload == bytes(f[2])
        && Sealer(code: lines[0]).open(tampered, now: seq) == nil
        && sealer.seal(seq: seq, type: UInt8(f[1])!, payload: bytes(f[2])) == packet
    if !ok { failures += 1; print("falla: \(line)") }
}
// Repetir el último paquete debe rechazarse.
let last = lines.last!.split(separator: " ")
if sealer.open(Data(bytes(last[3])), now: UInt64(last[0])!) != nil { failures += 1; print("falla: aceptó una repetición") }

// Mover con carga corta, NaN o infinito se descarta en vez de cerrar la app.
for payload: [UInt8] in [[0x3f, 0xc0, 0, 0], [0x7f, 0xc0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0x7f, 0x80, 0, 0]] {
    if Packet(seq: 1, type: 1, payload: payload).xy != nil { failures += 1; print("falla: aceptó mover \(payload)") }
}

// Phones lee y escribe en `defaults`; acá apunta a un dominio aparte que se borra al empezar.
let defaults = UserDefaults(suiteName: "mando-test")!
defaults.removePersistentDomain(forName: "mando-test")
defaults.set(["viejo": ""], forKey: "linked")
let phones = Phones()
let code = phones.pendingCode()
if code == "viejo" { failures += 1; print("falla: revivió un pendiente guardado") }
let phone = Sealer(code: code), now = UInt64(Date().timeIntervalSince1970 * 1_000_000)
if phones.open(phone.seal(seq: now + 1, type: 1, payload: bytes("3fc00000c0000000"))) != nil {
    failures += 1; print("falla: el pendiente aceptó un paquete que no es hola")
}
if (defaults.dictionary(forKey: "linked") ?? [:])[code] != nil { failures += 1; print("falla: guardó el pendiente") }
// El mover descartado no avanzó el seq: un hola con seq menor igual entra.
if phones.open(phone.seal(seq: now, type: 7, payload: Array("Pixel".utf8)))?.paired != true {
    failures += 1; print("falla: el pendiente no pudo decir hola")
}
if (defaults.dictionary(forKey: "linked") as? [String: String]) != [code: "Pixel"] { failures += 1; print("falla: no guardó el teléfono vinculado") }
defaults.removePersistentDomain(forName: "mando-test")

print(failures == 0 ? "ok: \(lines.count - 1) vectores" : "\(failures) fallas")
exit(failures == 0 ? 0 : 1)
