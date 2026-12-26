import SwiftUI

/// Curseur blanc à pouce rond : volume et taille des sous-titres.
struct LevelSlider: View {
    let value: Double
    let onChange: (Double) -> Void
    @Environment(\.metrics) private var metrics

    var body: some View {
        GeometryReader { proxy in
            let thumb = metrics(Tokens.Volume.thumb)
            let travel = max(1, proxy.size.width - thumb)
            let x = travel * min(1, max(0, value))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(Tokens.Opacity.volumeRemaining)).frame(height: metrics(Tokens.Volume.track))
                Capsule().fill(.white).frame(width: x + thumb / 2, height: metrics(Tokens.Volume.track))
                Circle().fill(.white).frame(width: thumb, height: thumb).offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { onChange(min(1, max(0, ($0.location.x - thumb / 2) / travel))) })
        }
    }
}

struct VolumeCapsule: View {
    @Environment(PlayerModel.self) private var model
    @Environment(\.metrics) private var metrics
    @Environment(\.increasesContrast) private var increasesContrast
    @State private var isHovered = false

    var body: some View {
        let opacity = isHovered ? Tokens.Opacity.hovered : Tokens.Opacity.cornerIcon
        HStack(spacing: 0) {
            LevelSlider(value: model.isMuted ? 0 : model.volume) { model.setVolume($0) }
                .frame(width: metrics(Tokens.Volume.trackLength))
                .compositingGroup()
                .opacity(isHovered || increasesContrast ? Tokens.Opacity.hovered : Tokens.Opacity.volume)
                .accessibilitySlider("Volume", value: model.isMuted ? 0 : model.volume, spoken: TimeFormat.percent(model.isMuted ? 0 : model.volume),
                                     step: 0.05) { model.setVolume(model.volume + ($0 ? 0.05 : -0.05)) }
            Spacer(minLength: 0)
            Button { model.toggleMute() } label: {
                Image(systemName: Self.symbol(volume: model.volume, muted: model.isMuted))
                    .font(.system(size: metrics(Tokens.Volume.icon), weight: .medium))
                    .frame(width: metrics(Tokens.Volume.iconCenterFromTrailing * 2), height: metrics(Tokens.Corner.diameter))
                    .contentShape(Rectangle())
            }
            .buttonStyle(ControlButtonStyle(opacity: opacity))
            .accessibilityLabel(model.isMuted ? "Rétablir le son" : "Couper le son")
            .help(model.isMuted ? "Rétablir le son" : "Couper le son")
            .tracksControl("mute") { model.toggleMute() }
        }
        .padding(.leading, metrics(Tokens.Volume.leading))
        .frame(width: metrics(Tokens.Volume.width), height: metrics(Tokens.Corner.diameter))
        .glassEffect(.regular.interactive(), in: .capsule)
        .onHover { isHovered = $0; model.idle.set(.hover("volume"), $0) }
    }

    static func symbol(volume: Double, muted: Bool) -> String {
        if muted || volume == 0 { return "speaker.slash.fill" }
        return volume < 0.34 ? "speaker.wave.1.fill" : volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
}
