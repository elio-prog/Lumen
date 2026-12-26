import SwiftUI

struct PlayerView: View {
    @Environment(PlayerModel.self) private var model

    var body: some View {
        GeometryReader { proxy in
            let metrics = Metrics(scale: Tokens.scale(height: proxy.size.height))
            ZStack {
                VideoInput(model: model)
                if model.hasMedia {
                    if model.isPictureInPicture { PipPlaceholder() }
                    ControlsOverlay(size: proxy.size)
                        .opacity(model.idle.isVisible ? 1 : 0)
                        .allowsHitTesting(model.idle.isVisible)
                        .animation(model.idle.isVisible ? Motion.overlayIn : Motion.overlayOut, value: model.idle.isVisible)
                } else {
                    EmptyPlayerView()
                }
                if let failure = model.failure { FailureView(text: failure) }
                ToastView(toast: model.toast)
                    .padding(.top, metrics(Tokens.Corner.centerY) - Tokens.Toast.height / 2)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .environment(\.metrics, metrics)
        }
        .modifier(AccessibilitySettings())
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .tint(.white)
    }
}

private struct EmptyPlayerView: View {
    @Environment(PlayerModel.self) private var model

    var body: some View {
        VStack(spacing: Tokens.Popover.gap) {
            Text("Glissez une vidéo ici")
                .font(.system(size: Tokens.Text.empty, weight: .semibold))
                .opacity(Tokens.Opacity.text)
            Button { model.showOpenPanel() } label: {
                Text("Ouvrir une vidéo…")
                    .font(.system(size: Tokens.Text.body, weight: .medium))
                    .padding(.horizontal, Tokens.Toast.padding)
                    .frame(height: Tokens.Actions.height)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(ControlButtonStyle())
        }
        .foregroundStyle(.white)
    }
}

private struct FailureView: View {
    let text: String
    @Environment(\.metrics) private var metrics

    var body: some View {
        Text(text)
            .font(.system(size: Tokens.Text.toast, weight: .medium))
            .foregroundStyle(.white.opacity(Tokens.Opacity.text))
            .offset(y: -metrics(Tokens.Transport.play))
            .allowsHitTesting(false)
    }
}

private struct PipPlaceholder: View {
    @Environment(\.metrics) private var metrics

    var body: some View {
        Text("Lecture dans la fenêtre flottante")
            .font(.system(size: metrics.text(Tokens.Text.subtitle), weight: .medium))
            .foregroundStyle(.white.opacity(Tokens.Opacity.secondary))
            .offset(y: metrics(Tokens.Transport.play))
            .allowsHitTesting(false)
    }
}

struct ToastView: View {
    let toast: Toast?

    var body: some View {
        ZStack {
            if let toast {
                Label(toast.text, systemImage: toast.symbol)
                    .font(.system(size: Tokens.Text.toast, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, Tokens.Toast.padding)
                    .frame(height: Tokens.Toast.height)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.opacity)
            }
        }
        .animation(Motion.toast, value: toast == nil)
        .allowsHitTesting(false)
    }
}

#Preview {
    let model = PlayerModel(engine: MockEngine())
    model.open([URL(filePath: "/Vidéos/Exemple 2011.mkv")])
    return PlayerView().environment(model).frame(width: 1512, height: 949).background(.black)
}
