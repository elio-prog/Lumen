import SwiftUI

/// Durées et courbes. Valeurs [P] de CLAUDE.md, retenues après comparaison de quatre styles.
enum Motion {
    static let idleDelay: Duration = .seconds(3)
    static let toastDuration: Duration = .seconds(1.2)
    static let skipWindow: Duration = .seconds(0.8)
    static let singleClickDelay: Duration = .seconds(0.25)
    static let scrubInterval = 0.1

    static let overlayIn = Animation.easeOut(duration: titlebarIn)
    static let overlayOut = Animation.easeIn(duration: titlebarOut)
    /// La barre de titre AppKit suit l'overlay.
    static let titlebarIn = 0.20
    static let titlebarOut = 0.35
    static let button = Animation.spring(response: 0.25, dampingFraction: 0.7)
    static let popover = Animation.spring(response: 0.35, dampingFraction: 0.85)
    static let timeline = Animation.easeOut(duration: 0.15)
    static let preview = Animation.easeOut(duration: 0.12)
    static let toast = Animation.easeOut(duration: 0.15)
    /// Remplace toute animation de forme avec Réduire les animations.
    static let reduced = Animation.easeInOut(duration: 0.15)

    static let hoverScale = 1.05
    static let pressScale = 0.93
    static let previewScale = 0.96
    static let popoverScale = 0.4
    static let skipAngle = 20.0
    static let thumbHoverScale = 1.2
}
