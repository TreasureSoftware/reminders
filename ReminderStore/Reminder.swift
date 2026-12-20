import Foundation

struct Reminder: Equatable {
	let id: UUID
	let title: String
	let listID: UUID
	let parentID: UUID?
	let isCompleted: Bool
	let created: Date

	var url: String { "x-apple-reminderkit://REMCDReminder/\(id.uuidString)" }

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

enum ReminderReferenceError: Error, Equatable {
	case notFound(String)
	case ambiguous(String, [Reminder])
	case noListOrReminder(String)
	case ambiguousListOrReminder(String, [UUID])
}

enum ShowTarget: Equatable {
	case list(ReminderList)
	case reminder(Reminder)

	static func resolve(_ reference: String, lists: [ReminderList], reminders: [Reminder]) throws -> ShowTarget {
		let matchingLists = ReminderList.matches(of: reference, in: lists)
		let matchingReminders = Reminder.matches(of: reference, in: reminders)
		let targets = matchingLists.map(ShowTarget.list) + matchingReminders.map(ShowTarget.reminder)
		guard let target = targets.first else { throw ReminderReferenceError.noListOrReminder(reference) }
		guard targets.count == 1 else {
			throw ReminderReferenceError.ambiguousListOrReminder(
				reference,
				matchingLists.map(\.id) + matchingReminders.map(\.id)
			)
		}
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
}

struct ReminderPlacement: Equatable {
	let list: ReminderList
	let parent: Reminder?

	static func resolve(
		list listReference: String?,
		parent parentReference: String?,
		defaultListID: UUID?,
		lists: [ReminderList],
		reminders: [Reminder]
	) throws -> ReminderPlacement {
		let named = try listReference.map { try ReminderList.resolve($0, in: lists) }
		guard let parentReference else {
			guard let list = named ?? lists.first(where: { $0.id == defaultListID }) else {
				throw ReminderStoreError(detail: "Reminders gives no default list, so use --list")
			}
			return ReminderPlacement(list: list, parent: nil)
		}
		let parent = try Reminder.resolve(parentReference, in: reminders)
		guard parent.parentID == nil else { throw ReminderPlacementError.parentIsSubtask(parent) }
		guard let list = lists.first(where: { $0.id == parent.listID }) else {
			throw ReminderStoreError(detail: "the list of the parent is not in the lists")
		}
		guard named == nil || named == list else { throw ReminderPlacementError.parentInAnotherList(list) }
		return ReminderPlacement(list: list, parent: parent)
	}
}
