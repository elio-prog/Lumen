import Foundation

enum TimeFormat {
    /// « 22:16 », « 1:43:01 ».
    static func clock(_ milliseconds: Int) -> String {
        let seconds = max(0, milliseconds) / 1000
        let (h, m, s) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Temps restant, précédé du signe moins U+2212.
    static func remaining(_ time: Int, of duration: Int) -> String {
        "\u{2212}" + clock((duration / 1000 - time / 1000) * 1000)
    }

    /// « 1 heure 43 minutes 1 seconde », pour VoiceOver.
    static func spoken(_ milliseconds: Int) -> String {
        let seconds = max(0, milliseconds) / 1000
        let parts = [(seconds / 3600, "heure"), (seconds / 60 % 60, "minute"), (seconds % 60, "seconde")]
        let text = parts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 > 1 ? "s" : "")" }
        return text.isEmpty ? "0 seconde" : text.joined(separator: " ")
    }

    /// « 1,25× »
    static func rate(_ rate: Double) -> String { number(rate, digits: 2) + "×" }

    /// « +50 ms », « −1 250 ms », « 0 ms »
    static func delay(_ milliseconds: Int) -> String {
        let sign = milliseconds > 0 ? "+" : milliseconds < 0 ? "\u{2212}" : ""
        return sign + number(Double(abs(milliseconds)), digits: 0) + " ms"
    }

    static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded())) %" }

    private static func number(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).locale(Locale(identifier: "fr_FR")))
    }
}
