import ShadowCore

/// Translated world names and subtitles (the level data stores them in English).
extension WorldInfo {
    var displayName: String {
        switch number {
        case 1: String(localized: "Dawn", comment: "World 1 name")
        case 2: String(localized: "Noon", comment: "World 2 name")
        case 3: String(localized: "Dusk", comment: "World 3 name")
        default: String(localized: "Twin Suns", comment: "World 4 name")
        }
    }

    var displaySubtitle: String {
        switch number {
        case 1: String(localized: "One piece, one light")
        case 2: String(localized: "Pieces work together")
        case 3: String(localized: "Turn the sun")
        default: String(localized: "Two walls, two shadows")
        }
    }
}

extension Level {
    /// The level's built-in tip, translated. The English text is the translation key.
    var displayHint: String? {
        guard let hint else { return nil }
        return String(localized: String.LocalizationValue(hint))
    }
}
