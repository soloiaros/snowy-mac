import Foundation

/// The time of year as the menu bar panel sees it. Deterministic and local:
/// it only reads the calendar date, never location or network data.
public enum SnowySeason: String, CaseIterable, Sendable {
    case firstFrost, advent, holidays, betweenYears, newYear, deepWinter, thaw, offSeason

    public init(date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.month, .day], from: date)
        switch (parts.month ?? 1, parts.day ?? 1) {
        case (12, 31), (1, 1): self = .newYear
        case (12, 24...26): self = .holidays
        case (12, 27...30): self = .betweenYears
        case (12, _): self = .advent
        case (11, _): self = .firstFrost
        case (1, _), (2, _): self = .deepWinter
        case (3, _): self = .thaw
        default: self = .offSeason
        }
    }

    /// String lights stay up from the first of December until Epiphany.
    public static func lightsAreUp(on date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return parts.month == 12 || (parts.month == 1 && (parts.day ?? 1) <= 6)
    }

    /// Short lines for the snow globe. Each set ends with a practical tip.
    public var greetings: [String] {
        switch self {
        case .firstFrost: ["First frost is in the air.", "Winter is warming up.", "Fresh powder, coming right up."]
        case .advent: ["’Tis the season to be snowy.", "Deck the desktop.", "Cocoa weather, officially."]
        case .holidays: ["Happy holidays from Snowy.", "Merry everything.", "Peace, joy, and fresh powder."]
        case .betweenYears: ["Cozy days between the years.", "Leftovers and light snow."]
        case .newYear: ["Happy New Year!", "Fresh year, fresh snow."]
        case .deepWinter: ["Deep winter. Stay cozy.", "Perfect weather for staying in."]
        case .thaw: ["The last flurries of winter.", "Spring can wait a little."]
        case .offSeason: ["Snow in July? We won’t tell.", "Your own private winter."]
        }
    }

    /// A greeting that stays put for the day; `variation` lets each opening of the panel move on.
    public static func greeting(on date: Date, variation: Int = 0, calendar: Calendar = .current) -> String {
        let lines = SnowySeason(date: date, calendar: calendar).greetings + SnowyTips.all
        let day = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        let index = (day + variation) % lines.count
        return lines[index < 0 ? index + lines.count : index]
    }
}

public enum SnowyTips {
    public static let all = [
        "Brush a snowy edge to sweep it away.",
        "Drag a window to plough its snow.",
    ]
}

public extension WindSettings {
    /// A friendly name for the strength, from Calm to Blizzard.
    var moodName: String {
        switch speedFraction {
        case ..<0.01: "Calm"
        case ..<0.2: "Light air"
        case ..<0.45: "Gentle breeze"
        case ..<0.7: "Brisk wind"
        case ..<0.9: "Strong gusts"
        default: "Blizzard"
        }
    }

    /// Where the arrow points, as a spoken compass word.
    var compassWord: String {
        guard speedFraction >= 0.01 else { return "nowhere" }
        let words = ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]
        return words[Int((headingDegrees + 22.5) / 45) % words.count]
    }

    /// Short line for the panel, such as “Gentle breeze · 32%”.
    var moodLine: String {
        speedFraction < 0.01 ? "Calm" : "\(moodName) · \(Int((speedFraction * 100).rounded()))%"
    }

    /// Full sentence for VoiceOver.
    var spokenDescription: String {
        speedFraction < 0.01 ? "Calm" : "\(moodName), \(Int((speedFraction * 100).rounded())) percent, blowing \(compassWord)"
    }
}
