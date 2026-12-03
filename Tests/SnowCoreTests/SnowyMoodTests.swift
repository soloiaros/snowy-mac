import Foundation
import SnowCore
import XCTest

final class SnowyMoodTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func testSeasonsFollowTheCalendar() {
        XCTAssertEqual(SnowySeason(date: date(11, 15), calendar: calendar), .firstFrost)
        XCTAssertEqual(SnowySeason(date: date(12, 3), calendar: calendar), .advent)
        XCTAssertEqual(SnowySeason(date: date(12, 24), calendar: calendar), .holidays)
        XCTAssertEqual(SnowySeason(date: date(12, 26), calendar: calendar), .holidays)
        XCTAssertEqual(SnowySeason(date: date(12, 28), calendar: calendar), .betweenYears)
        XCTAssertEqual(SnowySeason(date: date(12, 31), calendar: calendar), .newYear)
        XCTAssertEqual(SnowySeason(date: date(1, 1), calendar: calendar), .newYear)
        XCTAssertEqual(SnowySeason(date: date(1, 2), calendar: calendar), .deepWinter)
        XCTAssertEqual(SnowySeason(date: date(2, 29, year: 2028), calendar: calendar), .deepWinter)
        XCTAssertEqual(SnowySeason(date: date(3, 10), calendar: calendar), .thaw)
        XCTAssertEqual(SnowySeason(date: date(7, 4), calendar: calendar), .offSeason)
    }

    func testLightsHangFromDecemberToEpiphany() {
        XCTAssertFalse(SnowySeason.lightsAreUp(on: date(11, 30), calendar: calendar))
        XCTAssertTrue(SnowySeason.lightsAreUp(on: date(12, 1), calendar: calendar))
        XCTAssertTrue(SnowySeason.lightsAreUp(on: date(1, 6), calendar: calendar))
        XCTAssertFalse(SnowySeason.lightsAreUp(on: date(1, 7), calendar: calendar))
        XCTAssertFalse(SnowySeason.lightsAreUp(on: date(8, 1), calendar: calendar))
    }

    func testGreetingIsStableForADayAndRotatesWithVariation() {
        let day = date(12, 3)
        let first = SnowySeason.greeting(on: day, calendar: calendar)
        XCTAssertEqual(first, SnowySeason.greeting(on: day, calendar: calendar))
        let pool = Set(SnowySeason.advent.greetings + SnowyTips.all)
        let rotated = (0..<pool.count).map { SnowySeason.greeting(on: day, variation: $0, calendar: calendar) }
        XCTAssertEqual(Set(rotated), pool)
        XCTAssertTrue(pool.contains(SnowySeason.greeting(on: day, variation: -7, calendar: calendar)))
    }

    func testEverySeasonHasShortGreetings() {
        for season in SnowySeason.allCases {
            XCTAssertFalse(season.greetings.isEmpty)
            for line in season.greetings + SnowyTips.all {
                XCTAssertLessThanOrEqual(line.count, 36, "\(line) is too long for the snow globe")
            }
        }
    }

    func testWindMoodNamesStrengthAndDirection() {
        XCTAssertEqual(WindSettings().moodName, "Calm")
        XCTAssertEqual(WindSettings().moodLine, "Calm")
        XCTAssertEqual(WindSettings().spokenDescription, "Calm")
        XCTAssertEqual(WindSettings(headingDegrees: 90, speedFraction: 0.1).moodName, "Light air")
        XCTAssertEqual(WindSettings(headingDegrees: 90, speedFraction: 0.32).moodLine, "Gentle breeze · 32%")
        XCTAssertEqual(WindSettings(headingDegrees: 90, speedFraction: 0.5).moodName, "Brisk wind")
        XCTAssertEqual(WindSettings(headingDegrees: 90, speedFraction: 0.8).moodName, "Strong gusts")
        XCTAssertEqual(WindSettings(headingDegrees: 90, speedFraction: 1).moodName, "Blizzard")
        XCTAssertEqual(WindSettings(headingDegrees: 90, speedFraction: 0.5).compassWord, "east")
        XCTAssertEqual(WindSettings(headingDegrees: 225, speedFraction: 0.5).compassWord, "southwest")
        XCTAssertEqual(WindSettings(headingDegrees: 350, speedFraction: 0.5).compassWord, "north")
        XCTAssertEqual(WindSettings(headingDegrees: 45, speedFraction: 0.6).spokenDescription,
                       "Brisk wind, 60 percent, blowing northeast")
    }
}
