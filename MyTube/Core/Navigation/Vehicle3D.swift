import SceneKit
import SwiftUI
import UIKit

/// Vehículos 3D construidos con piezas de SceneKit (sin modelos externos): carrocería, cabina, ventanas,
/// ruedas, luces, sirenas, alas, hélices y motores. Se usan en el garaje (vista 3D que gira) y como
/// marcador del mapa (imagen renderizada desde arriba en tres cuartos).
enum Vehicle3D {
    // MARK: - Escena

    static func scene(for kind: VehicleKind, colorHex: String) -> SCNScene {
        let scene = SCNScene()
        let model = node(for: kind, color: UIColor(hexString: colorHex))
        model.name = "vehicle"
        scene.rootNode.addChildNode(model)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 900
        key.light?.castsShadow = true
        key.light?.shadowRadius = 6
        key.light?.shadowColor = UIColor.black.withAlphaComponent(0.45)
        key.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 4, 0)
        scene.rootNode.addChildNode(key)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.intensity = 500
        fill.light?.color = UIColor(red: 0.85, green: 0.92, blue: 1, alpha: 1)
        fill.position = SCNVector3(-5, 4, 4)
        scene.rootNode.addChildNode(fill)

        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light?.type = .directional
        rim.light?.intensity = 600
        rim.eulerAngles = SCNVector3(-Float.pi / 6, Float.pi, 0)
        scene.rootNode.addChildNode(rim)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 380
        scene.rootNode.addChildNode(ambient)
        return scene
    }

    /// Cámara en tres cuartos desde arriba (como un juego de carreras visto en el mapa).
    static func camera(distance: Float = 7, elevation: Float = 0.75) -> SCNNode {
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 32
        camera.position = SCNVector3(0, distance * sin(elevation), distance * cos(elevation))
        camera.look(at: SCNVector3(0, 0.3, 0))
        return camera
    }

    // MARK: - Imagen para el marcador del mapa (en caché)

    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor
    /// `chase`: visto desde atrás, para el mapa inclinado (3D).
    static func image(for kind: VehicleKind, colorHex: String, size: CGFloat = 96, chase: Bool = false) -> UIImage {
        let key = "\(chase ? "chase-" : "")\(kind.rawValue)-\(colorHex)-\(Int(size))"
        if let cached = cache[key] { return cached }
        let scene = scene(for: kind, colorHex: colorHex)
        // Visto desde atrás y arriba: la "nariz" apunta hacia arriba en la imagen (rumbo 0 = norte).
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 30
        camera.position = chase ? SCNVector3(0, 4.4, 7.4) : SCNVector3(0, 7.5, 4.2)
        camera.look(at: SCNVector3(0, 0, -0.4))
        scene.rootNode.addChildNode(camera)
        scene.background.contents = UIColor.clear

        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let image = renderer.snapshot(atTime: 0, with: CGSize(width: size * 2, height: size * 2), antialiasingMode: .multisampling4X)
        cache[key] = image
        return image
    }

    /// Vista de tres cuartos desde adelante (garaje, tarjetas e historial), con sombra en el piso.
    @MainActor
    static func showcaseImage(for kind: VehicleKind, colorHex: String, size: CGFloat = 96) -> UIImage {
        let key = "showcase-\(kind.rawValue)-\(colorHex)-\(Int(size))"
        if let cached = cache[key] { return cached }
        let scene = scene(for: kind, colorHex: colorHex)
        let floor = SCNFloor()
        floor.reflectivity = 0
        let floorMaterial = SCNMaterial()
        floorMaterial.lightingModel = .shadowOnly
        floor.materials = [floorMaterial]
        scene.rootNode.addChildNode(SCNNode(geometry: floor))
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = kind.group == .sky ? 38 : 30
        camera.position = SCNVector3(-4.6, 3.1, -5.4)
        camera.look(at: SCNVector3(0, 0.55, 0))
        scene.rootNode.addChildNode(camera)
        scene.background.contents = UIColor.clear
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let image = renderer.snapshot(atTime: 0, with: CGSize(width: size * 2, height: size * 2), antialiasingMode: .multisampling4X)
        cache[key] = image
        return image
    }

    // MARK: - Modelos

    /// Todos los modelos miran hacia -Z (adelante) y apoyan las ruedas en y = 0.
    static func node(for kind: VehicleKind, color: UIColor) -> SCNNode {
        switch kind {
        case .car:
            return car(color: color, length: 2.4, width: 1.1, height: 0.45, cabin: (1.2, 0.42, 0.15))
        case .sportsCar:
            let n = car(color: color, length: 2.6, width: 1.15, height: 0.35, cabin: (0.95, 0.32, 0.25))
            n.addChildNode(box(1.2, 0.06, 0.25, color: .black, at: SCNVector3(0, 0.75, 1.15))) // alerón
            return n
        case .taxi:
            let n = car(color: color, length: 2.4, width: 1.1, height: 0.45, cabin: (1.2, 0.42, 0.15))
            n.addChildNode(box(0.45, 0.16, 0.25, color: .white, at: SCNVector3(0, 1.18, 0.1)))
            return n
        case .suv:
            return car(color: color, length: 2.6, width: 1.2, height: 0.6, cabin: (1.7, 0.55, 0.3))
        case .jeep:
            let n = car(color: color, length: 2.2, width: 1.15, height: 0.6, cabin: (1.2, 0.5, 0.3), boxy: true)
            n.addChildNode(cylinder(0.32, 0.18, color: .darkGray, at: SCNVector3(0, 0.9, 1.25), axis: .z)) // llanta de repuesto
            return n
        case .pickup:
            let n = car(color: color, length: 2.8, width: 1.2, height: 0.55, cabin: (1.0, 0.55, -0.45))
            n.addChildNode(box(1.1, 0.25, 1.1, color: color.withAlphaComponent(0.85), at: SCNVector3(0, 0.85, 0.75))) // platón
            return n
        case .van:
            return car(color: color, length: 2.8, width: 1.2, height: 0.5, cabin: (2.3, 0.75, 0.15), boxy: true)
        case .bus:
            let n = car(color: color, length: 4.4, width: 1.3, height: 1.2, cabin: (0, 0, 0), boxy: true, wheels: 6)
            for i in 0..<5 {
                n.addChildNode(box(0.02, 0.4, 0.55, color: glass, at: SCNVector3(0.66, 1.25, -1.6 + Float(i) * 0.8)))
                n.addChildNode(box(0.02, 0.4, 0.55, color: glass, at: SCNVector3(-0.66, 1.25, -1.6 + Float(i) * 0.8)))
            }
            n.addChildNode(box(1.2, 0.5, 0.02, color: glass, at: SCNVector3(0, 1.2, -2.21)))
            return n
        case .truck:
            let n = SCNNode()
            n.addChildNode(cab(color: color, at: -1.35))
            n.addChildNode(box(1.3, 1.3, 2.4, color: .white, at: SCNVector3(0, 1.15, 0.55), chamfer: 0.05)) // furgón
            addWheels(to: n, positions: [-1.4, 0.2, 1.3], width: 1.3, radius: 0.32)
            return n
        case .semiTruck:
            let n = SCNNode()
            n.addChildNode(cab(color: color, at: -2.3))
            n.addChildNode(box(1.25, 1.35, 3.6, color: UIColor(white: 0.92, alpha: 1), at: SCNVector3(0, 1.25, 0.55), chamfer: 0.04)) // tráiler
            n.addChildNode(box(1.25, 0.05, 3.6, color: color, at: SCNVector3(0, 0.85, 0.55)))
            addWheels(to: n, positions: [-2.3, -1.4, 1.5, 2.1], width: 1.25, radius: 0.3)
            return n
        case .tractor:
            let n = SCNNode()
            n.addChildNode(box(0.9, 0.55, 1.6, color: color, at: SCNVector3(0, 0.75, -0.3), chamfer: 0.08))
            n.addChildNode(box(0.85, 0.8, 0.8, color: glass, at: SCNVector3(0, 1.35, 0.35), chamfer: 0.05))
            n.addChildNode(box(0.95, 0.06, 0.9, color: color, at: SCNVector3(0, 1.78, 0.35)))
            n.addChildNode(cylinder(0.06, 0.6, color: .darkGray, at: SCNVector3(0.25, 1.3, -0.8))) // escape
            n.addChildNode(wheel(radius: 0.55, width: 0.35, at: SCNVector3(0.72, 0.55, 0.45)))
            n.addChildNode(wheel(radius: 0.55, width: 0.35, at: SCNVector3(-0.72, 0.55, 0.45)))
            n.addChildNode(wheel(radius: 0.3, width: 0.25, at: SCNVector3(0.6, 0.3, -0.85)))
            n.addChildNode(wheel(radius: 0.3, width: 0.25, at: SCNVector3(-0.6, 0.3, -0.85)))
            return n
        case .police:
            let n = car(color: color, length: 2.5, width: 1.1, height: 0.45, cabin: (1.2, 0.42, 0.15))
            n.addChildNode(box(1.12, 0.04, 0.5, color: .white, at: SCNVector3(0, 0.62, -0.7)))
            n.addChildNode(lightBar(at: SCNVector3(0, 1.17, 0.1)))
            return n
        case .ambulance:
            let n = car(color: color, length: 2.9, width: 1.25, height: 0.5, cabin: (2.0, 0.9, 0.35), boxy: true)
            n.addChildNode(box(0.5, 0.12, 0.1, color: .systemRed, at: SCNVector3(0, 1.4, 1.36)))
            n.addChildNode(box(0.1, 0.12, 0.5, color: .systemRed, at: SCNVector3(0.63, 1.1, 0.35)))
            n.addChildNode(lightBar(at: SCNVector3(0, 1.82, -0.6)))
            return n
        case .fireTruck:
            let n = SCNNode()
            n.addChildNode(cab(color: color, at: -1.5))
            n.addChildNode(box(1.3, 0.9, 2.6, color: color, at: SCNVector3(0, 0.95, 0.6), chamfer: 0.05))
            let ladder = box(0.4, 0.08, 3.0, color: UIColor(white: 0.85, alpha: 1), at: SCNVector3(0, 1.5, 0.3))
            ladder.eulerAngles.x = -0.12
            n.addChildNode(ladder)
            n.addChildNode(lightBar(at: SCNVector3(0, 1.85, -1.4)))
            addWheels(to: n, positions: [-1.5, 0.6, 1.5], width: 1.3, radius: 0.33)
            return n
        case .motorcycle:
            return twoWheeler(color: color, seat: true, bulky: true)
        case .scooter:
            return twoWheeler(color: color, seat: true, bulky: false)
        case .bicycle:
            return bicycle(color: color)
        case .airplane:
            return airplane(color: color)
        case .helicopter:
            return helicopter(color: color)
        case .rocket:
            return rocket(color: color)
        case .spaceship:
            return spaceship(color: color)
        case .ufo:
            return ufo(color: color)
        }
    }

    // MARK: - Piezas

    private static let glass = UIColor(red: 0.45, green: 0.75, blue: 0.95, alpha: 0.9)

    private static func material(_ color: UIColor, metal: Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .blinn
        m.diffuse.contents = color
        m.specular.contents = UIColor(white: metal ? 1 : 0.75, alpha: 1)
        m.shininess = metal ? 0.9 : 0.55
        m.fresnelExponent = 1.4
        return m
    }

    private static func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, color: UIColor, at position: SCNVector3, chamfer: CGFloat = 0.02) -> SCNNode {
        let geometry = SCNBox(width: w, height: h, length: l, chamferRadius: min(chamfer, min(w, h, l) / 2))
        geometry.materials = [material(color)]
        let node = SCNNode(geometry: geometry)
        node.position = position
        return node
    }

    private enum Axis { case x, y, z }

    private static func cylinder(_ radius: CGFloat, _ height: CGFloat, color: UIColor, at position: SCNVector3, axis: Axis = .y) -> SCNNode {
        let geometry = SCNCylinder(radius: radius, height: height)
        geometry.materials = [material(color, metal: true)]
        let node = SCNNode(geometry: geometry)
        node.position = position
        switch axis {
        case .x: node.eulerAngles.z = .pi / 2
        case .z: node.eulerAngles.x = .pi / 2
        case .y: break
        }
        return node
    }

    private static func wheel(radius: CGFloat, width: CGFloat, at position: SCNVector3) -> SCNNode {
        let tire = SCNCylinder(radius: radius, height: width)
        tire.materials = [material(UIColor(white: 0.08, alpha: 1))]
        let node = SCNNode(geometry: tire)
        node.eulerAngles.z = .pi / 2
        node.position = position
        let hub = SCNCylinder(radius: radius * 0.55, height: width * 1.02)
        hub.materials = [material(UIColor(white: 0.75, alpha: 1), metal: true)]
        node.addChildNode(SCNNode(geometry: hub))
        return node
    }

    private static func addWheels(to node: SCNNode, positions: [Float], width: CGFloat, radius: CGFloat) {
        let x = Float(width) / 2
        for z in positions {
            node.addChildNode(wheel(radius: radius, width: 0.22, at: SCNVector3(x, Float(radius), z)))
            node.addChildNode(wheel(radius: radius, width: 0.22, at: SCNVector3(-x, Float(radius), z)))
        }
    }

    private static func lights(on node: SCNNode, front: Float, back: Float, width: CGFloat, y: Float) {
        let x = Float(width) / 2 - 0.18
        for side in [x, -x] {
            node.addChildNode(box(0.22, 0.1, 0.04, color: UIColor(white: 1, alpha: 1), at: SCNVector3(side, y, front)))
            node.addChildNode(box(0.22, 0.1, 0.04, color: .systemRed, at: SCNVector3(side, y, back)))
        }
    }

    private static func lightBar(at position: SCNVector3) -> SCNNode {
        let bar = SCNNode()
        bar.position = position
        bar.addChildNode(box(0.28, 0.12, 0.2, color: .systemRed, at: SCNVector3(-0.16, 0, 0)))
        bar.addChildNode(box(0.28, 0.12, 0.2, color: .systemBlue, at: SCNVector3(0.16, 0, 0)))
        return bar
    }

    /// Auto genérico: carrocería + cabina con vidrios + ruedas + luces.
    private static func car(color: UIColor, length: CGFloat, width: CGFloat, height: CGFloat,
                            cabin: (length: CGFloat, height: CGFloat, offset: CGFloat), boxy: Bool = false, wheels: Int = 4) -> SCNNode {
        let n = SCNNode()
        let bodyY = Float(0.32 + height / 2)
        n.addChildNode(box(width, height, length, color: color, at: SCNVector3(0, bodyY, 0), chamfer: boxy ? 0.06 : 0.18))
        if cabin.length > 0 {
            let cabinY = Float(0.32 + height + cabin.height / 2 - 0.02)
            n.addChildNode(box(width * 0.92, cabin.height, cabin.length, color: color, at: SCNVector3(0, cabinY, Float(cabin.offset)), chamfer: boxy ? 0.05 : 0.16))
            // vidrios
            n.addChildNode(box(width * 0.86, cabin.height * 0.75, 0.02, color: glass,
                               at: SCNVector3(0, cabinY, Float(cabin.offset - cabin.length / 2) - 0.01)))
            n.addChildNode(box(width * 0.86, cabin.height * 0.7, 0.02, color: glass,
                               at: SCNVector3(0, cabinY, Float(cabin.offset + cabin.length / 2) + 0.01)))
            n.addChildNode(box(width * 0.94, cabin.height * 0.6, cabin.length * 0.8, color: glass, at: SCNVector3(0, cabinY, Float(cabin.offset)), chamfer: 0.05))
        }
        let half = Float(length) / 2 - 0.45
        let positions: [Float] = wheels == 6 ? [-half, half - 0.7, half] : [-half, half]
        addWheels(to: n, positions: positions, width: width, radius: 0.32)
        lights(on: n, front: -Float(length) / 2 - 0.01, back: Float(length) / 2 + 0.01, width: width, y: bodyY + 0.05)
        return n
    }

    /// Cabina de camión.
    private static func cab(color: UIColor, at z: Float) -> SCNNode {
        let n = SCNNode()
        n.addChildNode(box(1.3, 1.1, 1.0, color: color, at: SCNVector3(0, 1.0, z), chamfer: 0.12))
        n.addChildNode(box(1.15, 0.45, 0.02, color: glass, at: SCNVector3(0, 1.25, z - 0.51)))
        lights(on: n, front: z - 0.52, back: z + 0.5, width: 1.3, y: 0.7)
        return n
    }

    private static func twoWheeler(color: UIColor, seat: Bool, bulky: Bool) -> SCNNode {
        let n = SCNNode()
        let r: CGFloat = bulky ? 0.34 : 0.26
        n.addChildNode(wheel(radius: r, width: 0.14, at: SCNVector3(0, Float(r), -0.75)))
        n.addChildNode(wheel(radius: r, width: 0.14, at: SCNVector3(0, Float(r), 0.75)))
        n.addChildNode(box(0.32, bulky ? 0.4 : 0.18, 1.1, color: color, at: SCNVector3(0, bulky ? 0.65 : 0.4, 0), chamfer: 0.1))
        if seat { n.addChildNode(box(0.3, 0.1, 0.55, color: .black, at: SCNVector3(0, bulky ? 0.9 : 0.75, 0.25), chamfer: 0.05)) }
        if !bulky { n.addChildNode(box(0.3, 0.7, 0.12, color: color, at: SCNVector3(0, 0.75, -0.55))) }
        let bars = box(0.7, 0.05, 0.05, color: .darkGray, at: SCNVector3(0, bulky ? 1.05 : 1.12, -0.6))
        n.addChildNode(bars)
        n.addChildNode(box(0.14, 0.1, 0.04, color: .white, at: SCNVector3(0, bulky ? 0.85 : 0.95, -0.66)))
        // Conductor con casco
        let helmet = SCNSphere(radius: 0.18)
        helmet.materials = [material(.white)]
        let head = SCNNode(geometry: helmet)
        head.position = SCNVector3(0, bulky ? 1.55 : 1.5, 0.1)
        n.addChildNode(head)
        n.addChildNode(box(0.4, 0.55, 0.25, color: UIColor(white: 0.2, alpha: 1), at: SCNVector3(0, bulky ? 1.2 : 1.15, 0.15), chamfer: 0.1))
        return n
    }

    private static func bicycle(color: UIColor) -> SCNNode {
        let n = SCNNode()
        for z: Float in [-0.6, 0.6] {
            let ring = SCNTorus(ringRadius: 0.38, pipeRadius: 0.035)
            ring.materials = [material(.black)]
            let wheelNode = SCNNode(geometry: ring)
            wheelNode.eulerAngles.z = .pi / 2
            wheelNode.position = SCNVector3(0, 0.4, z)
            n.addChildNode(wheelNode)
        }
        let frame = box(0.06, 0.06, 1.1, color: color, at: SCNVector3(0, 0.75, 0))
        frame.eulerAngles.x = 0.15
        n.addChildNode(frame)
        n.addChildNode(box(0.06, 0.5, 0.06, color: color, at: SCNVector3(0, 0.6, 0.15)))
        n.addChildNode(box(0.5, 0.04, 0.04, color: .darkGray, at: SCNVector3(0, 1.0, -0.55)))
        n.addChildNode(box(0.16, 0.05, 0.26, color: .black, at: SCNVector3(0, 0.9, 0.2)))
        let helmet = SCNSphere(radius: 0.15)
        helmet.materials = [material(color)]
        let head = SCNNode(geometry: helmet)
        head.position = SCNVector3(0, 1.5, -0.05)
        n.addChildNode(head)
        n.addChildNode(box(0.32, 0.5, 0.2, color: UIColor(white: 0.95, alpha: 1), at: SCNVector3(0, 1.15, 0.05), chamfer: 0.08))
        return n
    }

    private static func airplane(color: UIColor) -> SCNNode {
        let n = SCNNode()
        let body = SCNCapsule(capRadius: 0.32, height: 3.2)
        body.materials = [material(color)]
        let fuselage = SCNNode(geometry: body)
        fuselage.eulerAngles.x = .pi / 2
        fuselage.position = SCNVector3(0, 0.6, 0)
        n.addChildNode(fuselage)
        n.addChildNode(box(3.6, 0.06, 0.7, color: color, at: SCNVector3(0, 0.55, 0.1), chamfer: 0.03)) // alas
        n.addChildNode(box(1.3, 0.05, 0.4, color: color, at: SCNVector3(0, 0.65, 1.35))) // estabilizador
        n.addChildNode(box(0.05, 0.55, 0.45, color: .systemRed, at: SCNVector3(0, 0.95, 1.4))) // timón
        n.addChildNode(cylinder(0.14, 0.5, color: UIColor(white: 0.4, alpha: 1), at: SCNVector3(0.9, 0.42, 0), axis: .z))
        n.addChildNode(cylinder(0.14, 0.5, color: UIColor(white: 0.4, alpha: 1), at: SCNVector3(-0.9, 0.42, 0), axis: .z))
        n.addChildNode(box(0.4, 0.12, 0.3, color: glass, at: SCNVector3(0, 0.82, -1.25), chamfer: 0.05))
        return n
    }

    private static func helicopter(color: UIColor) -> SCNNode {
        let n = SCNNode()
        let cabin = SCNSphere(radius: 0.55)
        cabin.materials = [material(color)]
        let body = SCNNode(geometry: cabin)
        body.scale = SCNVector3(1, 0.9, 1.3)
        body.position = SCNVector3(0, 0.75, -0.2)
        n.addChildNode(body)
        n.addChildNode(box(0.5, 0.35, 0.05, color: glass, at: SCNVector3(0, 0.85, -0.85)))
        n.addChildNode(box(0.12, 0.12, 1.6, color: color, at: SCNVector3(0, 0.85, 1.0)))
        n.addChildNode(box(0.05, 0.4, 0.25, color: color, at: SCNVector3(0, 1.0, 1.75)))
        let rotor = SCNNode()
        rotor.position = SCNVector3(0, 1.38, -0.2)
        rotor.addChildNode(box(3.0, 0.03, 0.14, color: UIColor(white: 0.2, alpha: 1), at: SCNVector3Zero))
        rotor.addChildNode(box(0.14, 0.03, 3.0, color: UIColor(white: 0.2, alpha: 1), at: SCNVector3Zero))
        rotor.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 0.6)))
        n.addChildNode(rotor)
        n.addChildNode(cylinder(0.04, 0.3, color: .darkGray, at: SCNVector3(0, 1.25, -0.2)))
        n.addChildNode(box(0.06, 0.06, 1.2, color: .darkGray, at: SCNVector3(0.4, 0.15, -0.2)))
        n.addChildNode(box(0.06, 0.06, 1.2, color: .darkGray, at: SCNVector3(-0.4, 0.15, -0.2)))
        return n
    }

    private static func rocket(color: UIColor) -> SCNNode {
        let n = SCNNode()
        let tube = SCNCylinder(radius: 0.35, height: 2.0)
        tube.materials = [material(color, metal: true)]
        let body = SCNNode(geometry: tube)
        body.eulerAngles.x = -.pi / 2
        body.position = SCNVector3(0, 0.6, 0)
        n.addChildNode(body)
        let tip = SCNCone(topRadius: 0, bottomRadius: 0.35, height: 0.7)
        tip.materials = [material(.systemRed)]
        let nose = SCNNode(geometry: tip)
        nose.eulerAngles.x = -.pi / 2
        nose.position = SCNVector3(0, 0.6, -1.35)
        n.addChildNode(nose)
        for angle in [0, Float.pi / 2, Float.pi, Float.pi * 1.5] {
            let fin = box(0.05, 0.4, 0.45, color: .systemRed, at: SCNVector3(0, 0, 0))
            fin.position = SCNVector3(sin(angle) * 0.42, 0.6 + cos(angle) * 0.42, 0.85)
            fin.eulerAngles.z = -angle
            n.addChildNode(fin)
        }
        let window = SCNSphere(radius: 0.13)
        window.materials = [material(glass)]
        let porthole = SCNNode(geometry: window)
        porthole.position = SCNVector3(0, 0.92, -0.5)
        n.addChildNode(porthole)
        // Llama del motor
        let flame = SCNCone(topRadius: 0.25, bottomRadius: 0, height: 0.8)
        let fire = SCNMaterial()
        fire.diffuse.contents = UIColor.systemOrange
        fire.emission.contents = UIColor.systemYellow
        flame.materials = [fire]
        let flameNode = SCNNode(geometry: flame)
        flameNode.eulerAngles.x = -.pi / 2
        flameNode.position = SCNVector3(0, 0.6, 1.4)
        flameNode.runAction(.repeatForever(.sequence([.scale(to: 1.15, duration: 0.08), .scale(to: 0.85, duration: 0.08)])))
        n.addChildNode(flameNode)
        return n
    }

    private static func spaceship(color: UIColor) -> SCNNode {
        let n = SCNNode()
        let hull = SCNCone(topRadius: 0.05, bottomRadius: 0.55, height: 2.6)
        hull.materials = [material(color, metal: true)]
        let body = SCNNode(geometry: hull)
        body.eulerAngles.x = -.pi / 2
        body.scale = SCNVector3(1, 1, 0.45)
        body.position = SCNVector3(0, 0.6, 0)
        n.addChildNode(body)
        for side: Float in [-1, 1] {
            let wing = box(1.4, 0.06, 0.9, color: color, at: SCNVector3(side * 0.85, 0.55, 0.55))
            wing.eulerAngles.y = side * 0.35
            n.addChildNode(wing)
            n.addChildNode(cylinder(0.12, 0.6, color: UIColor(white: 0.3, alpha: 1), at: SCNVector3(side * 1.45, 0.55, 0.6), axis: .z))
        }
        n.addChildNode(box(0.35, 0.2, 0.6, color: glass, at: SCNVector3(0, 0.82, -0.2), chamfer: 0.08))
        let glow = SCNMaterial()
        glow.diffuse.contents = UIColor.systemCyan
        glow.emission.contents = UIColor.systemCyan
        let thruster = SCNNode(geometry: SCNSphere(radius: 0.18))
        thruster.geometry?.materials = [glow]
        thruster.position = SCNVector3(0, 0.6, 1.3)
        n.addChildNode(thruster)
        return n
    }

    private static func ufo(color: UIColor) -> SCNNode {
        let n = SCNNode()
        let disc = SCNCylinder(radius: 1.2, height: 0.25)
        disc.materials = [material(UIColor(white: 0.75, alpha: 1), metal: true)]
        let saucer = SCNNode(geometry: disc)
        saucer.position = SCNVector3(0, 0.8, 0)
        n.addChildNode(saucer)
        let dome = SCNSphere(radius: 0.55)
        dome.materials = [material(color.withAlphaComponent(0.85))]
        let top = SCNNode(geometry: dome)
        top.position = SCNVector3(0, 1.05, 0)
        top.scale = SCNVector3(1, 0.7, 1)
        n.addChildNode(top)
        let glow = SCNMaterial()
        glow.diffuse.contents = UIColor.systemGreen
        glow.emission.contents = UIColor.systemGreen
        for i in 0..<8 {
            let angle = Float(i) / 8 * .pi * 2
            let lamp = SCNNode(geometry: SCNSphere(radius: 0.08))
            lamp.geometry?.materials = [glow]
            lamp.position = SCNVector3(cos(angle) * 1.05, 0.75, sin(angle) * 1.05)
            n.addChildNode(lamp)
        }
        saucer.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 4)))
        return n
    }
}

/// Vista 3D del vehículo que gira sola (garaje).
struct VehicleShowroom: View {
    let kind: VehicleKind
    let colorHex: String

    var body: some View {
        SceneView(scene: makeScene(), pointOfView: Vehicle3D.camera(distance: kind.group == .sky ? 9 : 7.5),
                  options: [.allowsCameraControl, .autoenablesDefaultLighting])
            .id("\(kind.rawValue)-\(colorHex)")
    }

    private func makeScene() -> SCNScene {
        let scene = Vehicle3D.scene(for: kind, colorHex: colorHex)
        let floor = SCNFloor()
        floor.reflectivity = 0.15
        let floorMaterial = SCNMaterial()
        floorMaterial.diffuse.contents = UIColor(white: 0.12, alpha: 1)
        floor.materials = [floorMaterial]
        scene.rootNode.addChildNode(SCNNode(geometry: floor))
        scene.rootNode.childNode(withName: "vehicle", recursively: false)?
            .runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 9)))
        scene.background.contents = UIColor.clear
        return scene
    }
}

/// Marcador del mapa: vehículo 3D girado según el rumbo + avatar del conductor.
struct VehicleMarker: View {
    let kind: VehicleKind
    let colorHex: String
    let avatar: String
    var heading: Double = 0
    var size: CGFloat = 64
    var showAvatar = true
    /// El mapa está inclinado.
    var tilted = false
    var name: String?

    /// Desde atrás solo si va casi en la dirección de la cámara; si no, desde arriba (gira bien).
    private var seenFromBehind: Bool {
        guard tilted else { return false }
        let difference = abs((heading + 540).truncatingRemainder(dividingBy: 360) - 180)
        return difference < 30
    }

    var body: some View {
        VStack(spacing: 2) {
            if showAvatar {
                HStack(spacing: 4) {
                    DriverAvatarView(avatar: avatar, size: size * 0.34)
                    if let name {
                        Text(name).font(.caption2.weight(.bold)).lineLimit(1)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.ultraThickMaterial, in: Capsule())
                .shadow(radius: 2)
            }
            ZStack {
                Circle()
                    .fill(Color(hex: colorHex).opacity(0.28))
                    .frame(width: size * 0.95, height: size * 0.95)
                    .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2))
                    .shadow(color: Color(hex: colorHex).opacity(0.6), radius: 8)
                    .scaleEffect(x: 1, y: tilted ? 0.5 : 1)
                    .offset(y: tilted ? size * 0.18 : 0)
                Image(uiImage: Vehicle3D.image(for: kind, colorHex: colorHex, chase: seenFromBehind))
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(heading))
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 3)
            }
        }
    }
}
