import SwiftUI

/// Tout ce qui flotte sur la vidéo. Ancré aux bords et au centre.
struct ControlsOverlay: View {
    @Environment(PlayerModel.self) private var model
    @Environment(\.metrics) private var metrics
    @Environment(\.increasesContrast) private var increasesContrast
    let size: CGSize

    private var textOpacity: Double { increasesContrast ? 1 : Tokens.Opacity.text }

    var body: some View {
        ZStack {
            shades
            GlassButton(id: "pip", symbol: model.isPictureInPicture ? "pip.exit" : "pip.enter",
                        label: model.isPictureInPicture ? "Quitter l’image dans l’image" : "Image dans l’image",
                        diameter: Tokens.Corner.diameter, icon: Tokens.Corner.icon,
                        opacity: Tokens.Opacity.cornerIcon) { model.togglePictureInPicture() }
                .padding(.leading, metrics(Tokens.margin))
                .padding(.top, metrics(Tokens.Corner.centerY - Tokens.Corner.diameter / 2))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            VolumeCapsule()
                .padding(.trailing, metrics(Tokens.margin))
                .padding(.top, metrics(Tokens.Corner.centerY - Tokens.Corner.diameter / 2))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            TransportCluster()
            titles
            timeline
            ActionCapsule()
                .focusSection()
                .environment(\.popoverHeight, size.height - Tokens.Popover.gap - Tokens.Popover.topMargin
                    - metrics(Tokens.Actions.centerFromBottom + Tokens.Actions.height / 2 + Tokens.Popover.gap))
                .padding(.trailing, metrics(Tokens.margin))
                .padding(.bottom, metrics(Tokens.Actions.centerFromBottom - Tokens.Actions.height / 2))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .foregroundStyle(.white)
    }

    private var shades: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(Tokens.Opacity.topShade), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: size.height * Tokens.Shade.top)
            Spacer(minLength: 0)
            LinearGradient(colors: [.clear, .black.opacity(Tokens.Opacity.bottomShade)], startPoint: .top, endPoint: .bottom)
                .frame(height: size.height * Tokens.Shade.bottom)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private var titles: some View {
        line(model.subtitle, size: Tokens.Text.subtitle, weight: .medium, baseline: Tokens.Text.subtitleBaseline)
        line(model.title, size: Tokens.Text.title, weight: .bold, baseline: Tokens.Text.titleBaseline)
    }

    /// Ancré par sa ligne de base, tronqué avant la capsule d'actions.
    private func line(_ text: String, size fontSize: Double, weight: Font.Weight, baseline: Double) -> some View {
        let width = size.width - metrics(2 * Tokens.margin + ActionCapsule.width + Tokens.Actions.gapToTitle)
        let offset = metrics(baseline)
        return Text(text)
            .font(.system(size: metrics.text(fontSize), weight: weight))
            .lineLimit(1)
            .truncationMode(.tail)
            .opacity(textOpacity)
            .frame(width: max(0, width), alignment: .leading)
            .padding(.leading, metrics(Tokens.margin))
            .alignmentGuide(.bottom) { $0[.lastTextBaseline] + offset }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .allowsHitTesting(false)
    }

    private var timeline: some View {
        ZStack {
            Timeline().padding(.horizontal, Tokens.timelineInset(metrics))
            HStack {
                time(TimeFormat.clock(model.displayTime)).accessibilityLabel("Temps écoulé, \(TimeFormat.spoken(model.displayTime))")
                Spacer()
                Button { model.showsTotalDuration.toggle() } label: {
                    time(model.showsTotalDuration ? TimeFormat.clock(model.duration) : TimeFormat.remaining(model.displayTime, of: model.duration))
                        .frame(minHeight: Tokens.minimumHit)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ControlButtonStyle(opacity: 1))
                .accessibilityLabel(model.showsTotalDuration ? "Durée totale, \(TimeFormat.spoken(model.duration))"
                    : "Temps restant, \(TimeFormat.spoken(model.duration - model.displayTime))")
                .tracksControl("remaining") { model.showsTotalDuration.toggle() }
            }
            .padding(.horizontal, metrics(Tokens.Timeline.timeInset))
        }
        .frame(height: 0)
        .padding(.bottom, metrics(Tokens.Timeline.centerFromBottom))
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func time(_ text: String) -> some View {
        Text(text)
            .font(.system(size: metrics.text(Tokens.Text.time), weight: .medium).monospacedDigit())
            .opacity(textOpacity)
            .fixedSize()
    }
}
