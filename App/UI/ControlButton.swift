import SwiftUI

/// Suit survol et focus : l'overlay ne se masque pas pendant ce temps.
/// Rend aussi le contrôle atteignable avec Tab, même sans « Navigation au clavier » dans les réglages de macOS.
struct ControlTracking: ViewModifier {
    @Environment(PlayerModel.self) private var model
    @Environment(\.isEnabled) private var isEnabled
    let id: String
    /// Prend le focus en apparaissant, si l'utilisateur navigue au clavier.
    var takesFocus = false
    /// Reprend le focus quand ce popover, ouvert au clavier, se ferme.
    var opens: PopoverKind?
    var ring = FocusRing.capsule
    let action: (() -> Void)?
    @FocusState private var isFocused: Bool
    @AccessibilityFocusState private var isAccessibilityFocused: Bool
    @State private var openedFromKeyboard = false

    func body(content: Content) -> some View {
        content
            .focusable(action != nil && isEnabled, interactions: .edit)
            .focused($isFocused)
            .focusEffectDisabled()
            .overlay { if isFocused { ring.view } }
            .onKeyPress(keys: [.space, .return], phases: .down) { _ in
                guard let action, isFocused else { return .ignored }
                openedFromKeyboard = opens != nil
                action()
                return .handled
            }
            .accessibilityFocused($isAccessibilityFocused)
            .onHover { model.idle.set(.hover(id), $0) }
            .onChange(of: isFocused || isAccessibilityFocused) { _, focused in model.idle.set(.focus(id), focused) }
            .onChange(of: model.popover) { old, new in
                guard let opens, old == opens else { return }
                if new == nil, openedFromKeyboard { isFocused = true }
                openedFromKeyboard = false
            }
            .onAppear {
                if takesFocus, model.idle.hasKeyboardFocus { Task { isFocused = true } }
            }
            .onDisappear {
                model.idle.set(.hover(id), false)
                model.idle.set(.focus(id), false)
            }
    }
}

/// Anneau de focus blanc, cerné de noir pour rester visible sur toute image.
enum FocusRing {
    case capsule, row

    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .capsule: stroke(Capsule())
        case .row: stroke(RoundedRectangle(cornerRadius: Tokens.Popover.rowCorner))
        }
    }

    @MainActor private func stroke(_ shape: some InsettableShape) -> some View {
        ZStack {
            shape.strokeBorder(.black.opacity(Tokens.Opacity.focusShade), lineWidth: Tokens.Focus.width + Tokens.Focus.shade)
            shape.strokeBorder(.white, lineWidth: Tokens.Focus.width)
        }
        .allowsHitTesting(false)
    }
}

extension View {
    func tracksControl(_ id: String, takesFocus: Bool = false, opens: PopoverKind? = nil, ring: FocusRing = .capsule, action: (() -> Void)? = nil) -> some View {
        modifier(ControlTracking(id: id, takesFocus: takesFocus, opens: opens, ring: ring, action: action))
    }
}

/// Survol et pression, communs à tous les boutons.
struct ControlButtonStyle: ButtonStyle {
    var opacity = Tokens.Opacity.text
    @Environment(\.reducesMotion) private var reduceMotion
    @Environment(\.increasesContrast) private var increasesContrast
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (isHovered || configuration.isPressed || increasesContrast ? Tokens.Opacity.hovered : opacity) : Tokens.Opacity.disabled)
            .scaleEffect(scale(pressed: configuration.isPressed))
            .animation(reduceMotion ? Motion.reduced : Motion.button, value: configuration.isPressed)
            .animation(reduceMotion ? Motion.reduced : Motion.button, value: isHovered)
            .onHover { isHovered = $0 }
    }

    private func scale(pressed: Bool) -> Double {
        guard !reduceMotion, isEnabled else { return 1 }
        return pressed ? Motion.pressScale : isHovered ? Motion.hoverScale : 1
    }
}

/// Bouton rond en verre.
struct GlassButton: View {
    let id: String
    let symbol: String
    let label: String
    let diameter: Double
    let icon: Double
    var weight = Font.Weight.medium
    var opacity = Tokens.Opacity.centerIcon
    var rotation = 0.0
    let action: () -> Void
    @Environment(\.metrics) private var metrics

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: metrics(icon), weight: weight))
                .modifier(SymbolReplacement())
                .rotationEffect(.degrees(rotation))
                .frame(width: metrics(diameter), height: metrics(diameter))
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(Circle().inset(by: -metrics.hitPadding(diameter)))
                .contentShape(.focusEffect, Circle())
        }
        .buttonStyle(ControlButtonStyle(opacity: opacity))
        .accessibilityLabel(label)
        .help(label)
        .tracksControl(id, action: action)
    }
}
