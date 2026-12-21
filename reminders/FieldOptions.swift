import ArgumentParser
import Foundation

struct FieldOptions: ParsableArguments {
	@Option(parsing: .unconditional, help: "The notes.")
	var notes: String?

	@Option(help: "The web address that the reminder holds.")
	var url: String?

	@Option(help: "none, low, medium or high.")
	var priority: String?

	@Flag(help: "Set the flag.")
	var flagged = false

	@Option(help: "YYYY-MM-DD, YYYY-MM-DDTHH:MM, today or tomorrow.")
	var due: String?

	@Option(name: .customLong("repeat"), help: "daily, weekly, monthly or yearly. It needs a due date.")
	var frequency: String?

	@Option(help: "The number of days, weeks, months or years between two repeats.")
	var repeatEvery: Int?

	@Option(parsing: .unconditional, help: "LATITUDE,LONGITUDE of the place of an alert.")
	var location: String?

	@Flag(help: "Alert on arrival at the place.")
	var arriving = false

	@Flag(help: "Alert on departure from the place.")
	var leaving = false

	func edit(now: Date = Date(), calendar: Calendar = .ofTheMac) throws -> ReminderEdit {
		var edit = ReminderEdit()
		if let notes {
			guard !notes.isEmpty else { throw ValidationError("--notes needs some text. edit --no-notes removes the notes.") }
			edit.notes = .set(notes)
		}
		if let url {
			guard let address = URL(string: url), address.scheme != nil, !url.contains(where: \.isWhitespace) else {
				throw ValidationError("--url needs a full address, such as https://example.com.")
			}
			edit.link = .set(address.absoluteString)
		}
		if let priority {
			guard let value = Priority(rawValue: priority) else {
				throw ValidationError("--priority takes none, low, medium or high.")
			}
			edit.priority = value
		}
		if flagged {
			edit.isFlagged = true
		}
		if let due {
			guard let date = DueDate(due, now: now, calendar: calendar) else {
				throw ValidationError("'\(due)' is not a date. Use YYYY-MM-DD, YYYY-MM-DDTHH:MM, today or tomorrow.")
			}
			edit.due = .set(date)
		}
		if let rule = try repeatRule() {
			edit.repeatRule = .set(rule)
		}
		if let alert = try locationAlert() {
			edit.location = .set(alert)
		}
		return edit
	}

	private func repeatRule() throws -> RepeatRule? {
		guard let frequency else {
			guard repeatEvery == nil else { throw ValidationError("--repeat-every needs --repeat.") }
			return nil
		}
		guard let value = RepeatRule.Frequency(rawValue: frequency), value != .hourly else {
			throw ValidationError("--repeat takes daily, weekly, monthly or yearly.")
		}
		let interval = repeatEvery ?? 1
		guard interval >= 1 else { throw ValidationError("--repeat-every needs a number of 1 or more.") }
		return RepeatRule(frequency: value, interval: interval)
	}

	private func locationAlert() throws -> LocationAlert? {
		guard let location else {
			guard !arriving, !leaving else { throw ValidationError("--arriving and --leaving need --location.") }
			return nil
		}
		guard arriving != leaving else { throw ValidationError("--location needs --arriving or --leaving, one of the two.") }
		guard let place = LocationAlert.coordinate(location) else {
			throw ValidationError("--location takes LATITUDE,LONGITUDE, such as 47.4979,19.0402.")
		}
		return LocationAlert(latitude: place.latitude, longitude: place.longitude, proximity: arriving ? .arriving : .leaving)
	}
}
