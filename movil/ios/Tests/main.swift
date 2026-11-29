import Foundation

// Sella cada paquete de protocolo/vectores.txt y lo compara byte a byte; después prueba los QR.
let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../protocolo/vectores.txt")
let lines = try! String(contentsOf: path, encoding: .utf8).split(separator: "\n")
    .map { $0.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0].trimmingCharacters(in: .whitespaces) }
    .filter { !$0.isEmpty }
func bytes(_ hex: Substring) -> [UInt8] {
    hex == "-" ? [] : stride(from: 0, to: hex.count, by: 2).map { UInt8(hex.dropFirst($0).prefix(2), radix: 16)! }
}

var failures = 0
func check(_ ok: Bool, _ what: String) {
    if !ok { failures += 1; print("falla: \(what)") }
}

let sealer = Sealer(code: lines[0])
for line in lines.dropFirst() {
    let f = line.split(separator: " ")
    check(sealer.seal(seq: UInt64(f[0])!, type: UInt8(f[1])!, payload: bytes(f[2])) == Data(bytes(f[3])), line)
}

// Texto tal como lo arma URLComponents en el Mac.
let mac = Pairing("mando://pair?n=Mac%20de%20prueba&h=192.0.2.10,10.0.0.2&c=ab12")
check(mac?.name == "Mac de prueba" && mac?.hosts == ["192.0.2.10", "10.0.0.2"] && mac?.code == "ab12" && mac?.desktop == .mac, "QR del Mac")
check(Pairing("mando://pair?n=PC&h=10.0.0.3&c=cd34&o=windows")?.desktop == .windows, "QR de Windows")
check(Pairing("https://example.com/?c=ab12") == nil, "QR ajeno")
check(Pairing("mando://pair?n=Mac&h=1.2.3.4") == nil, "QR sin código")
check(Pairing("mando://pair?n=Mac&h=1.2.3.4&c=ab12&o=beos") == nil, "QR de sistema desconocido")

print(failures == 0 ? "ok: \(lines.count - 1) vectores y QR" : "\(failures) fallas")
exit(failures == 0 ? 0 : 1)
