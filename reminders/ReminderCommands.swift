import ArgumentParser
import Foundation

private func emit(_ change: ReminderChange, by output: ReminderOutput, as options: OutputOptions) throws {
	print(options.wantsJSON ? try output.json(change) : try output.text(change))
}

private func reminderOutput(
	showing shown: [Reminder],
	of reminders: [Reminder],
	in lists: [ReminderList],
	from store: ReminderStore
) throws -> ReminderOutput {
	let sections = try store.sections()
	return ReminderOutput(
		lists: lists,
		reminders: reminders,
		sections: sections,
		sectionIDs: try store.sectionIDs(of: shown, in: sections)
	)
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
			switch try ShowTarget.resolve(reference, lists: lists, reminders: reminders) {
			case .list(let list):
				let members = reminders.filter { $0.listID == list.id && (completed || !$0.isCompleted) }
				let shown = try reminderOutput(showing: members, of: reminders, in: lists, from: store)
				let parts = ListSectionLayout.parts(
					of: members,
					sections: shown.sections.filter { $0.listID == list.id },
					sectionIDs: shown.sectionIDs
				)
				let text = output.wantsJSON ? try shown.json(parts) : try shown.text(parts)
				if !text.isEmpty {
					print(text)
				}
			case .reminder(let reminder):
				let shown = try reminderOutput(showing: [reminder], of: reminders, in: lists, from: store)
				print(output.wantsJSON ? try shown.json(reminder) : try shown.text([reminder]))
			}
		}
	}
}

struct Selection: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print the reminder that is selected in Reminders.",
		discussion: """
			Needs the Accessibility permission. The command sends Copy to Reminders \
			and then puts the earlier content of the clipboard back.
			"""
	)

	@OptionGroup var output: OutputOptions

	func run() throws {
		try output.reporting {
			let ids = try SelectionReader.live().reminderIDs()
			let store = try connect()
			let lists = try Lists.read(from: store)
			let reminders = try store.reminders()
			let reminder = try Reminder.selected(among: ids, in: reminders)
			let shown = try reminderOutput(showing: [reminder], of: reminders, in: lists, from: store)
			print(output.wantsJSON ? try shown.json(reminder) : try shown.text([reminder]))
		}
	}
}

struct Add: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Add a reminder. With no --list, --section and --parent, it goes to the default list."
	)

	@Argument(help: "The title of the reminder.") var title: String
	@Option(help: "The name, ID or URL of the list.") var list: String?
	@Option(help: "The name, ID or URL of the section.") var section: String?
	@Option(help: "The ID or URL of the reminder that gets this subtask.") var parent: String?
	@Flag(help: "Print the change and make no change.") var dryRun = false
	@OptionGroup var output: OutputOptions

	func validate() throws {
		guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
			throw ValidationError("The title of a reminder needs some text.")
		}
		guard section == nil || parent == nil else {
			throw ValidationError("A subtask is in the section of its parent, so use --section or --parent.")
		}
	}

	func run() throws {
		try output.reporting {
			let store = try connect()
			let lists = try Lists.read(from: store)
			let reminders = try store.reminders()
			let needsDefault = list == nil && section == nil && parent == nil
			let placement = try ReminderPlacement.resolve(
				list: list,
				section: section,
				parent: parent,
				defaultListID: needsDefault ? RemindersAccess.defaultListIdentifier().flatMap(UUID.init) : nil,
				lists: lists,
				reminders: reminders,
				sections: store.sections()
			)
			if dryRun {
				let change = ReminderChange.planned(
					title: title,
					list: placement.list,
					parent: placement.parent,
					section: placement.section
				)
				let shown = try reminderOutput(
					showing: placement.parent.map { [$0] } ?? [],
					of: reminders,
					in: lists,
					from: store
				)
				try emit(change, by: shown, as: output)
				return
			}
			try add(to: placement, in: lists, store)
		}
	}

	private func add(to placement: ReminderPlacement, in lists: [ReminderList], _ store: ReminderStore) throws {
		let id = if let parent = placement.parent {
			try store.addSubtask(titled: title, toReminderWithID: parent.id)
		} else {
			try store.addReminder(titled: title, toListWithID: placement.list.id, sectionID: placement.section?.id)
		}
		let fresh = try? connect()
		let reminders = try? fresh?.reminders()
		guard let fresh, let reminders, let added = reminders.first(where: { $0.id == id }),
			added.title == title, added.listID == placement.list.id, added.parentID == placement.parent?.id
		else {
			throw UnconfirmedChange(detail: "a new read does not show the reminder as it was added")
		}
		let shown = try reminderOutput(showing: [added], of: reminders, in: lists, from: fresh)
		guard placement.parent != nil || shown.sectionIDs[id] == placement.section?.id else {
			throw UnconfirmedChange(detail: "a new read does not show the reminder in its section")
		}
		try emit(.created(added), by: shown, as: output)
	}
}

struct Move: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Move a reminder to a list, a section or a parent reminder."
	)

	@Argument(help: "The ID or URL of the reminder.") var reminder: String
	@Option(help: "The name, ID or URL of the list.") var list: String?
	@Option(help: "The name, ID or URL of the section.") var section: String?
	@Option(help: "The ID or URL of the reminder that gets this subtask.") var parent: String?
	@Flag(help: "Print the change and make no change.") var dryRun = false
	@OptionGroup var output: OutputOptions

	func validate() throws {
		guard !UsageFailure.isNumberInList(reminder) else {
			throw ValidationError("move needs the ID of the reminder, not its number in a list.")
		}
		guard list != nil || section != nil || parent != nil else {
			throw ValidationError("move needs --list, --section or --parent.")
		}
		guard section == nil || parent == nil else {
			throw ValidationError("A subtask is in the section of its parent, so use --section or --parent.")
		}
	}

	func run() throws {
		try output.reporting {
			let store = try connect()
			let lists = try Lists.read(from: store)
			let reminders = try store.reminders()
			let target = try Reminder.resolve(reminder, in: reminders)
			let sections = try store.sections()
			let currentID = try store.sectionIDs(of: [target], in: sections)[target.id]
			let current = sections.first { $0.id == currentID }
			let placement = try ReminderPlacement.resolve(
				moving: target,
				from: current,
				list: list,
				section: section,
				parent: parent,
				lists: lists,
				reminders: reminders,
				sections: sections
			)
			let unchanged = placement.holds(target, in: current)
			if unchanged || dryRun {
				let shown = try reminderOutput(
					showing: [target] + (placement.parent.map { [$0] } ?? []),
					of: reminders,
					in: lists,
					from: store
				)
				try emit(.moved(target, to: unchanged ? nil : placement, dryRun: dryRun), by: shown, as: output)
				return
			}
			try move(target, to: placement, among: reminders, in: lists, store)
		}
	}

	private func move(
		_ target: Reminder,
		to placement: ReminderPlacement,
		among reminders: [Reminder],
		in lists: [ReminderList],
		_ store: ReminderStore
	) throws {
		let subtaskIDs = reminders.filter { $0.parentID == target.id }.map(\.id)
		try store.moveReminder(
			withID: target.id,
			subtaskIDs: subtaskIDs,
			toListWithID: placement.list.id,
			parentID: placement.parent?.id,
			sectionID: placement.section?.id
		)
		let fresh = try? connect()
		let after = try? fresh?.reminders()
		guard let fresh, let after, let moved = after.first(where: { $0.id == target.id }),
			moved.listID == placement.list.id, moved.parentID == placement.parent?.id,
			subtaskIDs.allSatisfy({ id in
				after.contains { $0.id == id && $0.listID == placement.list.id && $0.parentID == target.id }
			})
		else {
			throw UnconfirmedChange(detail: "a new read does not show the reminder and its subtasks in the new place")
		}
		let shown = try reminderOutput(showing: [moved], of: after, in: lists, from: fresh)
		guard placement.parent != nil || shown.sectionIDs[moved.id] == placement.section?.id else {
			throw UnconfirmedChange(detail: "a new read does not show the reminder in its section")
		}
		try emit(.moved(moved, to: placement, dryRun: false), by: shown, as: output)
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
			let shown = try reminderOutput(showing: removed, of: all, in: lists, from: store)
			if !dryRun {
				try store.deleteReminders(withIDs: removed.map(\.id))
				let ids = Set(removed.map(\.id))
				guard let fresh = try? connect().reminders(), !fresh.contains(where: { ids.contains($0.id) }) else {
					throw UnconfirmedChange(detail: "a new read does not show that the reminders are gone")
				}
			}
			try emit(.deleted(removed, dryRun: dryRun), by: shown, as: output)
		}
	}
}
