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
        && (UInt8(f[1])! != 7 || sealer.seal(seq: seq, type: 7, payload: bytes(f[2])) == packet)
    if !ok { failures += 1; print("falla: \(line)") }
}
// Repetir el último paquete debe rechazarse.
let last = lines.last!.split(separator: " ")
if sealer.open(Data(bytes(last[3])), now: UInt64(last[0])!) != nil { failures += 1; print("falla: aceptó una repetición") }
print(failures == 0 ? "ok: \(lines.count - 1) vectores" : "\(failures) fallas")
exit(failures == 0 ? 0 : 1)
