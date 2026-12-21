import Foundation

extension Calendar {
	static var ofTheMac: Calendar {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = .current
		return calendar
	}
}

struct DueDate: Equatable {
	struct Time: Equatable {
		let hour: Int
		let minute: Int
	}

	let year: Int
	let month: Int
	let day: Int
	var time: Time?

	init(year: Int, month: Int, day: Int, time: Time? = nil) {
		self.year = year
		self.month = month
		self.day = day
		self.time = time
	}

	init?(_ text: String, now: Date, calendar: Calendar) {
		if let offset = ["today": 0, "tomorrow": 1][text] {
			guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { return nil }
			self.init(calendar.dateComponents([.year, .month, .day], from: date), calendar: calendar)
			return
		}
		let form = /([0-9]{4})-([0-9]{2})-([0-9]{2})(T([0-9]{2}):([0-9]{2}))?/
		guard let match = text.wholeMatch(of: form), let year = Int(match.1), let month = Int(match.2), let day = Int(match.3) else {
			return nil
		}
		let time = match.5.flatMap { hour in
			match.6.flatMap { minute in Int(hour).flatMap { hour in Int(minute).map { Time(hour: hour, minute: $0) } } }
		}
		self.init(year: year, month: month, day: day, time: time)
		guard components(in: calendar).isValidDate(in: calendar) else { return nil }
	}

	init?(_ components: DateComponents, calendar: Calendar) {
		guard let year = components.year, let month = components.month, let day = components.day else { return nil }
		guard let hour = components.hour else {
			self.init(year: year, month: month, day: day)
			return
		}
		let time = Time(hour: hour, minute: components.minute ?? 0)
		guard let zone = components.timeZone, zone != calendar.timeZone else {
			self.init(year: year, month: month, day: day, time: time)
			return
		}
		var source = calendar
		source.timeZone = zone
		let stored = DateComponents(year: year, month: month, day: day, hour: time.hour, minute: time.minute)
		guard let date = source.date(from: stored) else { return nil }
		let local = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
		guard let year = local.year, let month = local.month, let day = local.day, let hour = local.hour, let minute = local.minute
		else { return nil }
		self.init(year: year, month: month, day: day, time: Time(hour: hour, minute: minute))
	}

	var text: String {
		let date = String(format: "%04d-%02d-%02d", year, month, day)
		return time.map { date + String(format: "T%02d:%02d", $0.hour, $0.minute) } ?? date
	}

	func components(in calendar: Calendar) -> DateComponents {
		DateComponents(
			timeZone: time == nil ? nil : calendar.timeZone,
			year: year,
			month: month,
			day: day,
			hour: time?.hour,
			minute: time?.minute
		)
	}
}

enum Priority: String, CaseIterable, Encodable {
	case none, low, medium, high

	init(number: Int) {
		switch number {
		case 1 ... 4: self = .high
		case 5: self = .medium
		case 6 ... 9: self = .low
		default: self = .none
		}
	}

	var number: Int {
		switch self {
		case .none: 0
		case .low: 9
		case .medium: 5
		case .high: 1
		}
	}
}

struct RepeatRule: Equatable, Encodable {
	enum Frequency: String, CaseIterable, Encodable {
		case daily, weekly, monthly, yearly, hourly
	}

	private enum CodingKeys: String, CodingKey {
		case frequency, interval
		case isCustom = "custom"
	}

	let frequency: Frequency
	let interval: Int
	var isCustom = false
}

struct LocationAlert: Equatable, Encodable {
	enum Proximity: String, Encodable {
		case arriving, leaving
	}

	static let defaultRadius = 100.0

	let latitude: Double
	let longitude: Double
	let proximity: Proximity
	var radius = defaultRadius
	var title: String

	init(latitude: Double, longitude: Double, proximity: Proximity, radius: Double = defaultRadius, title: String? = nil) {
		self.latitude = latitude
		self.longitude = longitude
		self.proximity = proximity
		self.radius = radius
		self.title = title ?? "\(latitude),\(longitude)"
	}

	static func coordinate(_ text: String) -> (latitude: Double, longitude: Double)? {
		let parts = text.split(separator: ",", omittingEmptySubsequences: false).map { Double($0) }
		guard parts.count == 2, let latitude = parts[0], let longitude = parts[1],
			(-90 ... 90).contains(latitude), (-180 ... 180).contains(longitude)
		else { return nil }
		return (latitude, longitude)
	}

	func isAtTheSamePlace(as other: LocationAlert) -> Bool {
		latitude == other.latitude && longitude == other.longitude && proximity == other.proximity
	}
}

enum FieldChange<Value: Equatable>: Equatable {
	case keep
	case set(Value)
	case clear

	func applied(to value: Value?) -> Value? {
		switch self {
		case .keep: value
		case .set(let new): new
		case .clear: nil
		}
	}
}

struct ReminderEdit: Equatable {
	var title: String?
	var notes = FieldChange<String>.keep
	var link = FieldChange<String>.keep
	var priority: Priority?
	var isFlagged: Bool?
	var due = FieldChange<DueDate>.keep
	var repeatRule = FieldChange<RepeatRule>.keep
	var location = FieldChange<LocationAlert>.keep
	var addedTags: [String] = []
	var removedTags: [String] = []
	var images: [ImageFile] = []
}

enum ReminderEditError: Error, Equatable {
	case repeatNeedsDueDate
	case dueDateNeededByRepeat
}

enum ReminderCompletionError: Error, Equatable {
	case repeatingWithAttachment(Reminder)
}
