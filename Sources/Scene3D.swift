import SwiftUI
import AppKit
import SceneKit

// MARK: - V1 Robô 3D com expressões e falas

enum Robot3DMood { case happy, sad, eating, idle, worried }

struct Robot3DView: NSViewRepresentable {
    let theme: Theme
    var mood: Robot3DMood = .idle
    var allowsTalk = true

    static let lines = [
        "Bip bop! Achei um cache escondido debaixo do tapete.",
        "Eu como gigabytes no café da manhã.",
        "Se o Mac pudesse falar, ele te agradeceria. Ah, espera, ele fala: sou eu!",
        "Modo turbo ativado. Segura o volante!",
        "Lixo digital detectado. Preparando aspirador nuclear.",
        "Fica tranquilo: nada pessoal é apagado sem você ver.",
        "Hoje tem missão nova no Fliperama!",
        "Me faz cosquinha não, eu sou de lata!",
        "Já pensou em liberar uns gigas e comemorar com um café?",
        "Sabia que a Lixeira ainda ocupa espaço? Pois é.",
    ]

    final class Coordinator: NSObject {
        var head: SCNNode?
        var eyes: [SCNNode] = []
        var mouth: SCNNode?
        var root: SCNNode?
        var allowsTalk = true

        @objc func clicked(_ g: NSClickGestureRecognizer) {
            guard let root else { return }
            root.removeAction(forKey: "jump")
            let jump = SCNAction.sequence([
                .group([.moveBy(x: 0, y: 0.5, z: 0, duration: 0.18), .rotateBy(x: 0, y: .pi * 2, z: 0, duration: 0.5)]),
                .moveBy(x: 0, y: -0.5, z: 0, duration: 0.25),
            ])
            root.runAction(jump, forKey: "jump")
            for e in eyes {
                e.runAction(.sequence([.scale(to: 0.3, duration: 0.08), .wait(duration: 0.4), .scale(to: 1, duration: 0.1)]))
            }
            SoundFX.shared.play(.click)
            if allowsTalk, let line = Robot3DView.lines.randomElement() {
                Task { @MainActor in
                    MascotVoice.shared.say(line, force: true)
                    HUDCenter.shared.show("ROBÔ", line, symbol: "face.smiling")
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.allowsCameraControl = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 30
        view.rendersContinuously = false
        let scene = SCNScene()
        view.scene = scene
        build(scene: scene, coordinator: context.coordinator)
        context.coordinator.allowsTalk = allowsTalk
        view.addGestureRecognizer(NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked(_:))))
        view.isPlaying = true
        apply(mood: mood, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        apply(mood: mood, coordinator: context.coordinator)
    }

    private func neon(_ c: Color, emission: Double = 0.6) -> SCNMaterial {
        let m = SCNMaterial()
        let ns = NSColor(c)
        m.diffuse.contents = ns
        m.emission.contents = ns.withAlphaComponent(CGFloat(emission))
        m.lightingModel = .physicallyBased
        m.metalness.contents = 0.6
        m.roughness.contents = 0.3
        return m
    }

    private func build(scene: SCNScene, coordinator: Coordinator) {
        let root = SCNNode()
        scene.rootNode.addChildNode(root)
        coordinator.root = root
        let bodyColor = RobotColor.current.color ?? theme.primary

        // Corpo
        let body = SCNNode(geometry: SCNBox(width: 1.3, height: 1.1, length: 0.9, chamferRadius: 0.25))
        body.geometry?.firstMaterial = neon(bodyColor, emission: 0.25)
        body.position = SCNVector3(0, -0.9, 0)
        root.addChildNode(body)
        // Painel do peito
        let chest = SCNNode(geometry: SCNBox(width: 0.6, height: 0.35, length: 0.05, chamferRadius: 0.05))
        chest.geometry?.firstMaterial = neon(theme.secondary, emission: 0.9)
        chest.position = SCNVector3(0, -0.85, 0.46)
        root.addChildNode(chest)
        chest.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.4, duration: 0.6), .fadeOpacity(to: 1, duration: 0.6)])))

        // Cabeça
        let head = SCNNode(geometry: SCNBox(width: 1.6, height: 1.15, length: 1.1, chamferRadius: 0.3))
        head.geometry?.firstMaterial = neon(bodyColor, emission: 0.25)
        head.position = SCNVector3(0, 0.45, 0)
        root.addChildNode(head)
        coordinator.head = head
        // Tela do rosto
        let face = SCNNode(geometry: SCNBox(width: 1.25, height: 0.75, length: 0.05, chamferRadius: 0.15))
        let faceMat = SCNMaterial()
        faceMat.diffuse.contents = NSColor.black
        faceMat.lightingModel = .constant
        face.geometry?.firstMaterial = faceMat
        face.position = SCNVector3(0, 0, 0.56)
        head.addChildNode(face)
        // Olhos
        coordinator.eyes = [-0.3, 0.3].map { x in
            let eye = SCNNode(geometry: SCNCapsule(capRadius: 0.11, height: 0.3))
            eye.geometry?.firstMaterial = neon(theme.secondary, emission: 1)
            eye.position = SCNVector3(x, 0.06, 0.6)
            head.addChildNode(eye)
            return eye
        }
        // Boca
        let mouth = SCNNode(geometry: SCNBox(width: 0.4, height: 0.06, length: 0.02, chamferRadius: 0.03))
        mouth.geometry?.firstMaterial = neon(theme.secondary, emission: 1)
        mouth.position = SCNVector3(0, -0.22, 0.6)
        head.addChildNode(mouth)
        coordinator.mouth = mouth
        // Antena
        let stick = SCNNode(geometry: SCNCylinder(radius: 0.04, height: 0.4))
        stick.geometry?.firstMaterial = neon(bodyColor, emission: 0.2)
        stick.position = SCNVector3(0, 0.75, 0)
        head.addChildNode(stick)
        let ball = SCNNode(geometry: SCNSphere(radius: 0.11))
        ball.geometry?.firstMaterial = neon(theme.secondary, emission: 1)
        ball.position = SCNVector3(0, 0.98, 0)
        head.addChildNode(ball)
        ball.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.2, duration: 0.4), .fadeOpacity(to: 1, duration: 0.4)])))
        // Braços
        for x in [-0.85, 0.85] {
            let arm = SCNNode(geometry: SCNCapsule(capRadius: 0.13, height: 0.8))
            arm.geometry?.firstMaterial = neon(bodyColor, emission: 0.2)
            arm.position = SCNVector3(x, -0.85, 0)
            arm.eulerAngles.z = CGFloat(x > 0 ? 0.3 : -0.3)
            root.addChildNode(arm)
            arm.runAction(.repeatForever(.sequence([
                .rotateBy(x: 0.25, y: 0, z: 0, duration: 0.8),
                .rotateBy(x: -0.25, y: 0, z: 0, duration: 0.8),
            ])))
        }
        // Jato embaixo
        let jet = SCNNode(geometry: SCNCone(topRadius: 0.25, bottomRadius: 0.02, height: 0.5))
        jet.geometry?.firstMaterial = neon(theme.accent, emission: 1)
        jet.position = SCNVector3(0, -1.7, 0)
        root.addChildNode(jet)
        jet.runAction(.repeatForever(.sequence([.scale(to: 0.8, duration: 0.1), .scale(to: 1.1, duration: 0.1)])))

        // Flutuando e olhando em volta
        root.runAction(.repeatForever(.sequence([.moveBy(x: 0, y: 0.15, z: 0, duration: 1.1), .moveBy(x: 0, y: -0.15, z: 0, duration: 1.1)])))
        head.runAction(.repeatForever(.sequence([
            .rotateTo(x: 0, y: 0.35, z: 0, duration: 1.6), .wait(duration: 0.8),
            .rotateTo(x: 0, y: -0.35, z: 0, duration: 1.6), .wait(duration: 0.8),
        ])))
        // Piscar
        for e in coordinator.eyes {
            e.runAction(.repeatForever(.sequence([.wait(duration: 3.2), .scale(to: 0.1, duration: 0.06), .scale(to: 1, duration: 0.08)])))
        }

        // Luz e câmera
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 38
        camera.position = SCNVector3(0, 0, 6.2)
        scene.rootNode.addChildNode(camera)
        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .omni
        key.light?.intensity = 900
        key.position = SCNVector3(2, 3, 5)
        scene.rootNode.addChildNode(key)
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 350
        scene.rootNode.addChildNode(ambient)
    }

    private func apply(mood: Robot3DMood, coordinator: Coordinator) {
        guard let mouth = coordinator.mouth else { return }
        switch mood {
        case .happy:
            mouth.scale = SCNVector3(1.3, 1, 1)
            coordinator.eyes.forEach { $0.scale = SCNVector3(1, 0.6, 1) }
        case .sad, .worried:
            mouth.scale = SCNVector3(0.6, 1, 1)
            coordinator.eyes.forEach { $0.scale = SCNVector3(1, 0.5, 1) }
        case .eating:
            mouth.scale = SCNVector3(1, 4, 1)
            coordinator.eyes.forEach { $0.scale = SCNVector3(1, 1, 1) }
        case .idle:
            mouth.scale = SCNVector3(1, 1, 1)
            coordinator.eyes.forEach { $0.scale = SCNVector3(1, 1, 1) }
        }
    }
}

// MARK: - V2 Mapa do disco como cidade 3D

struct City3DView: NSViewRepresentable {
    let theme: Theme
    let entries: [MapEntry]
    let onOpen: (MapEntry) -> Void

    final class Coordinator: NSObject {
        var entries: [String: MapEntry] = [:]
        var onOpen: ((MapEntry) -> Void)?
        weak var view: SCNView?
        var signature = ""

        @objc func clicked(_ g: NSClickGestureRecognizer) {
            guard let view else { return }
            let p = g.location(in: view)
            let hits = view.hitTest(p, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
            for hit in hits {
                var node: SCNNode? = hit.node
                while let n = node {
                    if let name = n.name, let e = entries[name] {
                        SoundFX.shared.play(.whoosh)
                        onOpen?(e)
                        return
                    }
                    node = n.parent
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.allowsCameraControl = true
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 30
        context.coordinator.view = view
        view.addGestureRecognizer(NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked(_:))))
        rebuild(view, context.coordinator)
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        rebuild(view, context.coordinator)
    }

    private func rebuild(_ view: SCNView, _ c: Coordinator) {
        let top = Array(entries.sorted { $0.size > $1.size }.prefix(36))
        let sig = top.map { $0.id + "\($0.size)" }.joined()
        c.onOpen = onOpen
        guard sig != c.signature else { return }
        c.signature = sig
        c.entries = Dictionary(top.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        let scene = SCNScene()
        let city = SCNNode()
        scene.rootNode.addChildNode(city)
        let palette = [theme.primary, theme.secondary, theme.accent, theme.danger]
        let maxSize = Double(top.first?.size ?? 1)
        let cols = max(1, Int(Double(top.count).squareRoot().rounded(.up)))
        let spacing: CGFloat = 1.6
        let offset = CGFloat(cols - 1) * spacing / 2

        // Chão com grade neon
        let floor = SCNNode(geometry: SCNPlane(width: CGFloat(cols) * spacing + 3, height: CGFloat(cols) * spacing + 3))
        let fm = SCNMaterial()
        fm.diffuse.contents = gridImage(NSColor(theme.primary))
        fm.diffuse.wrapS = .repeat
        fm.diffuse.wrapT = .repeat
        fm.diffuse.contentsTransform = SCNMatrix4MakeScale(CGFloat(cols) + 2, CGFloat(cols) + 2, 1)
        fm.lightingModel = .constant
        fm.isDoubleSided = true
        floor.geometry?.firstMaterial = fm
        floor.eulerAngles.x = -.pi / 2
        city.addChildNode(floor)

        for (i, e) in top.enumerated() {
            let row = i / cols, col = i % cols
            let h = CGFloat(0.25 + 5.5 * (Double(e.size) / maxSize).squareRoot())
            let color = NSColor(palette[i % palette.count])
            let box = SCNBox(width: 1.1, height: h, length: 1.1, chamferRadius: 0.04)
            let m = SCNMaterial()
            m.diffuse.contents = color.withAlphaComponent(0.85)
            m.emission.contents = windowsImage(color)
            m.lightingModel = .physicallyBased
            m.metalness.contents = 0.4
            m.roughness.contents = 0.4
            box.materials = [m]
            let node = SCNNode(geometry: box)
            node.name = e.id
            node.position = SCNVector3(CGFloat(col) * spacing - offset, h / 2, CGFloat(row) * spacing - offset)
            // Prédio "cresce" do chão
            node.scale = SCNVector3(1, 0.01, 1)
            node.position.y = 0
            node.runAction(.group([
                .scale(to: 1, duration: 0.6 + Double(i) * 0.02),
                .move(to: SCNVector3(CGFloat(col) * spacing - offset, h / 2, CGFloat(row) * spacing - offset), duration: 0.6 + Double(i) * 0.02),
            ]))
            city.addChildNode(node)
            // Nome em cima dos maiores
            if i < 8 {
                let text = SCNText(string: String(e.name.prefix(16)) + "\n" + formatBytes(e.size), extrusionDepth: 0)
                text.font = NSFont.monospacedSystemFont(ofSize: 0.28, weight: .bold)
                text.flatness = 0.05
                let tm = SCNMaterial()
                tm.diffuse.contents = NSColor.white
                tm.lightingModel = .constant
                text.materials = [tm]
                let label = SCNNode(geometry: text)
                let (minV, maxV) = label.boundingBox
                label.pivot = SCNMatrix4MakeTranslation((maxV.x - minV.x) / 2 + minV.x, minV.y, 0)
                label.position = SCNVector3(0, h / 2 + 0.25, 0)
                label.constraints = [SCNBillboardConstraint()]
                node.addChildNode(label)
            }
        }
        city.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 80)))

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 45
        let dist = CGFloat(cols) * spacing * 1.25 + 4
        camera.position = SCNVector3(0, dist * 0.7, dist)
        camera.look(at: SCNVector3(0, 1, 0))
        scene.rootNode.addChildNode(camera)
        let light = SCNNode()
        light.light = SCNLight()
        light.light?.type = .directional
        light.light?.intensity = 800
        light.eulerAngles = SCNVector3(-0.9, 0.6, 0)
        scene.rootNode.addChildNode(light)
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 300
        scene.rootNode.addChildNode(ambient)
        view.scene = scene
        view.pointOfView = camera
        view.isPlaying = true
    }

    private func gridImage(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { r in
            NSColor.black.withAlphaComponent(0.6).setFill()
            r.fill()
            color.withAlphaComponent(0.7).setStroke()
            let p = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5))
            p.lineWidth = 1.5
            p.stroke()
            return true
        }
    }

    private func windowsImage(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 128), flipped: false) { r in
            color.withAlphaComponent(0.15).setFill()
            r.fill()
            for y in stride(from: 6, to: 122, by: 12) {
                for x in stride(from: 6, to: 58, by: 14) where (x * 7 + y * 3) % 5 != 0 {
                    NSColor.white.withAlphaComponent(0.55).setFill()
                    NSRect(x: x, y: y, width: 8, height: 6).fill()
                }
            }
            return true
        }
    }
}

// MARK: - E6 Holograma que gira com o mouse

struct InteractiveHologram: View {
    let theme: Theme
    let usedFraction: Double
    let junkFraction: Double
    var size: CGFloat = 200
    @State private var tilt = CGSize.zero
    @State private var drag = CGSize.zero

    var body: some View {
        HologramDisk(theme: theme, usedFraction: usedFraction, junkFraction: junkFraction, size: size)
            .rotation3DEffect(.degrees(Double(tilt.width + drag.width) * 0.4), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(Double(-(tilt.height + drag.height)) * 0.3), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    withAnimation(.interactiveSpring()) { tilt = CGSize(width: p.x - size / 2, height: p.y - size / 2) }
                case .ended:
                    withAnimation(.spring()) { tilt = .zero }
                }
            }
            .gesture(DragGesture()
                .onChanged { v in drag = v.translation }
                .onEnded { _ in withAnimation(.spring(response: 0.8, dampingFraction: 0.5)) { drag = .zero } })
            .help("Passe o mouse ou arraste para girar o holograma")
    }
}

// MARK: - E2 Robô aspirador durante a limpeza

struct VacuumRobotView: View {
    let theme: Theme
    private let junkSymbols = ["doc.fill", "photo.fill", "film.fill", "archivebox.fill", "trash.fill", "folder.fill", "doc.zipper", "music.note"]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let nozzle = CGPoint(x: w * 0.62, y: h * 0.55)
                ZStack {
                    // Lixo voando para o bocal
                    ForEach(0..<14, id: \.self) { i in
                        let phase = ((t * 0.7 + Double(i) / 14).truncatingRemainder(dividingBy: 1))
                        let startX = w * 0.05 + CGFloat((i * 37) % 100) / 100 * w * 0.3
                        let startY = h * 0.1 + CGFloat((i * 53) % 100) / 100 * h * 0.8
                        let x = startX + (nozzle.x - startX) * CGFloat(phase)
                        let y = startY + (nozzle.y - startY) * CGFloat(phase) + CGFloat(sin(phase * .pi * 3 + Double(i))) * 10 * CGFloat(1 - phase)
                        Image(systemName: junkSymbols[i % junkSymbols.count])
                            .font(.system(size: 16 * CGFloat(1 - phase * 0.8)))
                            .foregroundColor(i % 2 == 0 ? theme.secondary : theme.accent)
                            .rotationEffect(.degrees(phase * 720))
                            .opacity(1 - phase * 0.6)
                            .position(x: x, y: y)
                    }
                    // Linhas de sucção
                    ForEach(0..<3, id: \.self) { i in
                        let p = (t * 2 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                        Capsule().stroke(theme.primary.opacity(1 - p), lineWidth: 2)
                            .frame(width: 30 + 60 * p, height: 50 + 80 * p)
                            .position(x: nozzle.x - 20 - 40 * p, y: nozzle.y)
                    }
                    // Bocal + mangueira
                    Path { p in
                        p.move(to: CGPoint(x: nozzle.x, y: nozzle.y))
                        p.addQuadCurve(to: CGPoint(x: w * 0.82, y: h * 0.45), control: CGPoint(x: w * 0.72, y: h * 0.95))
                    }
                    .stroke(theme.primary, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .neonGlow(theme.primary, radius: 4)
                    RoundedRectangle(cornerRadius: 4).fill(theme.secondary)
                        .frame(width: 16, height: 40)
                        .position(nozzle)
                        .neonGlow(theme.secondary, radius: 6)
                    RobotSprite(theme: theme, mood: .eating, size: min(h, 120))
                        .position(x: w * 0.85, y: h * 0.45 + CGFloat(sin(t * 10)) * 2)
                }
            }
        }
    }
}
