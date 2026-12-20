import Foundation

extension ReminderStore {
	enum FieldMethods {
		static let notes = PrivateMethod(className: "REMReminderStorage", name: "notesAsString", result: .object)
		static let priority = PrivateMethod(className: "REMReminderStorage", name: "priority", result: .integer)
		static let flagged = PrivateMethod(className: "REMReminderStorage", name: "flagged", result: .integer)
		static let due = PrivateMethod(className: "REMReminderStorage", name: "dueDateComponents", result: .object)
		static let allDay = PrivateMethod(className: "REMReminderStorage", name: "allDay", result: .boolean)
		static let rules = PrivateMethod(className: "REMReminderStorage", name: "recurrenceRules", result: .object)
		static let alarms = PrivateMethod(className: "REMReminderStorage", name: "alarms", result: .object)
		static let attachments = PrivateMethod(className: "REMReminder", name: "attachmentContext", result: .object)
		static let links = PrivateMethod(className: "REMReminderAttachmentContext", name: "urlAttachments", result: .object)
		static let linkURL = PrivateMethod(className: "REMURLAttachment", name: "url", result: .object)
		static let frequency = PrivateMethod(className: "REMRecurrenceRule", name: "frequency", result: .integer)
		static let interval = PrivateMethod(className: "REMRecurrenceRule", name: "interval", result: .integer)
		static let ruleEnd = PrivateMethod(className: "REMRecurrenceRule", name: "recurrenceEnd", result: .object)
		static let ruleDetails = ["daysOfTheWeek", "daysOfTheMonth", "monthsOfTheYear", "weeksOfTheYear", "daysOfTheYear", "setPositions"]
			.map { PrivateMethod(className: "REMRecurrenceRule", name: $0, result: .object) }
		static let trigger = PrivateMethod(className: "REMAlarm", name: "trigger", result: .object)
		static let triggerDate = PrivateMethod(className: "REMAlarmDateTrigger", name: "dateComponents", result: .object)
		static let triggerPlace = PrivateMethod(className: "REMAlarmLocationTrigger", name: "structuredLocation", result: .object)
		static let proximity = PrivateMethod(className: "REMAlarmLocationTrigger", name: "proximity", result: .integer)
		static let placeTitle = PrivateMethod(className: "REMStructuredLocation", name: "title", result: .object)
		static let latitude = PrivateMethod(className: "REMStructuredLocation", name: "latitude", result: .double)
		static let longitude = PrivateMethod(className: "REMStructuredLocation", name: "longitude", result: .double)
		static let radius = PrivateMethod(className: "REMStructuredLocation", name: "radius", result: .double)

		static let setTitle = PrivateMethod(className: "REMReminderChangeItem", name: "setTitleAsString:", result: .nothing)
		static let setNotes = PrivateMethod(className: "REMReminderChangeItem", name: "setNotesAsString:", result: .nothing)
		static let setCompleted = PrivateMethod(className: "REMReminderChangeItem", name: "setCompleted:", result: .nothing)
		static let setPriority = PrivateMethod(className: "REMReminderStorage", name: "setPriority:", result: .nothing)
		static let flaggedChange = PrivateMethod(className: "REMReminderChangeItem", name: "flaggedContext", result: .object)
		static let setFlagged = PrivateMethod(className: "REMReminderFlaggedContextChangeItem", name: "setFlagged:", result: .nothing)
		static let setDue = PrivateMethod(className: "REMReminderChangeItem", name: "setDueDateComponents:", result: .nothing)
		static let setDueWithAlarm = PrivateMethod(
			className: "REMReminderChangeItem",
			name: "setDueDateComponentsWithAlarmsIfNeeded:",
			result: .nothing
		)
		static let removeRules = PrivateMethod(className: "REMReminderChangeItem", name: "removeAllRecurrenceRules", result: .nothing)
		static let addRule = PrivateMethod(
			className: "REMReminderChangeItem",
			name: "addRecurrenceRuleWithFrequency:interval:end:",
			result: .object
		)
		static let attachmentChange = PrivateMethod(className: "REMReminderChangeItem", name: "attachmentContext", result: .object)
		static let setLink = PrivateMethod(
			className: "REMReminderAttachmentContextChangeItem",
			name: "setURLAttachmentWithURL:",
			result: .object
		)
		static let removeLinks = PrivateMethod(
			className: "REMReminderAttachmentContextChangeItem",
			name: "removeURLAttachments",
			result: .nothing
		)
		static let addAlarm = PrivateMethod(className: "REMReminderChangeItem", name: "addAlarmWithTrigger:", result: .object)
		static let removeAlarm = PrivateMethod(className: "REMReminderChangeItem", name: "removeAlarm:", result: .nothing)
		static let newPlace = PrivateMethod(className: "REMStructuredLocation", name: "initWithTitle:", result: .object)
		static let setLatitude = PrivateMethod(className: "REMStructuredLocation", name: "setLatitude:", result: .nothing)
		static let setLongitude = PrivateMethod(className: "REMStructuredLocation", name: "setLongitude:", result: .nothing)
		static let setRadius = PrivateMethod(className: "REMStructuredLocation", name: "setRadius:", result: .nothing)
		static let newPlaceTrigger = PrivateMethod(
			className: "REMAlarmLocationTrigger",
			name: "initWithStructuredLocation:proximity:",
			result: .object
		)

		static let all = [
			notes, priority, flagged, due, allDay, rules, alarms, attachments, links, linkURL, frequency, interval, ruleEnd,
			trigger, triggerDate, triggerPlace, proximity, placeTitle, latitude, longitude, radius, setTitle, setNotes,
			setCompleted, setPriority, flaggedChange, setFlagged, setDue, setDueWithAlarm, removeRules, addRule,
			attachmentChange, setLink, removeLinks, addAlarm, removeAlarm, newPlace, setLatitude, setLongitude, setRadius,
			newPlaceTrigger,
		] + ruleDetails
	}

	private static var proximities: [Int: LocationAlert.Proximity] { [1: .arriving, 2: .leaving] }

	func addFields(of object: NSObject, storedIn stored: NSObject, to reminder: inout Reminder) throws {
		reminder.notes = try (FieldMethods.notes.object(from: stored) as? String).flatMap { $0.isEmpty ? nil : $0 }
		reminder.priority = Priority(number: try FieldMethods.priority.integer(from: stored))
		reminder.isFlagged = try FieldMethods.flagged.integer(from: stored) != 0
		reminder.due = try due(storedIn: stored)
		reminder.link = try link(of: object)
		reminder.repeatRule = try repeatRule(storedIn: stored)
		reminder.location = try alarms(storedIn: stored).lazy.compactMap { try location(of: $0.trigger) }.first
		reminder.tags = try tagNames(of: object)
		reminder.attachments = try attachments(of: object)
	}

	func write(
		_ wanted: Reminder,
		replacing current: Reminder,
		object: NSObject?,
		stored: NSObject?,
		on change: NSObject
	) throws {
		if wanted.tags != current.tags {
			try write(tags: wanted.tags, replacing: current.tags, of: object, on: change)
		}
		if wanted.title != current.title {
			try FieldMethods.setTitle.send(to: change, passing: wanted.title as NSString)
		}
		if wanted.notes != current.notes {
			try FieldMethods.setNotes.send(to: change, passing: wanted.notes as NSString?)
		}
		if wanted.priority != current.priority {
			try FieldMethods.setPriority.send(forwardedBy: change, integer: wanted.priority.number)
		}
		if wanted.isFlagged != current.isFlagged {
			let context = try storage(of: change, by: FieldMethods.flaggedChange)
			try FieldMethods.setFlagged.send(to: context, integer: wanted.isFlagged ? 1 : 0)
		}
		if wanted.link != current.link {
			try write(link: wanted.link, on: change)
		}
		if wanted.attachments != current.attachments {
			try write(attachments: wanted.attachments, replacing: current.attachments, of: object, on: change)
		}
		if wanted.due != current.due {
			try write(due: wanted.due, replacing: current.due, stored: stored, on: change)
		}
		if wanted.repeatRule != current.repeatRule {
			try write(repeatRule: wanted.repeatRule, on: change)
		}
		if wanted.location != current.location {
			try write(location: wanted.location, stored: stored, on: change)
		}
	}

	private func due(storedIn stored: NSObject) throws -> DueDate? {
		guard let components = try FieldMethods.due.object(from: stored) as? NSDateComponents,
			var due = DueDate(components as DateComponents, calendar: .ofTheMac)
		else { return nil }
		if try FieldMethods.allDay.boolean(from: stored) {
			due.time = nil
		}
		return due
	}

	private func link(of object: NSObject) throws -> String? {
		guard let context = try FieldMethods.attachments.object(from: object),
			let links = try FieldMethods.links.object(from: context),
			let first = try objects(in: links).first
		else { return nil }
		return (try FieldMethods.linkURL.object(from: first) as? NSURL)?.absoluteString
	}

	private func repeatRule(storedIn stored: NSObject) throws -> RepeatRule? {
		guard let collection = try FieldMethods.rules.object(from: stored) else { return nil }
		let rules = try objects(in: collection)
		guard let rule = rules.first else { return nil }
		let number = try FieldMethods.frequency.integer(from: rule)
		let frequencies = RepeatRule.Frequency.allCases
		guard frequencies.indices.contains(number) else { return nil }
		let hasDetails = try FieldMethods.ruleDetails.contains { method in
			try method.object(from: rule).map { try !objects(in: $0).isEmpty } ?? false
		}
		return RepeatRule(
			frequency: frequencies[number],
			interval: try FieldMethods.interval.integer(from: rule),
			isCustom: try rules.count > 1 || hasDetails || FieldMethods.ruleEnd.object(from: rule) != nil
		)
	}

	private func alarms(storedIn stored: NSObject) throws -> [(object: NSObject, trigger: NSObject)] {
		guard let collection = try FieldMethods.alarms.object(from: stored) else { return [] }
		return try objects(in: collection).compactMap { alarm in
			try FieldMethods.trigger.object(from: alarm).map { (alarm, $0) }
		}
	}

	private func isTrigger(_ trigger: NSObject, of method: PrivateMethod) -> Bool {
		NSClassFromString(method.className).map { trigger.isKind(of: $0) } ?? false
	}

	private func location(of trigger: NSObject) throws -> LocationAlert? {
		guard isTrigger(trigger, of: FieldMethods.triggerPlace),
			let place = try FieldMethods.triggerPlace.object(from: trigger),
			let proximity = Self.proximities[try FieldMethods.proximity.integer(from: trigger)]
		else { return nil }
		return LocationAlert(
			latitude: try FieldMethods.latitude.double(from: place),
			longitude: try FieldMethods.longitude.double(from: place),
			proximity: proximity,
			radius: try FieldMethods.radius.double(from: place),
			title: try FieldMethods.placeTitle.object(from: place) as? String ?? ""
		)
	}

	private func write(link: String?, on change: NSObject) throws {
		let context = try storage(of: change, by: FieldMethods.attachmentChange)
		try FieldMethods.removeLinks.send(to: context)
		if let link {
			guard let url = NSURL(string: link) else {
				throw ReminderStoreError(detail: "the web address has an unknown form, so nothing was changed")
			}
			_ = try FieldMethods.setLink.object(from: context, passing: url)
		}
	}

	private func write(due: DueDate?, replacing old: DueDate?, stored: NSObject?, on change: NSObject) throws {
		for alarm in try stored.map(alarms) ?? [] where isTrigger(alarm.trigger, of: FieldMethods.triggerDate) {
			let components = try FieldMethods.triggerDate.object(from: alarm.trigger) as? NSDateComponents
			if let old, components.flatMap({ DueDate($0 as DateComponents, calendar: .ofTheMac) }) == old {
				try FieldMethods.removeAlarm.send(to: change, passing: alarm.object)
			}
		}
		guard let due else {
			try FieldMethods.setDue.send(to: change, passing: nil)
			return
		}
		try FieldMethods.setDueWithAlarm.send(to: change, passing: due.components(in: .ofTheMac) as NSDateComponents)
	}

	private func write(repeatRule: RepeatRule?, on change: NSObject) throws {
		try FieldMethods.removeRules.send(to: change)
		if let repeatRule, let number = RepeatRule.Frequency.allCases.firstIndex(of: repeatRule.frequency) {
			_ = try FieldMethods.addRule.object(from: change, integers: number, repeatRule.interval, passing: nil)
		}
	}

	private func write(location: LocationAlert?, stored: NSObject?, on change: NSObject) throws {
		for alarm in try stored.map(alarms) ?? [] where isTrigger(alarm.trigger, of: FieldMethods.triggerPlace) {
			try FieldMethods.removeAlarm.send(to: change, passing: alarm.object)
		}
		guard let location else { return }
		let place = try FieldMethods.newPlace.newInstance(passing: location.title as NSString)
		try FieldMethods.setLatitude.send(to: place, number: location.latitude)
		try FieldMethods.setLongitude.send(to: place, number: location.longitude)
		try FieldMethods.setRadius.send(to: place, number: location.radius)
		guard let proximity = Self.proximities.first(where: { $0.value == location.proximity })?.key else { return }
		let trigger = try FieldMethods.newPlaceTrigger.newInstance(passing: place, integer: proximity)
		_ = try FieldMethods.addAlarm.object(from: change, passing: trigger)
	}
}
