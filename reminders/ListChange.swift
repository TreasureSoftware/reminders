import Foundation

struct ListChange {
	enum Kind: String {
		case create, delete, none
	}

	let kind: Kind
	let dryRun: Bool
	let name: String
	let list: ReminderList?
	let removedReminderCount: Int
}

extension CommandFailure {
	static func confirmationRequired(deleting list: ReminderList, reminderCount: Int, asJSON: Bool) -> CommandFailure {
		let command = "reminders lists delete \(list.id.uuidString)"
		let format = asJSON ? " --json" : ""
		let reminders = reminderCount == 1 ? "1 reminder" : "\(reminderCount) reminders"
		return CommandFailure(
			code: "confirmation-required",
			exitCode: 2,
			message: "lists delete removes the list '\(ListOutput.singleLine(list.name))' and its \(reminders). Nothing was deleted.",
			hint: "Run '\(command) --yes\(format)' to delete, or '\(command) --dry-run\(format)' to see the change."
		)
	}
}
