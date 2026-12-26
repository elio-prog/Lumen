import SwiftUI

extension EnvironmentValues {
    /// Réduire les animations : fondus seuls.
    @Entry var reducesMotion = false
    /// Augmenter le contraste : icônes et textes à 100 %.
    @Entry var increasesContrast = false
}

/// Transmet les réglages du système à toute l'interface. En debug, LUMEN_REDUCE_MOTION et LUMEN_CONTRAST les simulent.
struct AccessibilitySettings: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .environment(\.reducesMotion, reduceMotion || Self.isForced("LUMEN_REDUCE_MOTION"))
            .environment(\.increasesContrast, contrast == .increased || Self.isForced("LUMEN_CONTRAST"))
    }

    private static func isForced(_ name: String) -> Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment[name] != nil
        #else
        false
        #endif
    }
}

/// Changement de symbole : remplacement animé, ou simple fondu.
struct SymbolReplacement: ViewModifier {
    @Environment(\.reducesMotion) private var reducesMotion
    func body(content: Content) -> some View { content.contentTransition(reducesMotion ? .opacity : .symbolEffect(.replace)) }
}

extension View {
    /// Présente un curseur dessiné à la main comme un vrai curseur à VoiceOver.
    func accessibilitySlider(_ label: String, value: Double, spoken: String, step: Double, adjust: @escaping (_ increment: Bool) -> Void) -> some View {
        accessibilityRepresentation {
            Slider(value: Binding(get: { min(1, max(0, value)) }, set: { if $0 != value { adjust($0 > value) } }), in: 0...1, step: step) { Text(label) }
                .accessibilityValue(spoken)
        }
    }
}
