import SwiftUI

struct TransportCluster: View {
    @Environment(PlayerModel.self) private var model
    @Environment(\.metrics) private var metrics
    @Environment(\.reducesMotion) private var reduceMotion
    @State private var backwardAngle = 0.0
    @State private var forwardAngle = 0.0

    var body: some View {
        ZStack {
            GlassButton(id: "play", symbol: model.isPlaying ? "pause.fill" : "play.fill",
                        label: model.isPlaying ? "Pause" : "Lecture",
                        diameter: Tokens.Transport.play, icon: Tokens.Transport.playIcon) { model.togglePlayback() }
            skip(forward: false)
            skip(forward: true)
            if model.canStep {
                Group {
                    step(forward: false)
                    step(forward: true)
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.overlayIn, value: model.canStep)
        .onChange(of: model.backwardSkips) { nudge($backwardAngle, by: -Motion.skipAngle) }
        .onChange(of: model.forwardSkips) { nudge($forwardAngle, by: Motion.skipAngle) }
    }

    private func skip(forward: Bool) -> some View {
        let showsTotal = abs(model.skipTotal) > PlayerModel.skipInterval && (model.skipTotal > 0) == forward
        return GlassButton(id: forward ? "forward" : "backward", symbol: forward ? "goforward.10" : "gobackward.10",
                           label: forward ? "Avancer de 10 secondes" : "Reculer de 10 secondes",
                           diameter: Tokens.Transport.skip, icon: Tokens.Transport.skipIcon,
                           rotation: forward ? forwardAngle : backwardAngle) { model.skip(forward: forward) }
            .overlay {
                Text(Self.total(model.skipTotal))
                    .font(.system(size: metrics.text(Tokens.Text.time), weight: .semibold).monospacedDigit())
                    .fixedSize()
                    .opacity(showsTotal ? Tokens.Opacity.text : 0)
                    .offset(y: metrics(Tokens.Transport.skipTotalOffset))
                    .accessibilityHidden(true)
            }
            .offset(x: metrics(forward ? Tokens.Transport.skipOffset : -Tokens.Transport.skipOffset))
    }

    private func step(forward: Bool) -> some View {
        GlassButton(id: forward ? "nextFrame" : "previousFrame", symbol: forward ? "forward.frame" : "backward.frame",
                    label: forward ? "Image suivante" : "Image précédente",
                    diameter: Tokens.Transport.frame, icon: Tokens.Transport.frameIcon,
                    opacity: Tokens.Opacity.text) { model.step(forward: forward) }
            .buttonRepeatBehavior(.enabled)
            .offset(x: metrics(forward ? Tokens.Transport.frameOffset : -Tokens.Transport.frameOffset))
    }

    static func total(_ milliseconds: Int) -> String {
        "\(milliseconds < 0 ? "\u{2212}" : "+")\(abs(milliseconds) / 1000) s"
    }

    private func nudge(_ angle: Binding<Double>, by value: Double) {
        guard !reduceMotion else { return }
        withAnimation(Motion.button) { angle.wrappedValue = value } completion: {
            withAnimation(Motion.button) { angle.wrappedValue = 0 }
        }
    }
}
