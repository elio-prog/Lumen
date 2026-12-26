import Foundation

enum MediaNaming {
    /// Première année plausible, isolée des autres chiffres.
    static func year(in text: String?) -> String? {
        guard let text, let match = text.firstMatch(of: /(?:^|[^0-9])((?:19|20)[0-9]{2})(?:[^0-9p]|$)/) else { return nil }
        return String(match.1)
    }

    static func resolution(_ size: CGSize) -> String {
        guard size.width > 0 else { return "" }
        if size.width >= 3200 { return "4K" }
        return "\(Int(size.width)) × \(Int(size.height))"
    }

    /// Plus grande taille entière de même rapport d'aspect qui tient dans `box`.
    static func fit(_ size: CGSize, in box: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return box }
        let ratio = min(box.width / size.width, box.height / size.height)
        return CGSize(width: max(2, (size.width * ratio).rounded()), height: max(2, (size.height * ratio).rounded()))
    }
}
