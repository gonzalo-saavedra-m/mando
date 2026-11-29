import AppKit

/// Traduce comandos del teléfono a eventos del sistema. Requiere permiso de Accesibilidad;
/// sin él, macOS descarta los eventos en silencio.
enum Actions {
    private static var lastClick: (time: TimeInterval, right: Bool, count: Int64) = (0, false, 0)

    static var cursor: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    /// Botón izquierdo presionado desde el teléfono (tocar dos veces y arrastrar).
    private(set) static var leftHeld = false

    /// Mueve el cursor `d` puntos, sin salirse de las pantallas. Devuelve la posición nueva.
    static func move(by d: CGPoint) -> CGPoint {
        let from = cursor
        var to = CGPoint(x: from.x + d.x, y: from.y + d.y)
        if !activeDisplays().contains(where: { $0.contains(to) }),
           let screen = activeDisplays().first(where: { $0.contains(from) }) {
            to.x = min(max(to.x, screen.minX), screen.maxX - 1)
            to.y = min(max(to.y, screen.minY), screen.maxY - 1)
        }
        // Con el botón presionado el movimiento tiene que ser "dragged" para que las apps seleccionen o arrastren.
        CGEvent(mouseEventSource: nil, mouseType: leftHeld ? .leftMouseDragged : .mouseMoved, mouseCursorPosition: to, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        return to
    }

    static func click(right: Bool) {
        // Los eventos sintéticos no traen el conteo de clics; sin esto no existe el doble clic.
        let now = ProcessInfo.processInfo.systemUptime
        let count: Int64 = (lastClick.right == right && now - lastClick.time < NSEvent.doubleClickInterval)
            ? lastClick.count + 1 : 1
        lastClick = (now, right, count)
        let at = cursor
        let types: (CGEventType, CGEventType) = right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
        for type in [types.0, types.1] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: right ? .right : .left)
            event?.setIntegerValueField(.mouseEventClickState, value: count)
            event?.post(tap: .cghidEventTap)
        }
    }

    static func button(down: Bool) {
        guard down != leftHeld else { return }
        leftHeld = down
        let event = CGEvent(mouseEventSource: nil, mouseType: down ? .leftMouseDown : .leftMouseUp, mouseCursorPosition: cursor, mouseButton: .left)
        // Siempre 1: el arrastre selecciona por letra aunque venga justo después de un clic.
        event?.setIntegerValueField(.mouseEventClickState, value: 1)
        event?.post(tap: .cghidEventTap)
    }

    static func scroll(dx: Float, dy: Float) {
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                wheel1: Int32(dy * 2), wheel2: Int32(dx * 2), wheel3: 0)?
            .post(tap: .cghidEventTap)
    }

    static func key(_ code: UInt8) {
        switch code {
        case 0: mediaKey(16) // NX_KEYTYPE_PLAY
        case 1: mediaKey(17) // NX_KEYTYPE_NEXT
        case 2: mediaKey(18) // NX_KEYTYPE_PREVIOUS
        case 3: mediaKey(0)  // NX_KEYTYPE_SOUND_UP
        case 4: mediaKey(1)  // NX_KEYTYPE_SOUND_DOWN
        case 5: mediaKey(7)  // NX_KEYTYPE_MUTE
        case 6: virtualKey(51) // borrar
        case 7: virtualKey(36) // return
        default: break
        }
    }

    /// Deslizar con tres dedos, como en el trackpad. Abajo no hace nada: en el trackpad viene apagado.
    static func swipe(_ direction: UInt8) {
        switch direction {
        case 0: NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
        // Los dedos hacia la izquierda traen el escritorio de la derecha, igual que el trackpad.
        case 2: controlArrow(124) // ⌃→
        case 3: controlArrow(123) // ⌃←
        default: break
        }
    }

    static func type(_ text: String) {
        // keyboardSetUnicodeString acepta hasta 20 unidades UTF-16 por evento.
        let units = Array(text.utf16)
        for start in stride(from: 0, to: units.count, by: 20) {
            let chunk = Array(units[start..<min(start + 20, units.count)])
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    static func power(_ code: UInt8) {
        switch code {
        case 0: _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/pmset"), arguments: ["sleepnow"])
        case 1: NSAppleScript(source: "tell application \"System Events\" to shut down")?.executeAndReturnError(nil)
        default: break
        }
    }

    private static func activeDisplays() -> [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).map(CGDisplayBounds)
    }

    private static func virtualKey(_ key: CGKeyCode) {
        for down in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)?.post(tap: .cghidEventTap)
        }
    }

    /// ⌃ + flecha como un teclado físico: ⌃ abajo, la flecha, ⌃ arriba. Si solo se marcara la flecha
    /// con ⌃, macOS quedaría creyendo que ⌃ sigue presionada y cada clic saldría como clic derecho.
    private static func controlArrow(_ arrow: CGKeyCode) {
        let control: CGKeyCode = 59
        // Las flechas llevan fn y teclado numérico, como las físicas; sin eso no cuentan como atajo.
        let held: CGEventFlags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
        for (key, down, flags) in [(control, true, CGEventFlags.maskControl), (arrow, true, held), (arrow, false, held), (control, false, [])] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Teclas multimedia: eventos NSSystemDefined subtipo 8, igual que el teclado físico.
    /// Así macOS muestra su indicador de volumen y la app que tiene el foco de medios responde.
    private static func mediaKey(_ key: Int) {
        for down in [true, false] {
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: (key << 16) | ((down ? 0xa : 0xb) << 8), data2: -1
            )?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
