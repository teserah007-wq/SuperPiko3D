import SwiftUI

struct ContentView: View {
    @StateObject private var gameState = GameState()

    var body: some View {
        ZStack {
            GameSceneView(gameState: gameState)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                hudBar
                    .padding(.horizontal, 14)
                    .padding(.top, 8)

                if let banner = gameState.statusBanner, gameState.phase == .playing {
                    Text(banner)
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(Color.orange.opacity(0.92))
                                .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
                        )
                        .padding(.top, 8)
                }

                Spacer()

                if gameState.phase == .playing {
                    controlsOverlay
                        .padding(.horizontal, 18)
                        .padding(.bottom, 22)
                }
            }

            if gameState.phase != .playing {
                stateOverlay
                    .padding(.horizontal, 24)
            }
        }
        .statusBarHidden(false)
    }

    private var hudBar: some View {
        HStack(spacing: 8) {
            hudPill(title: "PIKO", value: String(format: "%06d", gameState.score), accent: .yellow)
            hudPill(title: "COIN", value: "x\(gameState.coins)", accent: .orange)
            hudPill(title: gameState.worldName, value: "\(gameState.elapsedSeconds)s", accent: .cyan)

            Spacer(minLength: 4)

            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Image(systemName: index < gameState.lives ? "heart.fill" : "heart")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(index < gameState.lives ? .red : .white.opacity(0.4))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.45))
                    .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
            )
        }
    }

    private func hudPill(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .foregroundColor(accent)
            Text(value)
                .font(.system(size: 13, weight: .black, design: .monospaced))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.45))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.20), lineWidth: 1)
                )
        )
    }

    private var controlsOverlay: some View {
        HStack(alignment: .bottom) {
            // Virtual D-Pad
            VStack(spacing: 6) {
                dpadButton(symbol: "chevron.up", dx: 0, dy: 1)
                HStack(spacing: 6) {
                    dpadButton(symbol: "chevron.left", dx: -1, dy: 0)
                    Circle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 44, height: 44)
                        .overlay(
                            Image(systemName: "circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.5))
                        )
                    dpadButton(symbol: "chevron.right", dx: 1, dy: 0)
                }
                dpadButton(symbol: "chevron.down", dx: 0, dy: -1)
            }

            Spacer()

            // Action Buttons (Dash & Jump)
            HStack(alignment: .bottom, spacing: 12) {
                ActionCircleButton(
                    title: "DASH",
                    symbol: "bolt.fill",
                    size: 62,
                    colors: [Color.orange, Color.red],
                    iconSize: 18,
                    fontSize: 9
                ) {
                    gameState.triggerDash()
                }

                ActionCircleButton(
                    title: "JUMP",
                    symbol: "arrow.up",
                    size: 78,
                    colors: [Color.green, Color(red: 0.08, green: 0.58, blue: 0.24)],
                    iconSize: 24,
                    fontSize: 10
                ) {
                    gameState.triggerJump()
                }
            }
        }
    }

    private func dpadButton(symbol: String, dx: CGFloat, dy: CGFloat) -> some View {
        DPadKeyView(symbol: symbol) { pressed in
            if pressed {
                gameState.setMoveInput(dx: dx, dy: dy)
            } else {
                gameState.setMoveInput(dx: 0, dy: 0)
            }
        }
    }

    private var stateOverlay: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color.cyan, Color.blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 82, height: 82)
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
                Image(systemName: gameState.phase == .won ? "star.fill" : (gameState.phase == .gameOver ? "exclamationmark.triangle.fill" : "sparkles"))
                    .font(.system(size: 38, weight: .black))
                    .foregroundColor(.yellow)
            }

            VStack(spacing: 6) {
                Text(overlayTitle)
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)

                Text(overlaySubtitle)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.88))
                    .multilineTextAlignment(.center)
            }

            if gameState.phase != .ready {
                HStack(spacing: 16) {
                    statChip(label: "SKOR", value: "\(gameState.score)")
                    statChip(label: "KOIN", value: "\(gameState.coins)")
                    statChip(label: "WAKTU", value: "\(gameState.elapsedSeconds)s")
                }
            }

            Button(action: { gameState.startNewGame() }) {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                    Text(gameState.phase == .ready ? "MULAI PETUALANGAN" : "MAIN LAGI")
                }
                .font(.system(size: 16, weight: .black, design: .rounded))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    LinearGradient(colors: [Color.orange, Color.red], startPoint: .leading, endPoint: .trailing)
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .orange.opacity(0.45), radius: 10, y: 5)
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.black.opacity(0.62))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(Color.white.opacity(0.28), lineWidth: 1.5)
                )
        )
    }

    private func statChip(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundColor(.white.opacity(0.7))
            Text(value)
                .font(.system(size: 16, weight: .black, design: .monospaced))
                .foregroundColor(.yellow)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.12))
        )
    }

    private var overlayTitle: String {
        switch gameState.phase {
        case .ready: return "SUPER PIKO 3D"
        case .playing: return ""
        case .won: return "MENANG!"
        case .gameOver: return "GAME OVER"
        }
    }

    private var overlaySubtitle: String {
        switch gameState.phase {
        case .ready:
            return "Petualangan 3D ala platformer klasik dengan karakter baru Piko si Astro-Fox."
        case .playing:
            return ""
        case .won:
            return "Piko berhasil mencapai Bintang Kemenangan di World 1-1!"
        case .gameOver:
            return "Jangan menyerah, kumpulkan koin & lompat ke atas musuh!"
        }
    }
}

private struct DPadKeyView: View {
    let symbol: String
    let onPressChanged: (Bool) -> Void
    @State private var isPressed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .black))
            .foregroundColor(.white)
            .frame(width: 52, height: 52)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isPressed ? Color.orange.opacity(0.85) : Color.black.opacity(0.46))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(isPressed ? 0.9 : 0.35), lineWidth: isPressed ? 2.5 : 1.5)
                    )
            )
            .scaleEffect(isPressed ? 0.92 : 1.0)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isPressed {
                            isPressed = true
                            onPressChanged(true)
                        }
                    }
                    .onEnded { _ in
                        isPressed = false
                        onPressChanged(false)
                    }
            )
    }
}

private struct ActionCircleButton: View {
    let title: String
    let symbol: String
    let size: CGFloat
    let colors: [Color]
    let iconSize: CGFloat
    let fontSize: CGFloat
    let onTrigger: () -> Void
    @State private var isPressed = false

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .black))
            Text(title)
                .font(.system(size: fontSize, weight: .black, design: .rounded))
        }
        .foregroundColor(.white)
        .frame(width: size, height: size)
        .background(
            Circle()
                .fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
        )
        .overlay(
            Circle().stroke(Color.white.opacity(isPressed ? 1.0 : 0.72), lineWidth: isPressed ? 3.5 : 2.2)
        )
        .scaleEffect(isPressed ? 0.90 : 1.0)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isPressed {
                        isPressed = true
                        onTrigger()
                    }
                }
                .onEnded { _ in
                    isPressed = false
                }
        )
    }
}
