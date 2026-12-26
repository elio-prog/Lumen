import SwiftUI

struct ActionCapsule: View {
    @Environment(PlayerModel.self) private var model
    @Environment(\.metrics) private var metrics
    @Environment(\.reducesMotion) private var reduceMotion
    @Namespace private var glass

    static let width = Double(PopoverKind.allCases.count) * Tokens.Actions.pitch - Tokens.Actions.edge

    var body: some View {
        GlassEffectContainer(spacing: metrics(Tokens.Popover.gap)) {
            VStack(alignment: .trailing, spacing: metrics(Tokens.Popover.gap)) {
                if let kind = model.popover {
                    PopoverContent(kind: kind)
                        .glassEffect(.regular, in: .rect(cornerRadius: Tokens.Popover.corner))
                        .glassEffectID("popover", in: glass)
                        .glassEffectTransition(reduceMotion ? .identity : .matchedGeometry)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: Motion.popoverScale, anchor: .bottomTrailing)))
                        .onHover { model.idle.set(.hover("popover"), $0) }
                        .onDisappear { model.idle.set(.hover("popover"), false) }
                }
                HStack(spacing: 0) {
                    button(.chapters, "list.bullet", "Chapitres").disabled(model.chapters.isEmpty)
                    button(.subtitles, "captions.bubble", "Sous-titres")
                    button(.audio, "waveform.circle", "Audio")
                    speed
                }
                .frame(width: metrics(Self.width + speedExtra), height: metrics(Tokens.Actions.height))
                .glassEffect(.regular.interactive(), in: .capsule)
                .glassEffectID("capsule", in: glass)
            }
        }
        .animation(reduceMotion ? Motion.reduced : Motion.popover, value: model.popover)
    }

    private var speedExtra: Double { model.rate == 1 ? 0 : Tokens.Actions.speedExtra }

    private func button(_ kind: PopoverKind, _ symbol: String, _ label: String) -> some View {
        slot(kind, label) { Image(systemName: symbol).font(.system(size: metrics(Tokens.Actions.icon), weight: .medium)) }
    }

    @ViewBuilder private var speed: some View {
        slot(.speed, "Vitesse, \(TimeFormat.rate(model.rate))") {
            if model.rate == 1 {
                Image(systemName: "gauge.with.dots.needle.50percent").font(.system(size: metrics(Tokens.Actions.icon), weight: .medium))
            } else {
                Text(TimeFormat.rate(model.rate)).font(.system(size: metrics.text(Tokens.Text.body), weight: .semibold)).fixedSize()
            }
        }
    }

    private func slot(_ kind: PopoverKind, _ label: String, @ViewBuilder content: () -> some View) -> some View {
        Button { model.toggle(kind) } label: {
            content()
                .frame(width: metrics((Self.width + Tokens.Actions.edge) / Double(PopoverKind.allCases.count) + (kind == .speed ? speedExtra : 0)), height: metrics(Tokens.Actions.height))
                .contentShape(Rectangle().inset(by: -metrics.hitPadding(Tokens.Actions.height)))
        }
        .buttonStyle(ControlButtonStyle(opacity: model.popover == kind ? Tokens.Opacity.hovered : Tokens.Opacity.cornerIcon))
        .accessibilityLabel(label)
        .help(label)
        .tracksControl(kind.rawValue, opens: kind) { model.toggle(kind) }
    }
}
