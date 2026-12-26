import SwiftUI

struct Timeline: View {
    @Environment(PlayerModel.self) private var model
    @Environment(\.metrics) private var metrics
    @Environment(\.reducesMotion) private var reduceMotion
    @Environment(\.increasesContrast) private var increasesContrast
    @State private var isHovered = false
    /// Position du pointeur dans la timeline, pour placer la vignette.
    @State private var pointer = 0.0

    private var isActive: Bool { isHovered || model.scrubTime != nil }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = metrics(isActive ? Tokens.Timeline.activeHeight : Tokens.Timeline.height)
            let thumbScale = isActive && !reduceMotion ? Motion.thumbHoverScale : 1
            let thumbWidth = metrics(Tokens.Timeline.thumbWidth)
            // [M] Le pouce reste à l'intérieur de la piste.
            let x = thumbWidth / 2 + (width - thumbWidth) * progress
            ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                    // Invisible sur noir, garde la piste lisible sur une image claire.
                    Capsule().fill(.black.opacity(Tokens.Opacity.trackShade))
                    Capsule().fill(.white.opacity(increasesContrast ? Tokens.Opacity.remainingContrast : Tokens.Opacity.remaining))
                    Rectangle().fill(.white.opacity(Tokens.Opacity.played)).frame(width: model.duration > 0 ? x : 0)
                }
                .clipShape(Capsule())
                .frame(height: height)
                Capsule().fill(.white)
                    .frame(width: thumbWidth, height: metrics(Tokens.Timeline.thumbHeight))
                    .scaleEffect(thumbScale)
                    .offset(x: x - thumbWidth / 2)
                    .opacity(model.duration > 0 ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : Motion.timeline, value: isActive)
            .gesture(drag(width: width))
            .onContinuousHover { phase in
                switch phase {
                case let .active(location):
                    isHovered = true
                    pointer = location.x
                    if model.scrubTime == nil { model.showPreview(at: time(at: location.x, width: width)) }
                case .ended:
                    isHovered = false
                    if model.scrubTime == nil { model.clearPreview() }
                }
            }
            .overlay(alignment: .topLeading) { preview(width: width) }
        }
        .frame(height: max(Tokens.minimumHit, metrics(Tokens.Timeline.hitHeight)))
        .accessibilitySlider("Position de lecture", value: progress,
                             spoken: "\(TimeFormat.spoken(model.displayTime)) sur \(TimeFormat.spoken(model.duration))",
                             step: Double(PlayerModel.skipInterval) / Double(max(PlayerModel.skipInterval, model.duration))) { model.skip(forward: $0) }
        .tracksControl("timeline")
    }

    private var progress: Double {
        model.duration > 0 ? min(1, Double(model.displayTime) / Double(model.duration)) : 0
    }

    private func time(at x: Double, width: Double) -> Int {
        let thumbWidth = metrics(Tokens.Timeline.thumbWidth)
        return Int(min(1, max(0, (x - thumbWidth / 2) / max(1, width - thumbWidth))) * Double(model.duration))
    }

    private func drag(width: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                pointer = value.location.x
                let target = time(at: value.location.x, width: width)
                model.scrubTime == nil ? model.beginScrub(at: target) : model.scrub(to: target)
            }
            .onEnded { value in
                model.scrub(to: time(at: value.location.x, width: width))
                model.endScrub()
                if !isHovered { model.clearPreview() }
            }
    }

    @ViewBuilder private func preview(width: Double) -> some View {
        let half = metrics(Tokens.Preview.width) / 2
        // Bornée aux marges latérales, plus larges que la timeline.
        let overflow = Tokens.timelineInset(metrics) - metrics(Tokens.margin)
        let lift = metrics(Tokens.Preview.fromBottom - Tokens.Timeline.centerFromBottom) - max(Tokens.minimumHit, metrics(Tokens.Timeline.hitHeight)) / 2
        let center = min(max(pointer, half - overflow), width + overflow - half)
        ZStack {
            if let preview = model.preview {
                PreviewCard(preview: preview)
                    .fixedSize()
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: Motion.previewScale, anchor: .bottom)))
            }
        }
        .animation(Motion.preview, value: model.preview == nil)
        .frame(width: half * 2, alignment: .bottom)
        .alignmentGuide(.top) { $0[.bottom] + lift }
        .offset(x: center - half)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PreviewCard: View {
    let preview: TimelinePreview
    @Environment(\.metrics) private var metrics

    var body: some View {
        VStack(spacing: metrics(Tokens.Preview.labelGap)) {
            ZStack {
                Color.black
                if let image = preview.image {
                    Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                }
            }
            .frame(width: metrics(Tokens.Preview.width), height: metrics(Tokens.Preview.height))
            .clipShape(RoundedRectangle(cornerRadius: metrics(Tokens.Preview.corner), style: .continuous))
            Text(TimeFormat.clock(preview.time))
                .font(.system(size: metrics.text(Tokens.Text.time), weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(Tokens.Opacity.bottomShade), radius: Tokens.Preview.labelShadow)
        }
    }
}
