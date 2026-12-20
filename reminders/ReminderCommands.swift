import ArgumentParser
import Foundation

private func emit(_ change: ReminderChange, by output: ReminderOutput, as options: OutputOptions) throws {
	print(options.wantsJSON ? try output.json(change) : try output.text(change))
}

struct Show: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print the reminders of a list, or one reminder."
	)

	@Argument(help: "The name, ID or URL of a list, or the ID or URL of a reminder.") var reference: String
	@Flag(help: "Print the completed reminders of the list also.") var completed = false
	@OptionGroup var output: OutputOptions

	func run() throws {
		try output.reporting {
			let store = try connect()
			let lists = try Lists.read(from: store)
			let reminders = try store.reminders()
			let shown = ReminderOutput(lists: lists, reminders: reminders)
			switch try ShowTarget.resolve(reference, lists: lists, reminders: reminders) {
			case .list(let list):
				let members = Reminder.outline(of: reminders.filter { $0.listID == list.id && (completed || !$0.isCompleted) })
				let text = output.wantsJSON ? try shown.json(members) : try shown.text(members)
				if !text.isEmpty {
					print(text)
				}
			case .reminder(let reminder):
				print(output.wantsJSON ? try shown.json(reminder) : try shown.text([reminder]))
			}
		}
	}
}

struct Add: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Add a reminder. With no --list and no --parent, it goes to the default list."
	)

	@Argument(help: "The title of the reminder.") var title: String
	@Option(help: "The name, ID or URL of the list.") var list: String?
	@Option(help: "The ID or URL of the reminder that gets this subtask.") var parent: String?
	@Flag(help: "Print the change and make no change.") var dryRun = false
	@OptionGroup var output: OutputOptions

	func validate() throws {
		guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
			throw ValidationError("The title of a reminder needs some text.")
		}
	}

	func run() throws {
		try output.reporting {
			let store = try connect()
			let lists = try Lists.read(from: store)
			let reminders = try store.reminders()
			let placement = try ReminderPlacement.resolve(
				list: list,
				parent: parent,
				defaultListID: list == nil && parent == nil ? RemindersAccess.defaultListIdentifier().flatMap(UUID.init) : nil,
				lists: lists,
				reminders: reminders
			)
			if dryRun {
				let change = ReminderChange.planned(title: title, list: placement.list, parent: placement.parent)
				try emit(change, by: ReminderOutput(lists: lists, reminders: reminders), as: output)
				return
			}
			let id = if let parent = placement.parent {
				try store.addSubtask(titled: title, toReminderWithID: parent.id)
			} else {
				try store.addReminder(titled: title, toListWithID: placement.list.id)
			}
			let fresh = try? connect().reminders()
			guard let fresh, let added = fresh.first(where: { $0.id == id }),
				added.title == title, added.listID == placement.list.id, added.parentID == placement.parent?.id
			else {
				throw UnconfirmedChange(detail: "a new read does not show the reminder as it was added")
			}
			try emit(.created(added), by: ReminderOutput(lists: lists, reminders: fresh), as: output)
		}
	}
}

struct DeleteReminders: ParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "delete",
		abstract: "Delete reminders and their subtasks."
	)

	@Argument(help: "The ID or URL of each reminder.") var reminders: [String] = []
	@Flag(help: "Print the change and make no change.") var dryRun = false
	@OptionGroup var output: OutputOptions

	func validate() throws {
		guard !reminders.isEmpty else {
			throw ValidationError("delete needs the ID or the URL of one or more reminders.")
		}
		guard !reminders.contains(where: UsageFailure.isNumberInList) else {
			throw ValidationError("delete needs the ID of the reminder, not its number in a list.")
		}
	}

	func run() throws {
		try output.reporting {
			let store = try connect()
			let lists = try Lists.read(from: store)
			let all = try store.reminders()
			let targets = try reminders.map { try Reminder.resolve($0, in: all) }
			let removed = Reminder.withSubtasks(targets, in: all)
			if !dryRun {
				try store.deleteReminders(withIDs: removed.map(\.id))
				let ids = Set(removed.map(\.id))
				guard let fresh = try? connect().reminders(), !fresh.contains(where: { ids.contains($0.id) }) else {
					throw UnconfirmedChange(detail: "a new read does not show that the reminders are gone")
				}
			}
			try emit(.deleted(removed, dryRun: dryRun), by: ReminderOutput(lists: lists, reminders: all), as: output)
		}
	}
}
