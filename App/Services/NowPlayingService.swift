import MediaPlayer

/// Touches média du clavier et centre de contrôle.
@MainActor
final class NowPlayingService {
    private let model: PlayerModel

    init(model: PlayerModel) {
        self.model = model
        model.onPlaybackChanged = { [weak self] in self?.publish() }
        let center = MPRemoteCommandCenter.shared()
        on(center.playCommand) { $0.play() }
        on(center.pauseCommand) { $0.pause() }
        on(center.togglePlayPauseCommand) { $0.togglePlayback() }
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]
        on(center.skipForwardCommand) { $0.skip(forward: true) }
        on(center.skipBackwardCommand) { $0.skip(forward: false) }
        on(center.nextTrackCommand) { $0.skip(forward: true) }
        on(center.previousTrackCommand) { $0.skip(forward: false) }
        center.changePlaybackPositionCommand.addTarget { @Sendable [weak model] event in
            guard let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in model?.seek(to: Int(position * 1000)) }
            return .success
        }
    }

    private func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor @Sendable (PlayerModel) -> Void) {
        command.addTarget { @Sendable [weak model] _ in
            Task { @MainActor in if let model, model.hasMedia { action(model) } }
            return .success
        }
    }

    private func publish() {
        let center = MPNowPlayingInfoCenter.default()
        guard model.hasMedia else { return center.nowPlayingInfo = nil }
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle: model.title,
            MPMediaItemPropertyPlaybackDuration: Double(model.duration) / 1000,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(model.time) / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: model.isPlaying ? model.rate : 0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        center.playbackState = model.isPlaying ? .playing : .paused
    }
}
