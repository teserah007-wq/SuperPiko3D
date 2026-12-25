import Foundation
import CoreGraphics

enum GamePhase: Equatable {
    case ready
    case playing
    case won
    case gameOver
}

final class InputBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var moveX: Float = 0
    private var moveZ: Float = 0
    private var jumpCount: Int = 0
    private var dashCount: Int = 0
    private var resetCount: Int = 0
    private var isPlaying: Bool = false

    func setMove(dx: Float, dy: Float) {
        lock.lock()
        moveX = dx
        moveZ = dy
        lock.unlock()
    }

    func incrementJump() {
        lock.lock()
        jumpCount += 1
        lock.unlock()
    }

    func incrementDash() {
        lock.lock()
        dashCount += 1
        lock.unlock()
    }

    func incrementReset() {
        lock.lock()
        resetCount += 1
        moveX = 0
        moveZ = 0
        lock.unlock()
    }

    func setPlaying(_ playing: Bool) {
        lock.lock()
        isPlaying = playing
        if !playing {
            moveX = 0
            moveZ = 0
        }
        lock.unlock()
    }

    func snapshot() -> (moveX: Float, moveZ: Float, jumpCount: Int, dashCount: Int, resetCount: Int, isPlaying: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (moveX, moveZ, jumpCount, dashCount, resetCount, isPlaying)
    }
}

@MainActor
final class GameState: ObservableObject {
    @Published var phase: GamePhase = .ready {
        didSet {
            inputBridge.setPlaying(phase == .playing)
        }
    }
    @Published var score: Int = 0
    @Published var coins: Int = 0
    @Published var lives: Int = 3
    @Published var elapsedSeconds: Int = 0
    @Published var statusBanner: String? = nil

    let inputBridge = InputBridge()
    let worldName = "WORLD 1-1"

    func startNewGame() {
        score = 0
        coins = 0
        lives = 3
        elapsedSeconds = 0
        statusBanner = nil
        inputBridge.incrementReset()
        phase = .playing
    }

    func setMoveInput(dx: CGFloat, dy: CGFloat) {
        inputBridge.setMove(dx: Float(dx), dy: Float(dy))
    }

    func triggerJump() {
        if phase == .ready {
            phase = .playing
        }
        inputBridge.incrementJump()
    }

    func triggerDash() {
        if phase == .ready {
            phase = .playing
        }
        inputBridge.incrementDash()
    }

    func showBanner(_ text: String) {
        statusBanner = text
    }
}
