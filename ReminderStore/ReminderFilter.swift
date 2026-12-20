import Foundation

enum DueFilter: Equatable {
	case today
	case on(DueDate)

	init?(_ text: String, now: Date, calendar: Calendar) {
		if text == "today" {
			self = .today
		} else if let date = DueDate(text, now: now, calendar: calendar) {
			self = .on(date)
		} else {
			return nil
		}
	}

	func matches(_ due: DueDate?, today: DueDate) -> Bool {
		guard let due else { return false }
		switch self {
		case .today:
			return due.day(isSameAs: today)
		case .on(let wanted):
			return wanted.time == nil ? due.day(isSameAs: wanted) : due == wanted
		}
	}
}

private extension DueDate {
	func day(isSameAs other: DueDate) -> Bool {
		(year, month, day) == (other.year, other.month, other.day)
	}

	func isNotAfter(_ other: DueDate) -> Bool {
		(year, month, day) <= (other.year, other.month, other.day)
	}
}

struct ReminderFilter: Equatable {
	var tags: [String] = []
	var isFlagged = false
	var due: DueFilter?
	var listIDs: [UUID] = []

	func matches(_ reminder: Reminder, today: DueDate) -> Bool {
		reminder.carries(tags) && (!isFlagged || reminder.isFlagged) && (due?.matches(reminder.due, today: today) ?? true)
			&& (listIDs.isEmpty || listIDs.contains(reminder.listID))
	}
}

enum BuiltInList: String, CaseIterable {
	case today, scheduled, flagged, all, completed

	var url: String { "x-apple-reminderkit://\(self == .all ? "allreminders" : rawValue)/contents" }

	static func at(_ url: String) -> BuiltInList? {
		allCases.first { $0.url == url.lowercased() }
	}

	func holds(_ reminder: Reminder, today: DueDate, completed: Bool) -> Bool {
		guard self != .completed else { return reminder.isCompleted }
		guard completed || !reminder.isCompleted else { return false }
		return switch self {
		case .today: reminder.due?.isNotAfter(today) ?? false
		case .scheduled: reminder.due != nil
		case .flagged: reminder.isFlagged
		case .all, .completed: true
		}
	}
}
