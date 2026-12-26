import SwiftUI

/// Tailles, marges et opacités. [M] = mesuré sur docs/reference.png, [P] = proposition.
/// La référence fait 1512 × 982 : la zone sous l'encoche fait 949 pt de haut.
enum Tokens {
    static let referenceHeight = 949.0
    static let scaleRange = 0.7...1.0
    static let minimumText = 11.0
    static let minimumHit = 28.0
    static let margin = 40.0                    // [M]
    static let minimumWindow = CGSize(width: 640, height: 360)
    static let defaultWindow = CGSize(width: 960, height: 540)

    enum Corner {
        static let centerY = 67.0               // [M] 100 − 33
        static let diameter = 34.0              // [M]
        static let icon = 12.8                  // [M] glyphe de 16,5 pt
    }
    enum Volume {
        static let width = 149.0                // [M]
        static let track = 4.0                  // [M]
        static let trackLength = 98.0           // [M]
        static let thumb = 11.0
        static let leading = 13.0
        static let icon = 13.0
        static let iconCenterFromTrailing = 17.0
    }
    enum Transport {
        static let play = 96.0                  // [M]
        static let playIcon = 46.5              // [M] glyphe ≈ 35 × 39
        static let skip = 64.0                  // [M]
        static let skipIcon = 28.4              // [M] glyphe ≈ 28 × 31
        static let skipOffset = 144.0           // [M]
        static let frame = 40.0
        static let frameIcon = 15.0
        static let frameOffset = 212.0
        static let skipTotalOffset = 50.0
    }
    enum Text {
        static let subtitle = 14.6              // [M] « 2011 » fait 29 pt de large
        static let subtitleBaseline = 89.0      // [M] depuis le bas
        static let title = 26.0                 // [M]
        static let titleBaseline = 60.0         // [M] depuis le bas
        static let time = 12.6                  // [M] « −1:43:01 » fait 53 pt de large
        static let body = 13.0
        static let caption = 11.0
        static let toast = 14.0
        static let empty = 20.0
    }
    enum Actions {
        static let centerFromBottom = 76.0      // [M]
        static let height = 36.0                // [M]
        static let pitch = 45.0                 // [M]
        static let icon = 13.0                  // [M]
        /// Retrait des icônes extrêmes, pour garder le pas mesuré dans la capsule.
        static let edge = 9.0
        /// Place ajoutée quand la valeur de vitesse remplace son icône.
        static let speedExtra = 18.0
        static let gapToTitle = 24.0
    }
    enum Timeline {
        static let inset = 108.0                // [M]
        static let centerFromBottom = 40.0      // [M]
        static let height = 6.0                 // [M]
        static let activeHeight = 9.0
        static let thumbWidth = 20.0            // [M]
        static let thumbHeight = 16.0           // [M]
        static let hitHeight = 32.0
        static let timeWidth = 4.25             // largeur de « −1:43:01 » / taille du texte
        static let timeGap = 8.0
        static let timeInset = 42.0             // [M]
    }
    /// Place des temps à côté de la timeline, même quand leur texte atteint sa taille minimale.
    static func timelineInset(_ metrics: Metrics) -> Double {
        max(metrics(Timeline.inset), metrics(Timeline.timeInset) + metrics.text(Text.time) * Timeline.timeWidth + Timeline.timeGap)
    }
    enum Focus {
        static let width = 2.5
        static let shade = 1.0
    }
    enum Preview {
        static let width = 208.0
        static let height = 117.0
        static let corner = 10.0
        /// Au-dessus du titre et de la capsule, pour ne rien recouvrir.
        static let fromBottom = 112.0
        static let labelShadow = 3.0
        static let labelGap = 6.0
    }
    enum Popover {
        static let width = 290.0
        static let speedWidth = 150.0
        static let maximumListHeight = 260.0
        static let minimumListHeight = 60.0
        static let topMargin = 16.0
        static let valueWidth = 48.0
        static let rowSpacing = 2.0
        static let checkSpacing = 8.0
        static let stepperSpacing = 6.0
        /// Hauteur de ce qui entoure la liste : réglages, séparateurs, marges.
        static let subtitleExtras = 150.0
        static let audioExtras = 72.0
        static let corner = 20.0
        static let padding = 10.0
        static let row = 30.0
        static let rowCorner = 8.0
        static let gap = 12.0
    }
    enum Toast {
        static let height = 36.0
        static let padding = 16.0
    }
    enum Pip {
        static let width = 480.0
        static let minimumWidth = 240.0
        static let screenMargin = 24.0
        static let corner = 12.0
        static let button = 30.0
        static let icon = 13.0
    }
    enum Opacity {
        static let centerIcon = 0.95            // [M]
        static let text = 0.85                  // [M]
        static let cornerIcon = 0.62            // [M]
        static let volume = 0.675               // [M]
        static let focusShade = 0.6
        static let hovered = 1.0
        static let disabled = 0.25
        static let played = 1.0                 // [M]
        static let remaining = 0.10             // [M]
        static let remainingContrast = 0.45
        static let trackShade = 0.35
        static let volumeRemaining = 0.2
        static let bottomShade = 0.45
        static let topShade = 0.30
        static let rowHover = 0.12
        static let separator = 0.15
        static let secondary = 0.6
    }
    enum Shade {
        static let bottom = 0.25
        static let top = 0.15
    }

    static func scale(height: Double) -> Double {
        min(scaleRange.upperBound, max(scaleRange.lowerBound, height / referenceHeight))
    }
}

/// Applique l'échelle de la fenêtre aux tailles.
struct Metrics: Equatable {
    var scale = 1.0
    func callAsFunction(_ value: Double) -> Double { value * scale }
    func text(_ value: Double) -> Double { max(Tokens.minimumText, value * scale) }
    /// Marge à ajouter autour d'un contrôle trop petit pour être cliqué.
    func hitPadding(_ value: Double) -> Double { max(0, (Tokens.minimumHit - value * scale) / 2) }
}

extension EnvironmentValues {
    @Entry var metrics = Metrics()
    /// Hauteur disponible au-dessus de la capsule d'actions.
    @Entry var popoverHeight = Double.infinity
}
