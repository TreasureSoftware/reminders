import Foundation

struct Reminder: Equatable {
	let id: UUID
	var title: String
	let listID: UUID
	let parentID: UUID?
	var isCompleted: Bool
	let created: Date
	var notes: String? = nil
	var link: String? = nil
	var priority = Priority.none
	var isFlagged = false
	var due: DueDate? = nil
	var repeatRule: RepeatRule? = nil
	var location: LocationAlert? = nil
	var tags: [String] = []
	var attachments: [Attachment] = []

	var url: String { "x-apple-reminderkit://REMCDReminder/\(id.uuidString)" }

	static func draft(titled title: String, in listID: UUID, under parentID: UUID?) -> Reminder {
		Reminder(id: UUID(), title: title, listID: listID, parentID: parentID, isCompleted: false, created: .distantPast)
	}

	func applying(_ edit: ReminderEdit) throws -> Reminder {
		var result = self
		result.title = edit.title ?? title
		result.notes = edit.notes.applied(to: notes)
		result.link = edit.link.applied(to: link)
		result.priority = edit.priority ?? priority
		result.isFlagged = edit.isFlagged ?? isFlagged
		result.due = edit.due.applied(to: due)
		result.repeatRule = edit.repeatRule.applied(to: repeatRule)
		result.location = edit.location.applied(to: location)
		if let location, result.location?.isAtTheSamePlace(as: location) == true {
			result.location = location
		}
		if !edit.addedTags.isEmpty || !edit.removedTags.isEmpty {
			result.tags = Tag.names(tags, removing: edit.removedTags, adding: edit.addedTags)
		}
		result.attachments += edit.images.map { image in
			Attachment(id: nil, name: image.name, size: image.data.count, image: image)
		}
		if result.repeatRule != nil, result.due == nil {
			if case .set = edit.repeatRule {
				throw ReminderEditError.repeatNeedsDueDate
			}
			if edit.due == .clear {
				throw ReminderEditError.dueDateNeededByRepeat
			}
		}
		return result
	}

	func hasTheFields(of other: Reminder) -> Bool {
		title == other.title && notes == other.notes && link == other.link && priority == other.priority
			&& isFlagged == other.isFlagged && due == other.due && repeatRule == other.repeatRule && location == other.location
			&& tags == other.tags && hasTheAttachments(of: other)
	}

	func isCompletedCopy(of original: Reminder) -> Bool {
		isCompleted && repeatRule == nil && listID == original.listID && parentID == original.parentID
			&& title == original.title && notes == original.notes && link == original.link && priority == original.priority
			&& isFlagged == original.isFlagged && due == original.due && location == original.location
			&& tags == original.tags
	}

	private func hasTheAttachments(of other: Reminder) -> Bool {
		let kept = Set(other.attachments.compactMap(\.id))
		let added = attachments.filter { !($0.id.map(kept.contains) ?? false) }
		let wanted = other.attachments.filter { $0.id == nil }
		return kept.isSubset(of: attachments.compactMap(\.id)) && added.map(\.size).sorted() == wanted.map(\.size).sorted()
	}

	static func outline(of reminders: [Reminder]) -> [Reminder] {
		let ordered = reminders.sorted { ($0.created, $0.id.uuidString) < ($1.created, $1.id.uuidString) }
		let shown = Set(ordered.map(\.id))
		let subtasks = Dictionary(grouping: ordered.filter { $0.parentID.map(shown.contains) ?? false }, by: \.parentID)
		func withDescendants(_ reminder: Reminder) -> [Reminder] {
			[reminder] + (subtasks[reminder.id] ?? []).flatMap(withDescendants)
		}
		return ordered
			.filter { !($0.parentID.map(shown.contains) ?? false) }
			.flatMap(withDescendants)
	}

	static func withSubtasks(_ targets: [Reminder], in reminders: [Reminder]) -> [Reminder] {
		var chosen = Set(targets.map(\.id))
		return outline(of: reminders).filter { reminder in
			if chosen.contains(reminder.id) {
				return true
			}
			guard let parentID = reminder.parentID, chosen.contains(parentID) else { return false }
			chosen.insert(reminder.id)
			return true
		}
	}
}

struct Completion: Equatable {
	let reminders: [Reminder]
	let copies: Set<UUID>

	init?(of targets: [Reminder], to completed: Bool, before: [Reminder], after: [Reminder]) {
		let known = Set(before.map(\.id))
		var added = after.filter { !known.contains($0.id) && $0.isCompleted }
		var reminders: [Reminder] = []
		var copies: Set<UUID> = []
		for target in targets {
			guard let now = after.first(where: { $0.id == target.id }) else { return nil }
			reminders.append(now)
			if completed, !target.isCompleted, target.repeatRule != nil, !now.isCompleted {
				let index = added.firstIndex { $0.isCompletedCopy(of: target) }
				guard now.due != target.due, let index else { return nil }
				let copy = added.remove(at: index)
				reminders.append(copy)
				copies.insert(copy.id)
			} else if now.isCompleted != completed {
				return nil
			}
		}
		self.reminders = reminders
		self.copies = copies
	}
}

enum ReminderReferenceError: Error, Equatable {
	case notFound(String)
	case ambiguous(String, [Reminder])
	case noListOrReminder(String)
	case ambiguousListOrReminder(String, [UUID])
	case ambiguousWithBuiltIn(String, BuiltInList, [UUID])
}

enum ShowTarget: Equatable {
	case list(ReminderList)
	case reminder(Reminder)
	case smartList(SmartList)
	case builtIn(BuiltInList)

	static func resolve(
		_ reference: String,
		lists: [ReminderList],
		smartLists: [SmartList] = [],
		reminders: [Reminder]
	) throws -> ShowTarget {
		let matchingLists = ReminderList.matches(of: reference, in: lists)
		let matchingSmartLists = SmartList.matches(of: reference, in: smartLists)
		let matchingReminders = Reminder.matches(of: reference, in: reminders)
		let targets = matchingLists.map(ShowTarget.list) + matchingSmartLists.map(ShowTarget.smartList)
			+ matchingReminders.map(ShowTarget.reminder)
		let ids = matchingLists.map(\.id) + matchingSmartLists.map(\.id) + matchingReminders.map(\.id)
		if let builtIn = BuiltInList(rawValue: reference) {
			guard ids.isEmpty else { throw ReminderReferenceError.ambiguousWithBuiltIn(reference, builtIn, ids) }
			return .builtIn(builtIn)
		}
		if let builtIn = BuiltInList.at(reference) {
			return .builtIn(builtIn)
		}
		guard let target = targets.first else { throw ReminderReferenceError.noListOrReminder(reference) }
		guard targets.count == 1 else { throw ReminderReferenceError.ambiguousListOrReminder(reference, ids) }
		return target
	}
}

extension Reminder {
	static func matches(of reference: String, in reminders: [Reminder]) -> [Reminder] {
		let parsed = ObjectReference(reference, urlKind: "REMCDReminder")
		if parsed.isURL {
			let id = parsed.id()
			return reminders.filter { $0.id == id }
		}
		return reminders.filter { parsed.isPrefix(of: $0.id) }
	}

	static func resolve(_ reference: String, in reminders: [Reminder]) throws -> Reminder {
		let matches = matches(of: reference, in: reminders)
		guard let match = matches.first else { throw ReminderReferenceError.notFound(reference) }
		guard matches.count == 1 else { throw ReminderReferenceError.ambiguous(reference, matches) }
		return match
	}
}

enum ReminderPlacementError: Error, Equatable {
	case parentIsSubtask(Reminder)
	case parentInAnotherList(ReminderList)
	case sectionInAnotherList(ReminderList)
	case parentIsItself
	case parentHasSubtasks(Reminder)
}

struct ReminderPlacement: Equatable {
	let list: ReminderList
	let parent: Reminder?
	var section: ReminderSection?

	static func resolve(
		list listReference: String?,
		section sectionReference: String? = nil,
		parent parentReference: String?,
		defaultListID: UUID?,
		lists: [ReminderList],
		reminders: [Reminder],
		sections: [ReminderSection] = []
	) throws -> ReminderPlacement {
		let named = try listReference.map { try ReminderList.resolve($0, in: lists) }
		if let parentReference {
			return try under(parentReference, named: named, lists: lists, reminders: reminders)
		}
		let section = try sectionReference.map {
			try ReminderSection.resolve($0, in: named, sections: sections, lists: lists)
		}
		let sectionList = lists.first { $0.id == section?.listID }
		guard let list = named ?? sectionList ?? lists.first(where: { $0.id == defaultListID }) else {
			throw ReminderStoreError(detail: "Reminders gives no default list, so use --list")
		}
		return ReminderPlacement(list: list, parent: nil, section: section)
	}

	private static func under(
		_ parentReference: String,
		named: ReminderList?,
		lists: [ReminderList],
		reminders: [Reminder]
	) throws -> ReminderPlacement {
		let parent = try Reminder.resolve(parentReference, in: reminders)
		guard parent.parentID == nil else { throw ReminderPlacementError.parentIsSubtask(parent) }
		guard let list = lists.first(where: { $0.id == parent.listID }) else {
			throw ReminderStoreError(detail: "the list of the parent is not in the lists")
		}
		guard named == nil || named == list else { throw ReminderPlacementError.parentInAnotherList(list) }
		return ReminderPlacement(list: list, parent: parent, section: nil)
	}

	static func resolve(
		moving reminder: Reminder,
		from current: ReminderSection?,
		list listReference: String?,
		section sectionReference: String?,
		parent parentReference: String?,
		lists: [ReminderList],
		reminders: [Reminder],
		sections: [ReminderSection]
	) throws -> ReminderPlacement {
		let named = try listReference.map { try ReminderList.resolve($0, in: lists) }
		if let parentReference {
			let placement = try under(parentReference, named: named, lists: lists, reminders: reminders)
			guard placement.parent?.id != reminder.id else { throw ReminderPlacementError.parentIsItself }
			guard !reminders.contains(where: { $0.parentID == reminder.id }) else {
				throw ReminderPlacementError.parentHasSubtasks(reminder)
			}
			return placement
		}
		guard let own = lists.first(where: { $0.id == reminder.listID }) else {
			throw ReminderStoreError(detail: "the list of the reminder is not in the lists")
		}
		if let sectionReference {
			let section = try ReminderSection.resolve(sectionReference, in: named ?? own, sections: sections, lists: lists)
			return ReminderPlacement(list: named ?? own, parent: nil, section: section)
		}
		let list = named ?? own
		return ReminderPlacement(list: list, parent: nil, section: list.id == own.id ? current : nil)
	}

	func holds(_ reminder: Reminder, in current: ReminderSection?) -> Bool {
		list.id == reminder.listID && parent?.id == reminder.parentID && (parent != nil || section?.id == current?.id)
	}
}

struct ListSectionLayout: Equatable {
	struct Part: Equatable {
		let section: ReminderSection?
		let reminders: [Reminder]
	}

	static func parts(of reminders: [Reminder], sections: [ReminderSection], sectionIDs: [UUID: UUID]) -> [Part] {
		let ordered = Reminder.outline(of: reminders)
		let inherited = self.sectionIDs(inheritedBy: ordered, from: sectionIDs)
		let known = Set(sections.map(\.id))
		let loose = Part(section: nil, reminders: ordered.filter { !(inherited[$0.id].map(known.contains) ?? false) })
		return [loose] + sections.map { section in
			Part(section: section, reminders: ordered.filter { inherited[$0.id] == section.id })
		}
	}

	static func sectionIDs(inheritedBy reminders: [Reminder], from sectionIDs: [UUID: UUID]) -> [UUID: UUID] {
		let parents = Dictionary(reminders.map { ($0.id, $0.parentID) }, uniquingKeysWith: { first, _ in first })
		var inherited: [UUID: UUID] = [:]
		for reminder in reminders {
			var top = reminder.id
			while let parent = parents[top] ?? nil, parents.keys.contains(parent) {
				top = parent
			}
			inherited[reminder.id] = sectionIDs[top]
		}
		return inherited
	}
}
