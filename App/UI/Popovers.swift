import SwiftUI

struct PopoverContent: View {
    let kind: PopoverKind
    @Environment(PlayerModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Popover.rowSpacing) {
            switch kind {
            case .chapters: chapters
            case .subtitles: subtitles
            case .audio: audio
            case .speed: speed
            }
        }
        .padding(Tokens.Popover.padding)
        .frame(width: kind == .speed ? Tokens.Popover.speedWidth : Tokens.Popover.width)
        .font(.system(size: Tokens.Text.body))
        .foregroundStyle(.white)
    }

    private var chapters: some View {
        PopoverList(count: model.chapters.count, selected: model.currentChapter?.id) {
            ForEach(model.chapters) { chapter in
                PopoverRow(id: "chapter\(chapter.id)", title: chapter.name, detail: TimeFormat.clock(chapter.start),
                           isSelected: chapter == model.currentChapter) { model.seek(to: chapter) }
                    .id(chapter.id)
            }
        }
    }

    @ViewBuilder private var subtitles: some View {
        PopoverList(count: model.textTracks.count + 1, extras: Tokens.Popover.subtitleExtras) {
            PopoverRow(id: "subtitlesOff", title: "Désactivés", isSelected: !model.subtitlesEnabled) { model.selectTextTrack(nil) }
            ForEach(model.textTracks) { track in
                PopoverRow(id: track.id, title: track.name, isSelected: track.isSelected) { model.selectTextTrack(track.id) }
            }
        }
        PopoverSeparator()
        HStack {
            Text("Taille")
            LevelSlider(value: scalePosition) { position in
                let range = PlayerModel.subtitleScaleRange
                model.setSubtitleScale(range.lowerBound + position * (range.upperBound - range.lowerBound))
            }
            .accessibilitySlider("Taille des sous-titres", value: scalePosition, spoken: TimeFormat.percent(model.subtitleScale), step: 0.05) {
                model.setSubtitleScale(model.subtitleScale + ($0 ? 0.1 : -0.1))
            }
            Text(TimeFormat.percent(model.subtitleScale)).monospacedDigit().frame(width: Tokens.Popover.valueWidth, alignment: .trailing)
        }
        .opacity(model.canScaleSubtitles ? 1 : Tokens.Opacity.disabled)
        .disabled(!model.canScaleSubtitles)
        .help(model.canScaleSubtitles ? "" : "Ces sous-titres (ASS) imposent leur propre taille")
        .frame(height: Tokens.Popover.row)
        .padding(.horizontal, Tokens.Popover.padding)
        DelayRow(id: "subtitleDelay", value: model.subtitleDelay) { model.setSubtitleDelay($0) }
        PopoverSeparator()
        PopoverRow(id: "addSubtitles", title: "Ajouter un fichier…") { model.showSubtitlePanel() }
    }

    private var scalePosition: Double {
        let range = PlayerModel.subtitleScaleRange
        return (model.subtitleScale - range.lowerBound) / (range.upperBound - range.lowerBound)
    }

    @ViewBuilder private var audio: some View {
        PopoverList(count: model.audioTracks.count, extras: Tokens.Popover.audioExtras) {
            ForEach(model.audioTracks) { track in
                PopoverRow(id: track.id, title: track.name, isSelected: track.isSelected) { model.selectAudioTrack(track.id) }
            }
        }
        if model.audioTracks.isEmpty {
            Text("Aucune piste audio").opacity(Tokens.Opacity.secondary)
                .frame(height: Tokens.Popover.row).padding(.horizontal, Tokens.Popover.padding)
        }
        PopoverSeparator()
        DelayRow(id: "audioDelay", value: model.audioDelay) { model.setAudioDelay($0) }
    }

    private var speed: some View {
        ForEach(PlayerModel.rates, id: \.self) { rate in
            PopoverRow(id: "rate\(rate)", title: TimeFormat.rate(rate), isSelected: rate == model.rate) { model.setRate(rate) }
        }
    }
}

/// Liste défilante seulement si elle dépasse la hauteur maximale.
private struct PopoverList<Content: View>: View {
    let count: Int
    var extras = 0.0
    var selected: Int?
    @ViewBuilder let content: Content
    @Environment(\.popoverHeight) private var available

    var body: some View {
        let height = Double(count) * Tokens.Popover.row
        let limit = min(Tokens.Popover.maximumListHeight, max(Tokens.Popover.minimumListHeight, available - extras - 2 * Tokens.Popover.padding))
        ScrollViewReader { proxy in
            ScrollView { VStack(spacing: 0) { content } }
                .scrollDisabled(height <= limit)
                .scrollIndicators(.automatic)
                .frame(height: min(height, limit))
                .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
        }
    }
}

private struct PopoverSeparator: View {
    var body: some View {
        Rectangle().fill(.white.opacity(Tokens.Opacity.separator)).frame(height: 1).padding(Tokens.Popover.padding / 2)
    }
}

private struct PopoverRow: View {
    let id: String
    let title: String
    var detail: String?
    var isSelected = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Tokens.Popover.checkSpacing) {
                Image(systemName: "checkmark").font(.system(size: Tokens.Text.caption, weight: .bold)).opacity(isSelected ? 1 : 0)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if let detail { Text(detail).monospacedDigit().opacity(Tokens.Opacity.secondary) }
            }
            .padding(.horizontal, Tokens.Popover.padding)
            .frame(height: Tokens.Popover.row)
            .background(.white.opacity(isHovered ? Tokens.Opacity.rowHover : 0), in: .rect(cornerRadius: Tokens.Popover.rowCorner))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .tracksControl(id, takesFocus: isSelected, ring: .row, action: action)
    }
}

/// Délai par pas de 50 ms, commun aux sous-titres et à l'audio.
private struct DelayRow: View {
    let id: String
    let value: Int
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: Tokens.Popover.stepperSpacing) {
            Text("Délai")
            Spacer(minLength: 0)
            if value != 0 {
                button("reset", "arrow.counterclockwise", "Réinitialiser le délai") { onChange(0) }
            }
            button("minus", "minus", "Réduire le délai") { onChange(value - PlayerModel.delayStep) }
            Text(TimeFormat.delay(value)).monospacedDigit().frame(minWidth: 64)
                .accessibilityLabel("Délai \(TimeFormat.delay(value))")
            button("plus", "plus", "Augmenter le délai") { onChange(value + PlayerModel.delayStep) }
        }
        .frame(height: Tokens.Popover.row)
        .padding(.horizontal, Tokens.Popover.padding)
    }

    private func button(_ suffix: String, _ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: Tokens.Text.caption, weight: .bold))
                .frame(width: Tokens.minimumHit, height: Tokens.minimumHit)
                .background(.white.opacity(Tokens.Opacity.rowHover), in: .circle)
                .contentShape(Circle())
        }
        .buttonStyle(ControlButtonStyle())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
        .help(label)
        .tracksControl(id + suffix, action: action)
    }
}
