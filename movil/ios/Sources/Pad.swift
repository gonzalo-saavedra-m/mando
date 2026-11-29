import SwiftUI
import UIKit

// Tiempos de tocar dos veces y arrastrar. 500 ms de gracia, igual que libinput: alcanza para
// reacomodar el dedo en una pantalla chica sin que la selección se corte.
private let doubleTap: TimeInterval = 0.3
private let dragGrace: TimeInterval = 0.5
// Esquina de clic derecho: mitad derecha del pad, este alto, justo encima del dock (como la de Windows).
private let cornerHeight: CGFloat = 88
// Recorrido con tres dedos para que cuente como gesto: largo, para no confundirlo con un toque.
private let swipeDistance: CGFloat = 48
// Lo que se mueve el dedo antes de dejar de ser un toque, como el touchSlop de Android.
private let slop: CGFloat = 8
// Inercia del scroll, igual que Android: cada 16 ms la velocidad se multiplica por flingDecay
// y se corta bajo flingStop (pt/s). La velocidad se mide en los últimos 100 ms del scroll.
private let flingFrame: TimeInterval = 0.016
private let flingDecay: CGFloat = 0.92
private let flingStop: CGFloat = 50
private let flingWindow: TimeInterval = 0.1

/// Superficie del touchpad: grilla de puntos y esquina de clic derecho; los toques los lee `PadSurface`.
struct Pad: View {
    let link: Link
    let speed: Double
    /// Lo que tapa el dock abajo.
    let bottomInset: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        ZStack(alignment: .bottomTrailing) {
            // Grilla de puntos: marca la superficie táctil sin texto encima.
            Canvas { context, size in
                var y: CGFloat = 10
                while y < size.height {
                    var x: CGFloat = 10
                    while x < size.width {
                        context.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)), with: .color(.zinc800))
                        x += 20
                    }
                    y += 20
                }
            }
            let corner = UnevenRoundedRectangle(topLeadingRadius: 14)
            HStack(spacing: 0) {
                Color.clear
                Text("Clic derecho").font(geist(14, .medium)).foregroundStyle(Color.zinc400)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.zinc800.opacity(0.35), in: corner)
                    .overlay(corner.stroke(Color.zinc700))
            }
            .frame(height: cornerHeight)
            .padding(.bottom, bottomInset)
            PadSurface(link: link, speed: speed, bottomInset: bottomInset)
        }
        .background(Color.zinc925)
        .clipShape(shape)
        .overlay(shape.stroke(Color.zinc800))
    }
}

private struct PadSurface: UIViewRepresentable {
    let link: Link
    let speed: Double
    let bottomInset: CGFloat

    func makeUIView(context: Context) -> TouchPad { TouchPad(link: link) }

    func updateUIView(_ pad: TouchPad, context: Context) {
        pad.speed = CGFloat(speed)
        pad.bottomInset = bottomInset
    }
}

/**
 Touchpad. Un dedo mueve el cursor y dos desplazan. Tocar es clic; tocar con dos dedos o en la
 esquina inferior derecha es clic derecho. Deslizar con tres dedos manda un gesto, uno por
 deslizada, y el computador lo traduce al suyo. Tocar y al tiro tocar de nuevo y arrastrar
 mantiene el botón presionado (seleccionar texto, mover ventanas); al levantar el dedo queda
 presionado `dragGrace` por si vuelve, y un toque lo suelta al tiro. Al soltar un scroll rápido
 sigue desplazando y se frena de a poco; cualquier toque nuevo lo para.
 Envía el movimiento en puntos (equivalen a los dp de Android).
 */
final class TouchPad: UIView {
    var speed: CGFloat = 1.5
    var bottomInset: CGFloat = 0
    private let link: Link
    private let tap = UIImpactFeedbackGenerator(style: .light)
    private let thud = UIImpactFeedbackGenerator(style: .medium)

    // Entre gestos.
    private var lastLeftTap: TimeInterval = 0
    private var dragging = false
    private var release: DispatchWorkItem?
    private var fling: Timer?
    // Del gesto en curso: desde que baja el primer dedo hasta que se levanta el último.
    private var down = CGPoint.zero
    private var armed = false
    private var travel: CGFloat = 0
    private var fingers = 1
    private var swipe = CGVector.zero
    private var swiped = false
    /// Desplazamientos del scroll en curso con su hora, para medir la velocidad al soltar.
    private var scrolls: [(time: TimeInterval, delta: CGVector)] = []

    init(link: Link) {
        self.link = link
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError() }

    private func pressed(_ event: UIEvent?) -> [UITouch] {
        (event?.allTouches ?? []).filter { $0.phase != .ended && $0.phase != .cancelled }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let active = pressed(event)
        fingers = max(fingers, active.count)
        // Solo el primer dedo abre un gesto; los que llegan después se suman a él.
        guard active.count == touches.count, let first = touches.first else { return }
        release?.cancel()
        fling?.invalidate()
        scrolls = []
        armed = !dragging && first.timestamp - lastLeftTap < doubleTap
        down = first.location(in: self)
        travel = 0
        fingers = active.count
        swipe = .zero
        swiped = false
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let active = pressed(event)
        fingers = max(fingers, active.count)
        // Promedio de todos los dedos apoyados; los quietos suman cero.
        var dx: CGFloat = 0, dy: CGFloat = 0
        for touch in touches {
            let now = touch.location(in: self), before = touch.previousLocation(in: self)
            dx += now.x - before.x
            dy += now.y - before.y
        }
        dx /= CGFloat(max(active.count, 1))
        dy /= CGFloat(max(active.count, 1))
        travel += hypot(dx, dy)
        guard travel >= slop else { return }
        if fingers >= 3 {
            guard !swiped else { return }
            swipe.dx += dx
            swipe.dy += dy
            guard hypot(swipe.dx, swipe.dy) >= swipeDistance else { return }
            link.swipe(abs(swipe.dx) > abs(swipe.dy) ? (swipe.dx < 0 ? .left : .right) : (swipe.dy < 0 ? .up : .down))
            thud.impactOccurred()
            swiped = true
        } else if fingers == 2 {
            link.scroll(Float(dx), Float(dy))
            let now = touches.first!.timestamp
            scrolls.append((now, CGVector(dx: dx, dy: dy)))
            scrolls.removeAll { now - $0.time > flingWindow }
        } else {
            if armed && !dragging {
                thud.impactOccurred()
                link.button(down: true)
                dragging = true
            }
            // Aceleración: llegan ~120 eventos/s, así que el largo de cada uno es la velocidad del
            // dedo. Lento queda casi 1:1 para apuntar fino; rápido cruza la pantalla de una pasada.
            // calibración: 0.25 a ojo, igual que en Android; ajustar probando.
            let gain = speed * (1 + hypot(dx, dy) * 0.25)
            link.move(Float(dx * gain), Float(dy * gain))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard pressed(event).isEmpty, let last = touches.first else { return }
        lastLeftTap = 0
        let cornerBottom = bounds.height - bottomInset
        let inCorner = down.x > bounds.width / 2 && (cornerBottom - cornerHeight...cornerBottom).contains(down.y)
        if travel < slop && dragging {
            link.button(down: false)
            dragging = false
        } else if travel < slop && fingers >= 3 {
            // Tocar con tres dedos no hace nada, igual que en el trackpad.
        } else if travel < slop {
            tap.impactOccurred()
            let right = fingers == 2 || inCorner
            link.click(right: right)
            if !right { lastLeftTap = last.timestamp }
        } else if dragging {
            let work = DispatchWorkItem { [weak self] in
                self?.link.button(down: false)
                self?.dragging = false
            }
            release = work
            DispatchQueue.main.asyncAfter(deadline: .now() + dragGrace, execute: work)
        } else if fingers == 2 {
            startFling(until: last.timestamp)
        }
    }

    private func startFling(until end: TimeInterval) {
        // El primer evento de la ventana marca el inicio; su desplazamiento ocurrió antes, así que no cuenta.
        guard let start = scrolls.first?.time, end - start > 0, end - (scrolls.last?.time ?? 0) < flingWindow else { return }
        let sum = scrolls.dropFirst().reduce(CGVector.zero) { CGVector(dx: $0.dx + $1.delta.dx, dy: $0.dy + $1.delta.dy) }
        var v = CGVector(dx: sum.dx / (end - start), dy: sum.dy / (end - start))
        guard hypot(v.dx, v.dy) > flingStop else { return }
        fling = Timer.scheduledTimer(withTimeInterval: flingFrame, repeats: true) { [weak self] timer in
            self?.link.scroll(Float(v.dx * flingFrame), Float(v.dy * flingFrame))
            v.dx *= flingDecay
            v.dy *= flingDecay
            if hypot(v.dx, v.dy) <= flingStop || self == nil { timer.invalidate() }
        }
    }

    override func willMove(toWindow window: UIWindow?) {
        if window == nil { fling?.invalidate() }
    }

    // Una llamada entrante o el centro de control cortan el gesto: no debe quedar el botón presionado.
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard pressed(event).isEmpty else { return }
        if dragging {
            link.button(down: false)
            dragging = false
        }
    }
}
