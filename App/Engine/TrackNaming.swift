import Foundation

enum TrackNaming {
    /// « Forcés (français) », « Français », ou le nom donné par le moteur.
    static func name(description: String?, language: String?, fallback: String) -> String {
        let label = description.flatMap { $0.isEmpty ? nil : $0 }
        let spoken = language.flatMap { code -> String? in
            guard !code.isEmpty, code != "und" else { return nil }
            return Locale(identifier: "fr").localizedString(forLanguageCode: code)
        }
        switch (label, spoken) {
        case let (label?, spoken?):
            return label.localizedCaseInsensitiveContains(spoken) ? label : "\(label) (\(spoken))"
        case let (label?, nil): return label
        case let (nil, spoken?): return spoken.prefix(1).uppercased() + spoken.dropFirst()
        case (nil, nil): return fallback.replacing(/^Track (?=[0-9]+$)/, with: "Piste ")
        }
    }
}
