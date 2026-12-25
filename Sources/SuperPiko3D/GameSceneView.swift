import SwiftUI
import SceneKit
import UIKit

struct GameSceneView: UIViewRepresentable {
    @ObservedObject var gameState: GameState

    func makeCoordinator() -> Coordinator {
        Coordinator(gameState: gameState, bridge: gameState.inputBridge)
    }

    func makeUIView(context: Context) -> SCNView {
        let scnView = SCNView()
        scnView.scene = context.coordinator.scene
        scnView.delegate = context.coordinator
        scnView.isPlaying = true
        scnView.loops = true
        scnView.antialiasingMode = .multisampling4X
        scnView.backgroundColor = UIColor(red: 0.36, green: 0.74, blue: 0.98, alpha: 1.0)
        scnView.showsStatistics = false
        scnView.allowsCameraControl = false
        return scnView
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        // Input flows directly through gameState.inputBridge with zero lag.
        gameState.inputBridge.setPlaying(gameState.phase == .playing)
    }

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        let scene = SCNScene()
        private let bridge: InputBridge
        private weak var gameState: GameState?

        // Camera
        private let cameraNode = SCNNode()

        // Custom Hero: Piko (Astro-Fox)
        private let playerNode = SCNNode()
        private let playerBodyGroup = SCNNode()
        private let leftLegNode = SCNNode()
        private let rightLegNode = SCNNode()
        private let leftArmNode = SCNNode()
        private let rightArmNode = SCNNode()
        private let scarfNode = SCNNode()

        // Physics & movement state
        private var velocity = SCNVector3(0, 0, 0)
        private var isGrounded = false
        private var jumpsRemaining = 2
        private var dashTimer: Float = 0
        private var invulnerableTimer: Float = 0
        private var runCycle: Float = 0
        private var facingAngle: Float = 0

        // Trigger tracking
        private var lastJumpCount = 0
        private var lastDashCount = 0
        private var lastResetCount = 0
        private var lastUpdateTime: TimeInterval = 0
        private var levelElapsed: Float = 0
        private var lastReportedSecond = -1
        private var localLives = 3
        private var localScore = 0
        private var localCoins = 0
        private var gameEnded = false

        // Level objects
        private struct Platform {
            let minX: Float
            let maxX: Float
            let minZ: Float
            let maxZ: Float
            let topY: Float
        }

        private struct CoinItem {
            let node: SCNNode
            var collected: Bool = false
            let position: SCNVector3
        }

        private struct MysteryBlock {
            let node: SCNNode
            let position: SCNVector3
            var hit: Bool = false
        }

        private struct EnemyItem {
            let node: SCNNode
            let startX: Float
            let minX: Float
            let maxX: Float
            let y: Float
            let z: Float
            var dir: Float = 1
            var defeated: Bool = false
        }

        private var platforms: [Platform] = []
        private var coins: [CoinItem] = []
        private var mysteryBlocks: [MysteryBlock] = []
        private var enemies: [EnemyItem] = []
        private var clouds: [SCNNode] = []
        private var goalStarNode: SCNNode?
        private var goalPosition = SCNVector3(0, 1.0, -52)
        private let spawnPosition = SCNVector3(0, 1.5, 0)

        init(gameState: GameState, bridge: InputBridge) {
            self.gameState = gameState
            self.bridge = bridge
            super.init()
            setupEnvironment()
            buildPikoHero()
            buildLevel()
            setupCamera()
            resetWorld()
        }

        private func setupEnvironment() {
            scene.background.contents = UIColor(red: 0.36, green: 0.74, blue: 0.98, alpha: 1.0)
            scene.fogStartDistance = 42
            scene.fogEndDistance = 95
            scene.fogColor = UIColor(red: 0.62, green: 0.86, blue: 1.0, alpha: 1.0)

            let sunLight = SCNNode()
            sunLight.light = SCNLight()
            sunLight.light?.type = .directional
            sunLight.light?.color = UIColor(red: 1.0, green: 0.97, blue: 0.90, alpha: 1.0)
            sunLight.light?.intensity = 1150
            sunLight.light?.castsShadow = true
            sunLight.light?.shadowMode = .deferred
            sunLight.light?.shadowColor = UIColor(white: 0, alpha: 0.28)
            sunLight.eulerAngles = SCNVector3(-Float.pi / 3.2, Float.pi / 5, 0)
            scene.rootNode.addChildNode(sunLight)

            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.color = UIColor(red: 0.55, green: 0.75, blue: 0.95, alpha: 1.0)
            ambient.light?.intensity = 520
            scene.rootNode.addChildNode(ambient)

            let cloudCoords: [(Float, Float, Float)] = [
                (-10, 11, -8), (12, 13, -16), (-14, 12, -28),
                (11, 14, -38), (-8, 12, -48), (14, 11, -56)
            ]
            for (x, y, z) in cloudCoords {
                let cloud = makeCloudNode()
                cloud.position = SCNVector3(x, y, z)
                scene.rootNode.addChildNode(cloud)
                clouds.append(cloud)
            }

            let hillColors: [UIColor] = [
                UIColor(red: 0.24, green: 0.72, blue: 0.42, alpha: 1.0),
                UIColor(red: 0.18, green: 0.62, blue: 0.36, alpha: 1.0)
            ]
            let hillPositions: [(Float, Float, Float, Float)] = [
                (-18, -6, -20, 7), (19, -6, -28, 8.5),
                (-22, -6, -45, 9), (20, -6, -54, 7.5)
            ]
            for (idx, item) in hillPositions.enumerated() {
                let hillGeom = SCNSphere(radius: CGFloat(item.3))
                let mat = SCNMaterial()
                mat.diffuse.contents = hillColors[idx % hillColors.count]
                hillGeom.materials = [mat]
                let hillNode = SCNNode(geometry: hillGeom)
                hillNode.scale = SCNVector3(1.2, 1.8, 1.2)
                hillNode.position = SCNVector3(item.0, item.1, item.2)
                scene.rootNode.addChildNode(hillNode)
            }
        }

        private func makeCloudNode() -> SCNNode {
            let group = SCNNode()
            let mat = SCNMaterial()
            mat.diffuse.contents = UIColor.white
            mat.emission.contents = UIColor(white: 0.12, alpha: 1.0)

            let puffs: [(Float, Float, Float, CGFloat)] = [
                (0, 0, 0, 1.1), (-1.0, -0.15, 0.1, 0.85), (1.0, -0.1, -0.1, 0.9), (0.3, 0.45, 0, 0.8)
            ]
            for p in puffs {
                let sphere = SCNSphere(radius: p.3)
                sphere.materials = [mat]
                let node = SCNNode(geometry: sphere)
                node.position = SCNVector3(p.0, p.1, p.2)
                group.addChildNode(node)
            }
            return group
        }

        private func buildPikoHero() {
            let cyanMat = SCNMaterial()
            cyanMat.diffuse.contents = UIColor(red: 0.08, green: 0.72, blue: 0.96, alpha: 1.0)
            cyanMat.specular.contents = UIColor.white

            let whiteMat = SCNMaterial()
            whiteMat.diffuse.contents = UIColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 1.0)

            let goldMat = SCNMaterial()
            goldMat.diffuse.contents = UIColor(red: 1.0, green: 0.76, blue: 0.12, alpha: 1.0)
            goldMat.specular.contents = UIColor.white

            let visorMat = SCNMaterial()
            visorMat.diffuse.contents = UIColor(red: 0.09, green: 0.13, blue: 0.24, alpha: 1.0)
            visorMat.emission.contents = UIColor(red: 0.12, green: 0.75, blue: 1.0, alpha: 0.45)

            let scarfMat = SCNMaterial()
            scarfMat.diffuse.contents = UIColor(red: 1.0, green: 0.32, blue: 0.24, alpha: 1.0)

            // Torso
            let torsoGeom = SCNCapsule(capRadius: 0.34, height: 0.82)
            torsoGeom.materials = [whiteMat]
            let torso = SCNNode(geometry: torsoGeom)
            torso.position = SCNVector3(0, 0.72, 0)
            playerBodyGroup.addChildNode(torso)

            // Chest badge
            let badgeGeom = SCNCylinder(radius: 0.12, height: 0.06)
            badgeGeom.materials = [goldMat]
            let badge = SCNNode(geometry: badgeGeom)
            badge.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            badge.position = SCNVector3(0, 0.78, -0.32)
            playerBodyGroup.addChildNode(badge)

            // Jetpack
            let packGeom = SCNBox(width: 0.38, height: 0.44, length: 0.22, chamferRadius: 0.06)
            packGeom.materials = [cyanMat]
            let pack = SCNNode(geometry: packGeom)
            pack.position = SCNVector3(0, 0.75, 0.32)
            playerBodyGroup.addChildNode(pack)

            // Scarf / Cape tail
            let scarfGeom = SCNBox(width: 0.46, height: 0.12, length: 0.48, chamferRadius: 0.05)
            scarfGeom.materials = [scarfMat]
            scarfNode.geometry = scarfGeom
            scarfNode.position = SCNVector3(0, 1.02, 0.18)
            playerBodyGroup.addChildNode(scarfNode)

            // Head
            let headGeom = SCNSphere(radius: 0.42)
            headGeom.materials = [cyanMat]
            let head = SCNNode(geometry: headGeom)
            head.position = SCNVector3(0, 1.40, 0)
            playerBodyGroup.addChildNode(head)

            // Visor (front face points toward -Z)
            let visorGeom = SCNBox(width: 0.54, height: 0.24, length: 0.16, chamferRadius: 0.08)
            visorGeom.materials = [visorMat]
            let visor = SCNNode(geometry: visorGeom)
            visor.position = SCNVector3(0, 1.40, -0.34)
            playerBodyGroup.addChildNode(visor)

            // Fox/Cat Ears
            let earGeom = SCNCone(topRadius: 0.02, bottomRadius: 0.14, height: 0.30)
            earGeom.materials = [goldMat]
            let leftEar = SCNNode(geometry: earGeom)
            leftEar.position = SCNVector3(-0.24, 1.80, 0.02)
            leftEar.eulerAngles = SCNVector3(0, 0, 0.25)
            playerBodyGroup.addChildNode(leftEar)

            let rightEar = SCNNode(geometry: earGeom)
            rightEar.position = SCNVector3(0.24, 1.80, 0.02)
            rightEar.eulerAngles = SCNVector3(0, 0, -0.25)
            playerBodyGroup.addChildNode(rightEar)

            // Arms
            let armGeom = SCNCapsule(capRadius: 0.10, height: 0.44)
            armGeom.materials = [cyanMat]
            leftArmNode.geometry = armGeom
            leftArmNode.position = SCNVector3(-0.42, 0.78, 0)
            playerBodyGroup.addChildNode(leftArmNode)

            rightArmNode.geometry = armGeom
            rightArmNode.position = SCNVector3(0.42, 0.78, 0)
            playerBodyGroup.addChildNode(rightArmNode)

            // Legs + Gold Boots
            let legGeom = SCNCapsule(capRadius: 0.12, height: 0.42)
            legGeom.materials = [goldMat]
            leftLegNode.geometry = legGeom
            leftLegNode.position = SCNVector3(-0.16, 0.24, 0)
            playerBodyGroup.addChildNode(leftLegNode)

            let rightLegNodeGeom = legGeom
            rightLegNode.geometry = rightLegNodeGeom
            rightLegNode.position = SCNVector3(0.16, 0.24, 0)
            playerBodyGroup.addChildNode(rightLegNode)

            // Floating name tag above Piko's head ("aries")
            let nameTagNode = makeNameTagNode(text: "aries")
            nameTagNode.position = SCNVector3(0, 2.38, 0)
            playerNode.addChildNode(nameTagNode)

            playerNode.addChildNode(playerBodyGroup)
            playerNode.position = spawnPosition
            scene.rootNode.addChildNode(playerNode)
        }

        private func makeNameTagNode(text: String) -> SCNNode {
            let size = CGSize(width: 220, height: 76)
            let renderer = UIGraphicsImageRenderer(size: size)
            let image = renderer.image { ctx in
                let rect = CGRect(x: 6, y: 10, width: size.width - 12, height: size.height - 20)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: rect.height / 2)
                UIColor(red: 0.05, green: 0.10, blue: 0.20, alpha: 0.88).setFill()
                path.fill()
                UIColor(red: 0.28, green: 0.85, blue: 1.0, alpha: 1.0).setStroke()
                path.lineWidth = 4.5
                path.stroke()

                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .center
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 38, weight: .black),
                    .foregroundColor: UIColor(red: 1.0, green: 0.90, blue: 0.22, alpha: 1.0),
                    .paragraphStyle: paragraph
                ]
                let textSize = text.size(withAttributes: attrs)
                let textRect = CGRect(
                    x: rect.origin.x,
                    y: rect.origin.y + (rect.height - textSize.height) / 2,
                    width: rect.width,
                    height: textSize.height
                )
                text.draw(in: textRect, withAttributes: attrs)
            }

            let plane = SCNPlane(width: 1.55, height: 0.54)
            let mat = SCNMaterial()
            mat.diffuse.contents = image
            mat.emission.contents = image
            mat.isDoubleSided = true
            mat.readsFromDepthBuffer = false
            plane.materials = [mat]

            let node = SCNNode(geometry: plane)
            node.renderingOrder = 10
            let billboard = SCNBillboardConstraint()
            billboard.freeAxes = .Y
            node.constraints = [billboard]
            return node
        }

        private func buildLevel() {
            func addPlatform(x: Float, y: Float, z: Float, w: Float, h: Float, d: Float) {
                let dirtMat = SCNMaterial()
                dirtMat.diffuse.contents = UIColor(red: 0.54, green: 0.34, blue: 0.18, alpha: 1.0)
                let grassMat = SCNMaterial()
                grassMat.diffuse.contents = UIColor(red: 0.22, green: 0.78, blue: 0.34, alpha: 1.0)

                let baseGeom = SCNBox(width: CGFloat(w), height: CGFloat(h), length: CGFloat(d), chamferRadius: 0.12)
                baseGeom.materials = [dirtMat]
                let baseNode = SCNNode(geometry: baseGeom)
                baseNode.position = SCNVector3(x, y - h / 2, z)
                scene.rootNode.addChildNode(baseNode)

                let topGeom = SCNBox(width: CGFloat(w + 0.16), height: 0.24, length: CGFloat(d + 0.16), chamferRadius: 0.08)
                topGeom.materials = [grassMat]
                let topNode = SCNNode(geometry: topGeom)
                topNode.position = SCNVector3(x, y - 0.12, z)
                scene.rootNode.addChildNode(topNode)

                platforms.append(Platform(
                    minX: x - w / 2, maxX: x + w / 2,
                    minZ: z - d / 2, maxZ: z + d / 2,
                    topY: y
                ))
            }

            func addPipe(x: Float, baseY: Float, z: Float, height: Float) {
                let pipeMat = SCNMaterial()
                pipeMat.diffuse.contents = UIColor(red: 0.12, green: 0.72, blue: 0.28, alpha: 1.0)
                pipeMat.specular.contents = UIColor.white

                let body = SCNCylinder(radius: 0.72, height: CGFloat(height))
                body.materials = [pipeMat]
                let bodyNode = SCNNode(geometry: body)
                bodyNode.position = SCNVector3(x, baseY + height / 2, z)
                scene.rootNode.addChildNode(bodyNode)

                let rim = SCNCylinder(radius: 0.88, height: 0.36)
                rim.materials = [pipeMat]
                let rimNode = SCNNode(geometry: rim)
                rimNode.position = SCNVector3(x, baseY + height - 0.12, z)
                scene.rootNode.addChildNode(rimNode)

                let innerMat = SCNMaterial()
                innerMat.diffuse.contents = UIColor(red: 0.02, green: 0.20, blue: 0.08, alpha: 1.0)
                let inner = SCNCylinder(radius: 0.62, height: 0.08)
                inner.materials = [innerMat]
                let innerNode = SCNNode(geometry: inner)
                innerNode.position = SCNVector3(x, baseY + height + 0.05, z)
                scene.rootNode.addChildNode(innerNode)

                platforms.append(Platform(
                    minX: x - 0.85, maxX: x + 0.85,
                    minZ: z - 0.85, maxZ: z + 0.85,
                    topY: baseY + height
                ))
            }

            func addMysteryBlock(x: Float, y: Float, z: Float) {
                let goldMat = SCNMaterial()
                goldMat.diffuse.contents = UIColor(red: 1.0, green: 0.78, blue: 0.12, alpha: 1.0)
                goldMat.emission.contents = UIColor(red: 0.35, green: 0.22, blue: 0.0, alpha: 1.0)

                let box = SCNBox(width: 1.0, height: 1.0, length: 1.0, chamferRadius: 0.10)
                box.materials = [goldMat]
                let node = SCNNode(geometry: box)
                node.position = SCNVector3(x, y, z)
                scene.rootNode.addChildNode(node)

                let dotMat = SCNMaterial()
                dotMat.diffuse.contents = UIColor.white
                let dot = SCNBox(width: 0.32, height: 0.32, length: 1.06, chamferRadius: 0.06)
                dot.materials = [dotMat]
                let dotNode = SCNNode(geometry: dot)
                node.addChildNode(dotNode)

                mysteryBlocks.append(MysteryBlock(node: node, position: SCNVector3(x, y, z)))
            }

            func addCoin(x: Float, y: Float, z: Float) {
                let coinMat = SCNMaterial()
                coinMat.diffuse.contents = UIColor(red: 1.0, green: 0.86, blue: 0.12, alpha: 1.0)
                coinMat.specular.contents = UIColor.white
                coinMat.emission.contents = UIColor(red: 0.35, green: 0.26, blue: 0.0, alpha: 1.0)

                let cyl = SCNCylinder(radius: 0.34, height: 0.10)
                cyl.materials = [coinMat]
                let node = SCNNode(geometry: cyl)
                node.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
                node.position = SCNVector3(x, y, z)
                scene.rootNode.addChildNode(node)
                coins.append(CoinItem(node: node, position: SCNVector3(x, y, z)))
            }

            func addEnemy(x: Float, y: Float, z: Float, range: Float) {
                let group = SCNNode()
                let shellMat = SCNMaterial()
                shellMat.diffuse.contents = UIColor(red: 0.92, green: 0.24, blue: 0.24, alpha: 1.0)
                let darkMat = SCNMaterial()
                darkMat.diffuse.contents = UIColor(red: 0.16, green: 0.16, blue: 0.22, alpha: 1.0)
                let eyeMat = SCNMaterial()
                eyeMat.diffuse.contents = UIColor.white

                let body = SCNSphere(radius: 0.44)
                body.materials = [shellMat]
                let bodyNode = SCNNode(geometry: body)
                bodyNode.scale = SCNVector3(1.1, 0.85, 1.0)
                bodyNode.position = SCNVector3(0, 0.42, 0)
                group.addChildNode(bodyNode)

                let cap = SCNCone(topRadius: 0.08, bottomRadius: 0.36, height: 0.32)
                cap.materials = [darkMat]
                let capNode = SCNNode(geometry: cap)
                capNode.position = SCNVector3(0, 0.80, 0)
                group.addChildNode(capNode)

                let eyeGeom = SCNSphere(radius: 0.09)
                eyeGeom.materials = [eyeMat]
                let leftEye = SCNNode(geometry: eyeGeom)
                leftEye.position = SCNVector3(-0.15, 0.48, 0.38)
                group.addChildNode(leftEye)
                let rightEye = SCNNode(geometry: eyeGeom)
                rightEye.position = SCNVector3(0.15, 0.48, 0.38)
                group.addChildNode(rightEye)

                group.position = SCNVector3(x, y, z)
                scene.rootNode.addChildNode(group)
                enemies.append(EnemyItem(node: group, startX: x, minX: x - range, maxX: x + range, y: y, z: z))
            }

            func addTree(x: Float, baseY: Float, z: Float) {
                let trunkMat = SCNMaterial()
                trunkMat.diffuse.contents = UIColor(red: 0.48, green: 0.28, blue: 0.14, alpha: 1.0)
                let leafMat = SCNMaterial()
                leafMat.diffuse.contents = UIColor(red: 0.18, green: 0.68, blue: 0.30, alpha: 1.0)

                let trunk = SCNCylinder(radius: 0.24, height: 1.6)
                trunk.materials = [trunkMat]
                let trunkNode = SCNNode(geometry: trunk)
                trunkNode.position = SCNVector3(x, baseY + 0.8, z)
                scene.rootNode.addChildNode(trunkNode)

                let crown = SCNSphere(radius: 1.05)
                crown.materials = [leafMat]
                let crownNode = SCNNode(geometry: crown)
                crownNode.position = SCNVector3(x, baseY + 2.1, z)
                scene.rootNode.addChildNode(crownNode)
            }

            // World 1-1 islands
            addPlatform(x: 0, y: 0, z: -2, w: 9, h: 3, d: 10)
            addTree(x: -3.2, baseY: 0, z: -4.8)
            addTree(x: 3.4, baseY: 0, z: 0.5)

            // Stepping bridge
            addPlatform(x: 0, y: 0.8, z: -11.5, w: 6.5, h: 3, d: 5.5)
            addPipe(x: 2.1, baseY: 0.8, z: -11.5, height: 1.5)

            // Mid valley arena with patrol bots
            addPlatform(x: 0, y: 1.0, z: -22, w: 10, h: 3, d: 11)
            addMysteryBlock(x: -1.6, y: 4.1, z: -21.5)
            addMysteryBlock(x: 0.0, y: 4.1, z: -21.5)
            addMysteryBlock(x: 1.6, y: 4.1, z: -21.5)
            addPipe(x: -3.5, baseY: 1.0, z: -25.0, height: 1.9)
            addTree(x: 3.8, baseY: 1.0, z: -25.5)

            // Floating sky steps
            addPlatform(x: -2.2, y: 2.1, z: -31.5, w: 4.2, h: 1.4, d: 4.2)
            addPlatform(x: 2.2, y: 3.0, z: -37.0, w: 4.2, h: 1.4, d: 4.2)
            addPlatform(x: 0, y: 3.4, z: -42.5, w: 5.5, h: 1.8, d: 4.8)

            // Final Goal Castle Island
            addPlatform(x: 0, y: 1.0, z: -52, w: 11, h: 3.5, d: 10)
            addTree(x: -4.0, baseY: 1.0, z: -54.8)
            addTree(x: 4.0, baseY: 1.0, z: -54.8)

            // Flagpole & Victory Star Shrine
            let poleMat = SCNMaterial()
            poleMat.diffuse.contents = UIColor(red: 0.92, green: 0.94, blue: 0.98, alpha: 1.0)
            let pole = SCNCylinder(radius: 0.14, height: 5.8)
            pole.materials = [poleMat]
            let poleNode = SCNNode(geometry: pole)
            poleNode.position = SCNVector3(0, 3.9, -52.5)
            scene.rootNode.addChildNode(poleNode)

            let starMat = SCNMaterial()
            starMat.diffuse.contents = UIColor(red: 1.0, green: 0.84, blue: 0.12, alpha: 1.0)
            starMat.emission.contents = UIColor(red: 0.55, green: 0.36, blue: 0.0, alpha: 1.0)
            let starGeom = SCNBox(width: 1.25, height: 1.25, length: 1.25, chamferRadius: 0.25)
            starGeom.materials = [starMat]
            let starNode = SCNNode(geometry: starGeom)
            starNode.position = SCNVector3(0, 6.8, -52.5)
            starNode.eulerAngles = SCNVector3(Float.pi / 4, Float.pi / 4, 0)
            scene.rootNode.addChildNode(starNode)
            goalStarNode = starNode

            // Flag banner
            let flagMat = SCNMaterial()
            flagMat.diffuse.contents = UIColor(red: 1.0, green: 0.30, blue: 0.22, alpha: 1.0)
            let flagGeom = SCNBox(width: 1.8, height: 0.9, length: 0.1, chamferRadius: 0.05)
            flagGeom.materials = [flagMat]
            let flagNode = SCNNode(geometry: flagGeom)
            flagNode.position = SCNVector3(0.95, 5.8, -52.5)
            scene.rootNode.addChildNode(flagNode)

            // Coins arc
            let coinPositions: [(Float, Float, Float)] = [
                (0, 1.3, -3.5), (0, 1.3, -5.2),
                (0, 2.2, -10.0), (0, 2.2, -12.0),
                (-2.0, 2.3, -19.5), (0, 2.3, -19.5), (2.0, 2.3, -19.5),
                (-2.2, 3.5, -31.5), (2.2, 4.4, -37.0),
                (-1.0, 4.8, -42.5), (1.0, 4.8, -42.5),
                (0, 2.4, -49.0)
            ]
            for (cx, cy, cz) in coinPositions {
                addCoin(x: cx, y: cy, z: cz)
            }

            // Patrol enemies
            addEnemy(x: 0, y: 1.0, z: -20.0, range: 3.2)
            addEnemy(x: 1.5, y: 1.0, z: -24.0, range: 2.8)
            addEnemy(x: -1.0, y: 1.0, z: -49.8, range: 2.6)
        }

        private func setupCamera() {
            cameraNode.camera = SCNCamera()
            cameraNode.camera?.fieldOfView = 58
            cameraNode.camera?.zNear = 0.2
            cameraNode.camera?.zFar = 140
            cameraNode.position = SCNVector3(0, 6.2, 9.2)
            cameraNode.eulerAngles = SCNVector3(-0.42, 0, 0)
            scene.rootNode.addChildNode(cameraNode)
        }

        private func resetWorld() {
            playerNode.position = spawnPosition
            velocity = SCNVector3(0, 0, 0)
            isGrounded = false
            jumpsRemaining = 2
            dashTimer = 0
            invulnerableTimer = 0
            facingAngle = 0
            playerBodyGroup.eulerAngles = SCNVector3(0, 0, 0)
            levelElapsed = 0
            lastReportedSecond = -1
            localLives = 3
            localScore = 0
            localCoins = 0
            gameEnded = false

            for idx in coins.indices {
                coins[idx].collected = false
                coins[idx].node.isHidden = false
            }
            for idx in mysteryBlocks.indices {
                mysteryBlocks[idx].hit = false
                let mat = SCNMaterial()
                mat.diffuse.contents = UIColor(red: 1.0, green: 0.78, blue: 0.12, alpha: 1.0)
                mat.emission.contents = UIColor(red: 0.35, green: 0.22, blue: 0.0, alpha: 1.0)
                mysteryBlocks[idx].node.geometry?.materials = [mat]
                mysteryBlocks[idx].node.position = mysteryBlocks[idx].position
            }
            for idx in enemies.indices {
                enemies[idx].defeated = false
                enemies[idx].dir = 1
                enemies[idx].node.isHidden = false
                enemies[idx].node.scale = SCNVector3(1, 1, 1)
                enemies[idx].node.position = SCNVector3(enemies[idx].startX, enemies[idx].y, enemies[idx].z)
            }
        }

        private func respawnAtStart() {
            playerNode.position = spawnPosition
            velocity = SCNVector3(0, 0, 0)
            isGrounded = false
            jumpsRemaining = 2
            invulnerableTimer = 1.4
        }

        private func pushHUDUpdate(score: Int? = nil, coins: Int? = nil, lives: Int? = nil, second: Int? = nil, banner: String? = nil, phase: GamePhase? = nil) {
            let gs = self.gameState
            Task { @MainActor in
                guard let gs else { return }
                if let score { gs.score = score }
                if let coins { gs.coins = coins }
                if let lives { gs.lives = lives }
                if let second { gs.elapsedSeconds = second }
                if let banner { gs.statusBanner = banner }
                if let phase { gs.phase = phase }
            }
        }

        func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
            if lastUpdateTime == 0 {
                lastUpdateTime = time
                return
            }
            let dt = Float(min(time - lastUpdateTime, 0.05))
            lastUpdateTime = time

            let snap = bridge.snapshot()

            if snap.resetCount != lastResetCount {
                lastResetCount = snap.resetCount
                resetWorld()
            }

            // Animate clouds & coins continuously
            for (idx, cloud) in clouds.enumerated() {
                cloud.position.x += sin(Float(time) * 0.25 + Float(idx)) * dt * 0.25
            }
            for coin in coins where !coin.collected {
                coin.node.eulerAngles.y += dt * 3.2
                coin.node.position.y = coin.position.y + sin(Float(time) * 3.5 + coin.position.z) * 0.14
            }
            if let star = goalStarNode {
                star.eulerAngles.y += dt * 2.2
                star.position.y = 6.8 + sin(Float(time) * 3.0) * 0.25
            }

            guard snap.isPlaying && !gameEnded else {
                // Idle bob on title/end screen
                playerBodyGroup.position.y = sin(Float(time) * 2.8) * 0.06
                let targetCam = SCNVector3(playerNode.position.x * 0.5, playerNode.position.y + 4.8, playerNode.position.z + 8.6)
                cameraNode.position.x += (targetCam.x - cameraNode.position.x) * min(dt * 4, 1)
                cameraNode.position.y += (targetCam.y - cameraNode.position.y) * min(dt * 4, 1)
                cameraNode.position.z += (targetCam.z - cameraNode.position.z) * min(dt * 4, 1)
                return
            }

            // Elapsed time HUD update
            levelElapsed += dt
            let sec = Int(levelElapsed)
            if sec != lastReportedSecond {
                lastReportedSecond = sec
                pushHUDUpdate(second: sec)
            }

            if invulnerableTimer > 0 {
                invulnerableTimer -= dt
                playerNode.isHidden = Int(invulnerableTimer * 16) % 2 == 0
            } else {
                playerNode.isHidden = false
            }

            // Handle jump trigger (double jump!)
            if snap.jumpCount != lastJumpCount {
                lastJumpCount = snap.jumpCount
                if isGrounded || jumpsRemaining > 0 {
                    velocity.y = isGrounded ? 11.2 : 9.8
                    isGrounded = false
                    jumpsRemaining = max(0, jumpsRemaining - 1)
                }
            }

            // Handle dash trigger
            if snap.dashCount != lastDashCount {
                lastDashCount = snap.dashCount
                dashTimer = 0.25
                // Give an instant forward lunge even if no direction is currently held
                if abs(snap.moveX) < 0.05 && abs(snap.moveZ) < 0.05 {
                    let lungeX = -sin(facingAngle)
                    let lungeZ = -cos(facingAngle)
                    velocity.x = lungeX * 14.5
                    velocity.z = lungeZ * 14.5
                }
            }

            let speed: Float = dashTimer > 0 ? 14.5 : 7.8
            if dashTimer > 0 { dashTimer -= dt }

            let inputX = snap.moveX
            let inputZ = -snap.moveZ // Up on pad moves forward (-Z)
            let inputMag = sqrt(inputX * inputX + inputZ * inputZ)

            if inputMag > 0.05 {
                let nx = inputX / max(inputMag, 1)
                let nz = inputZ / max(inputMag, 1)
                velocity.x = nx * speed
                velocity.z = nz * speed
                facingAngle = atan2(-nx, -nz)
                runCycle += dt * (dashTimer > 0 ? 16 : 10.5)
            } else if dashTimer <= 0 {
                velocity.x *= max(0, 1 - dt * 11)
                velocity.z *= max(0, 1 - dt * 11)
            } else {
                runCycle += dt * 16
            }

            // Gravity
            velocity.y -= 26.0 * dt

            // Integrate position
            var nextPos = playerNode.position
            nextPos.x += velocity.x * dt
            nextPos.z += velocity.z * dt
            let prevY = nextPos.y
            nextPos.y += velocity.y * dt

            // Platform collision
            isGrounded = false
            let footRadius: Float = 0.35
            for plat in platforms {
                let withinX = nextPos.x + footRadius > plat.minX && nextPos.x - footRadius < plat.maxX
                let withinZ = nextPos.z + footRadius > plat.minZ && nextPos.z - footRadius < plat.maxZ
                if withinX && withinZ {
                    if velocity.y <= 0 && prevY >= plat.topY - 0.35 && nextPos.y <= plat.topY {
                        nextPos.y = plat.topY
                        velocity.y = 0
                        isGrounded = true
                        jumpsRemaining = 2
                        break
                    }
                }
            }

            // Mystery block bonk from below
            for idx in mysteryBlocks.indices where !mysteryBlocks[idx].hit {
                let bp = mysteryBlocks[idx].position
                let dx = abs(nextPos.x - bp.x)
                let dz = abs(nextPos.z - bp.z)
                if dx < 0.85 && dz < 0.85 && nextPos.y + 1.75 >= bp.y - 0.5 && prevY + 1.75 <= bp.y + 0.1 && velocity.y > 0 {
                    mysteryBlocks[idx].hit = true
                    velocity.y = -2.0
                    let usedMat = SCNMaterial()
                    usedMat.diffuse.contents = UIColor(red: 0.56, green: 0.44, blue: 0.32, alpha: 1.0)
                    mysteryBlocks[idx].node.geometry?.materials = [usedMat]
                    mysteryBlocks[idx].node.position.y = bp.y + 0.24
                    localCoins += 3
                    localScore += 300
                    pushHUDUpdate(score: localScore, coins: localCoins, banner: "+300 BONUS!")
                }
            }

            // Fall out of world
            if nextPos.y < -8.0 {
                localLives -= 1
                if localLives <= 0 {
                    gameEnded = true
                    pushHUDUpdate(lives: 0, banner: "Game Over", phase: .gameOver)
                } else {
                    pushHUDUpdate(lives: localLives, banner: "Ups! Sisa \(localLives) nyawa")
                    respawnAtStart()
                }
                return
            }

            playerNode.position = nextPos
            playerBodyGroup.eulerAngles.y = facingAngle

            // Animate limbs
            if isGrounded && inputMag > 0.1 {
                let swing = sin(runCycle) * 0.65
                leftLegNode.eulerAngles.x = swing
                rightLegNode.eulerAngles.x = -swing
                leftArmNode.eulerAngles.x = -swing * 0.8
                rightArmNode.eulerAngles.x = swing * 0.8
                scarfNode.eulerAngles.x = 0.25 + sin(runCycle * 1.4) * 0.18
            } else if !isGrounded {
                leftLegNode.eulerAngles.x = 0.45
                rightLegNode.eulerAngles.x = -0.35
                leftArmNode.eulerAngles.x = -0.8
                rightArmNode.eulerAngles.x = -0.8
                scarfNode.eulerAngles.x = 0.55
            } else {
                leftLegNode.eulerAngles.x = 0
                rightLegNode.eulerAngles.x = 0
                leftArmNode.eulerAngles.x = 0
                rightArmNode.eulerAngles.x = 0
                scarfNode.eulerAngles.x = 0.12
            }

            // Collect coins
            for idx in coins.indices where !coins[idx].collected {
                let cp = coins[idx].node.position
                let dx = nextPos.x - cp.x
                let dy = (nextPos.y + 0.9) - cp.y
                let dz = nextPos.z - cp.z
                if (dx * dx + dy * dy + dz * dz) < 1.15 {
                    coins[idx].collected = true
                    coins[idx].node.isHidden = true
                    localCoins += 1
                    localScore += 100
                    pushHUDUpdate(score: localScore, coins: localCoins)
                }
            }

            // Enemies patrol & collision
            for idx in enemies.indices where !enemies[idx].defeated {
                var e = enemies[idx]
                e.node.position.x += e.dir * 2.1 * dt
                if e.node.position.x > e.maxX { e.dir = -1 }
                if e.node.position.x < e.minX { e.dir = 1 }
                enemies[idx] = e

                let ep = e.node.position
                let dx = nextPos.x - ep.x
                let dz = nextPos.z - ep.z
                let horizDistSq = dx * dx + dz * dz
                if horizDistSq < 0.92 {
                    if velocity.y < -0.5 && nextPos.y > ep.y + 0.35 {
                        // Stomp enemy!
                        enemies[idx].defeated = true
                        enemies[idx].node.scale = SCNVector3(1.2, 0.2, 1.2)
                        enemies[idx].node.isHidden = true
                        velocity.y = 9.2
                        localScore += 250
                        pushHUDUpdate(score: localScore, banner: "STOMP +250!")
                    } else if invulnerableTimer <= 0 && abs(nextPos.y - ep.y) < 1.0 {
                        localLives -= 1
                        if localLives <= 0 {
                            gameEnded = true
                            pushHUDUpdate(lives: 0, banner: "Game Over", phase: .gameOver)
                        } else {
                            pushHUDUpdate(lives: localLives, banner: "Kena musuh! Sisa \(localLives) nyawa")
                            respawnAtStart()
                        }
                        return
                    }
                }
            }

            // Goal reached!
            let gx = nextPos.x - goalPosition.x
            let gz = nextPos.z - goalPosition.z
            if (gx * gx + gz * gz) < 4.4 && nextPos.y >= 0.4 {
                gameEnded = true
                localScore += 1000
                pushHUDUpdate(score: localScore, banner: "VICTORY! +1000", phase: .won)
            }

            // Smooth follow camera
            let targetCamX = nextPos.x * 0.72
            let targetCamY = nextPos.y + 5.6
            let targetCamZ = nextPos.z + 9.2
            cameraNode.position.x += (targetCamX - cameraNode.position.x) * min(dt * 5.0, 1)
            cameraNode.position.y += (targetCamY - cameraNode.position.y) * min(dt * 4.5, 1)
            cameraNode.position.z += (targetCamZ - cameraNode.position.z) * min(dt * 5.5, 1)
        }
    }
}
