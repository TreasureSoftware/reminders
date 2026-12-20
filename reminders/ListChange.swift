import Foundation

struct ListChange {
	enum Kind: String {
		case create, delete, edit, none

		func word(dryRun: Bool) -> String {
			switch self {
			case .none: "unchanged"
			case .create: dryRun ? "would create" : "created"
			case .delete: dryRun ? "would delete" : "deleted"
			case .edit: dryRun ? "would edit" : "edited"
			}
		}
	}

	let kind: Kind
	let dryRun: Bool
	let name: String
	let list: ReminderList?
	let removedReminderCount: Int
	var group: ReminderGroup?
	var template: Template?
}

extension CommandFailure {
	static func confirmationRequired(deleting list: ReminderList, reminderCount: Int, asJSON: Bool) -> CommandFailure {
		let reminders = reminderCount == 1 ? "1 reminder" : "\(reminderCount) reminders"
		return confirmationRequired(
			command: "reminders lists delete \(list.id.uuidString)",
			effect: "lists delete removes the list '\(ListOutput.singleLine(list.name))' and its \(reminders).",
			asJSON: asJSON
		)
	}

	static func confirmationRequired(deleting group: ListGroup, asJSON: Bool) -> CommandFailure {
		let lists = group.lists.count == 1 ? "Its 1 list stays." : "Its \(group.lists.count) lists stay."
		return confirmationRequired(
			command: "reminders groups delete \(group.group.id.uuidString)",
			effect: "groups delete removes the group '\(ListOutput.singleLine(group.group.name))'. \(lists)",
			asJSON: asJSON
		)
	}

	static func confirmationRequired(deleting section: ReminderSection, reminderCount: Int, asJSON: Bool) -> CommandFailure {
		let reminders = reminderCount == 1 ? "1 reminder stays" : "\(reminderCount) reminders stay"
		return confirmationRequired(
			command: "reminders sections delete \(section.id.uuidString)",
			effect: "sections delete removes the section '\(ListOutput.singleLine(section.name))'. Its \(reminders) in the list.",
			asJSON: asJSON
		)
	}

	static func confirmationRequired(deleting tag: Tag, reminderCount: Int, asJSON: Bool) -> CommandFailure {
		let reminders = reminderCount == 1 ? "1 reminder" : "\(reminderCount) reminders"
		return confirmationRequired(
			command: "reminders tags delete \(tag.name)",
			effect: "tags delete removes the tag '\(ListOutput.singleLine(tag.name))' from \(reminders).",
			asJSON: asJSON
		)
	}

	static func confirmationRequired(command: String, effect: String, asJSON: Bool) -> CommandFailure {
		let format = asJSON ? " --json" : ""
		return CommandFailure(
			code: "confirmation-required",
			exitCode: 2,
			message: "\(effect) Nothing was deleted.",
			hint: "Run '\(command) --yes\(format)' to delete, or '\(command) --dry-run\(format)' to see the change."
		)
	}
}
