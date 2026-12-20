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
		abstract: "Print the reminders of a view or of filters, or one reminder.",
		discussion: """
			A view is a list, a custom smart list or a built-in list: today, scheduled, flagged, all or completed. \
			The filters --list, --section, --tag, --flagged and --due narrow a view, or all lists when no view is named.
			"""
	)

	@Argument(help: "The name, ID or URL of a view, or the ID or URL of a reminder.") var reference: String?
	@Option(help: "Print the reminders of this list, by name, ID or URL.") var list: String?
	@Option(help: "Print the reminders of this section, by name, ID or URL.") var section: String?
	@Option(name: .customLong("tag"), help: "Print the reminders that have this tag. Repeat it to need each tag.")
	var tags: [String] = []
	@Flag(help: "Print the flagged reminders.") var flagged = false
	@Option(help: "Print the reminders due on this day: YYYY-MM-DD, today or tomorrow. A time needs that time.")
	var due: String?
	@Flag(help: "Print the completed reminders also.") var completed = false
	@OptionGroup var output: OutputOptions

	private var hasFilter: Bool {
		list != nil || section != nil || !tags.isEmpty || flagged || due != nil
	}

	func validate() throws {
		guard reference != nil || hasFilter else {
			throw ValidationError("show needs a view, a reminder or a filter such as --tag or --due.")
		}
		try requireTagNames(tags)
		_ = try dueFilter()
	}

	func run() throws {
		try output.reporting {
			let store = try connect()
			let lists = try Lists.read(from: store)
			let reminders = try store.reminders()
			let target = try reference.map { reference in
				try ShowTarget.resolve(reference, lists: lists, smartLists: store.smartLists(), reminders: reminders)
			}
			if case .reminder(let reminder) = target {
				guard !hasFilter else {
					throw CommandFailure.usage("A filter narrows many reminders, not one.", hint: "reminders show \(reminder.id.uuidString)")
				}
				let shown = try reminderOutput(showing: [reminder], of: reminders, in: lists, from: store)
				print(output.wantsJSON ? try shown.json(reminder) : try shown.detail(reminder))
				return
			}
			try show(target, among: reminders, in: lists, store)
		}
	}

	private func dueFilter() throws -> DueFilter? {
		try due.map { text in
			guard let day = DueFilter(text, now: Date(), calendar: .ofTheMac) else {
				throw ValidationError("'\(text)' is not a date. Use YYYY-MM-DD, YYYY-MM-DDTHH:MM, today or tomorrow.")
			}
			return day
		}
	}

	private func show(_ target: ShowTarget?, among reminders: [Reminder], in lists: [ReminderList], _ store: ReminderStore) throws {
		let named = try list.map { try ReminderList.resolve($0, in: lists) }
		var filter = ReminderFilter(isFlagged: flagged, due: try dueFilter(), listIDs: named.map { [$0.id] } ?? [])
		filter.tags = try tags.isEmpty ? [] : requestedTags(from: store)
		let now = Date()
		guard let today = DueDate("today", now: now, calendar: .ofTheMac) else {
			throw ReminderStoreError(detail: "the date of today is unknown")
		}
		let visible = reminders.filter { filter.matches($0, today: today) && (completed || !$0.isCompleted) }
		let members: [Reminder]
		var view = named
		switch target {
		case .list(let list):
			view = list
			members = visible.filter { $0.listID == list.id }
		case .smartList(let smartList):
			guard let saved = smartList.filter else { throw SmartListError.unreadableFilter(smartList) }
			members = visible.filter { saved.matches($0, today: today) }
		case .builtIn(let builtIn):
			members = reminders.filter {
				filter.matches($0, today: today) && builtIn.holds($0, today: today, completed: completed)
			}
		case .reminder, nil:
			members = visible
		}
		try show(members, asList: view, among: reminders, in: lists, store)
	}

	private func show(
		_ members: [Reminder],
		asList view: ReminderList?,
		among reminders: [Reminder],
		in lists: [ReminderList],
		_ store: ReminderStore
	) throws {
		let members = try section.map { try inSection($0, of: view, members, in: lists, store) } ?? members
		let ordered = lists.flatMap { list in Reminder.outline(of: members.filter { $0.listID == list.id }) }
		let shown = try reminderOutput(showing: ordered, of: reminders, in: lists, from: store)
		guard let view else {
			try emit([ListSectionLayout.Part(section: nil, reminders: ordered)], by: shown)
			return
		}
		let parts = ListSectionLayout.parts(
			of: ordered,
			sections: shown.sections.filter { $0.listID == view.id },
			sectionIDs: shown.sectionIDs
		)
		try emit(parts, by: shown)
	}

	private func inSection(
		_ reference: String,
		of view: ReminderList?,
		_ members: [Reminder],
		in lists: [ReminderList],
		_ store: ReminderStore
	) throws -> [Reminder] {
		let sections = try store.sections()
		let wanted = try ReminderSection.resolve(reference, in: view, sections: sections, lists: lists)
		let sectionIDs = try store.sectionIDs(of: members, in: sections)
		return members.filter { sectionIDs[$0.id] == wanted.id }
	}

	private func requestedTags(from store: ReminderStore) throws -> [String] {
		let labels = try store.tags()
		return tags.map { Tag.spelling(of: $0, in: labels) }
	}

	private func emit(_ parts: [ListSectionLayout.Part], by shown: ReminderOutput) throws {
		let text = output.wantsJSON ? try shown.json(parts) : try shown.text(parts)
		if !text.isEmpty {
			print(text)
		}
	}
}

private func requireTagNames(_ inputs: [String]) throws {
	guard inputs.allSatisfy({ Tag.name(in: $0) != nil }) else {
		throw ValidationError("The name of a tag is one word with no space or comma, such as work.")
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
	@Option(name: .customLong("tag"), help: "A tag of the reminder. Repeat it for more tags.")
	var tags: [String] = []
	@Option(name: .customLong("attach"), help: "An image file to attach. Repeat it for more images.")
	var attachedFiles: [String] = []
	@OptionGroup var fields: FieldOptions
	@OptionGroup var output: OutputOptions

	func tagEdit() throws -> ReminderEdit {
		try requireTagNames(tags)
		var edit = ReminderEdit()
		edit.addedTags = tags.compactMap(Tag.name)
		return edit
	}

	func validate() throws {
		guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
			throw ValidationError("The title of a reminder needs some text.")
		}
		guard section == nil || parent == nil else {
			throw ValidationError("A subtask is in the section of its parent, so use --section or --parent.")
		}
		let edit = try fields.edit()
		guard edit.repeatRule == .keep || edit.due != .keep else {
			throw ValidationError("A repeat rule needs a due date, so add --due.")
		}
		_ = try tagEdit()
	}

	func run() throws {
		try output.reporting {
			var edit = try fields.edit()
			edit.addedTags = try tagEdit().addedTags
			edit.images = try attachedFiles.map(ImageFile.init)
			let store = try connect()
			let lists = try Lists.read(from: store)
			let reminders = try store.reminders()
			if !edit.addedTags.isEmpty {
				edit = edit.spellingTags(as: try store.tags(), on: reminders)
			}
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
					section: placement.section,
					edit: edit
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
			try add(with: edit, to: placement, in: lists, store)
		}
	}

	private func add(
		with edit: ReminderEdit,
		to placement: ReminderPlacement,
		in lists: [ReminderList],
		_ store: ReminderStore
	) throws {
		let id = if let parent = placement.parent {
			try store.addSubtask(titled: title, fields: edit, toReminderWithID: parent.id)
		} else {
			try store.addReminder(titled: title, fields: edit, toListWithID: placement.list.id, sectionID: placement.section?.id)
		}
		let wanted = try Reminder.draft(titled: title, in: placement.list.id, under: placement.parent?.id).applying(edit)
		let fresh = try? connect()
		let reminders = try? fresh?.reminders()
		guard let fresh, let reminders, let added = reminders.first(where: { $0.id == id }),
			added.hasTheFields(of: wanted), added.listID == placement.list.id, added.parentID == placement.parent?.id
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

struct Edit: ParsableCommand {
	static let configuration = CommandConfiguration(abstract: "Change the fields of a reminder that the options name.")

	@Argument(help: "The ID or URL of the reminder.") var reminder: String
	@Option(parsing: .unconditional, help: "The new title.") var title: String?
	@OptionGroup var fields: FieldOptions
	@Flag(help: "Remove the notes.") var noNotes = false
	@Flag(name: .customLong("no-url"), help: "Remove the web address.") var noURL = false
	@Flag(help: "Remove the priority.") var noPriority = false
	@Flag(help: "Remove the flag.") var noFlagged = false
	@Flag(help: "Remove the due date.") var noDue = false
	@Flag(help: "Remove the repeat rule.") var noRepeat = false
	@Flag(help: "Remove the location alert.") var noLocation = false
	@Option(name: .customLong("add-tag"), help: "Add a tag. Repeat it for more tags.") var addedTags: [String] = []
	@Option(name: .customLong("remove-tag"), help: "Remove a tag. Repeat it for more tags.") var removedTags: [String] = []
	@Option(name: .customLong("attach"), help: "Attach an image file. Repeat it for more images.")
	var attachedFiles: [String] = []
	@Flag(help: "Print the change and make no change.") var dryRun = false
	@OptionGroup var output: OutputOptions

	func validate() throws {
		guard !UsageFailure.isNumberInList(reminder) else {
			throw ValidationError("edit needs the ID of the reminder, not its number in a list.")
		}
		guard try edit() != ReminderEdit() || !attachedFiles.isEmpty else {
			throw ValidationError("edit needs an option that changes a field.")
		}
	}

	func edit() throws -> ReminderEdit {
		var edit = try fields.edit()
		if let title {
			guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
				throw ValidationError("The title of a reminder needs some text.")
			}
			edit.title = title
		}
		func requireOne(_ isCleared: Bool, _ isSet: Bool, _ option: String) throws {
			guard !isCleared || !isSet else { throw ValidationError("Use --\(option) or --no-\(option), one of the two.") }
		}
		try requireOne(noNotes, edit.notes != .keep, "notes")
		try requireOne(noURL, edit.link != .keep, "url")
		try requireOne(noPriority, edit.priority != nil, "priority")
		try requireOne(noFlagged, edit.isFlagged != nil, "flagged")
		try requireOne(noDue, edit.due != .keep, "due")
		try requireOne(noRepeat, edit.repeatRule != .keep, "repeat")
		try requireOne(noLocation, edit.location != .keep, "location")
		if noNotes { edit.notes = .clear }
		if noURL { edit.link = .clear }
		if noPriority { edit.priority = Priority.none }
		if noFlagged { edit.isFlagged = false }
		if noDue { edit.due = .clear }
		if noRepeat { edit.repeatRule = .clear }
		if noLocation { edit.location = .clear }
		try requireTagNames(addedTags + removedTags)
		edit.addedTags = addedTags.compactMap(Tag.name)
		edit.removedTags = removedTags.compactMap(Tag.name)
		let removed = Set(edit.removedTags.map(Tag.canonical))
		guard removed.isDisjoint(with: edit.addedTags.map(Tag.canonical)) else {
			throw ValidationError("Use --add-tag or --remove-tag for a tag, one of the two.")
		}
		return edit
	}

	func run() throws {
		try output.reporting {
			var requested = try edit()
			requested.images = try attachedFiles.map(ImageFile.init)
			let store = try connect()
			let lists = try Lists.read(from: store)
			let reminders = try store.reminders()
			let target = try Reminder.resolve(reminder, in: reminders)
			if !requested.addedTags.isEmpty {
				requested = requested.spellingTags(as: try store.tags(), on: reminders)
			}
			let wanted = try target.applying(requested)
			let changed = wanted != target
			guard changed, !dryRun else {
				let shown = try reminderOutput(showing: [target], of: reminders, in: lists, from: store)
				try emit(.edited(wanted, changed: changed, dryRun: dryRun), by: shown, as: output)
				return
			}
			try store.editReminder(target, to: wanted)
			let fresh = try? connect()
			let after = try? fresh?.reminders()
			guard let fresh, let after, let edited = after.first(where: { $0.id == target.id }),
				edited.hasTheFields(of: wanted), edited.listID == target.listID, edited.parentID == target.parentID,
				edited.isCompleted == target.isCompleted
			else {
				throw UnconfirmedChange(detail: "a new read does not show the reminder as it was edited")
			}
			let shown = try reminderOutput(showing: [edited], of: after, in: lists, from: fresh)
			try emit(.edited(edited, changed: true, dryRun: false), by: shown, as: output)
		}
	}
}

private func setCompletion(
	_ completed: Bool,
	of references: [String],
	dryRun: Bool,
	as options: OutputOptions
) throws {
	let store = try connect()
	let lists = try Lists.read(from: store)
	let reminders = try store.reminders()
	var seen: Set<UUID> = []
	let targets = try references.map { try Reminder.resolve($0, in: reminders) }.filter { seen.insert($0.id).inserted }
	let changed = Set(targets.filter { $0.isCompleted != completed }.map(\.id))
	guard !changed.isEmpty, !dryRun else {
		let planned = targets.map { target in
			var reminder = target
			reminder.isCompleted = completed
			return reminder
		}
		let shown = try reminderOutput(showing: targets, of: reminders, in: lists, from: store)
		try emit(.completion(completed, of: planned, changed: changed, dryRun: dryRun), by: shown, as: options)
		return
	}
	try store.setCompleted(completed, withIDs: targets.map(\.id).filter(changed.contains))
	let fresh = try? connect()
	let after = try? fresh?.reminders()
	guard let fresh, let after, let written = Completion(of: targets, to: completed, before: reminders, after: after) else {
		throw UnconfirmedChange(detail: "a new read does not show each reminder in its new state")
	}
	let shown = try reminderOutput(showing: written.reminders, of: after, in: lists, from: fresh)
	let change = ReminderChange.completion(
		completed,
		of: written.reminders,
		changed: changed,
		copies: written.copies,
		dryRun: false
	)
	try emit(change, by: shown, as: options)
}

private func requireReminderIDs(_ references: [String], for verb: String) throws {
	guard !references.isEmpty else {
		throw ValidationError("\(verb) needs the ID or the URL of one or more reminders.")
	}
	guard !references.contains(where: UsageFailure.isNumberInList) else {
		throw ValidationError("\(verb) needs the ID of the reminder, not its number in a list.")
	}
}

struct Complete: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Mark reminders as completed.",
		discussion: """
			A repeating reminder moves to its next due date and leaves a completed copy. \
			Run the command again only to complete the next one.
			"""
	)

	@Argument(help: "The ID or URL of each reminder.") var reminders: [String] = []
	@Flag(help: "Print the change and make no change.") var dryRun = false
	@OptionGroup var output: OutputOptions

	func validate() throws {
		try requireReminderIDs(reminders, for: "complete")
	}

	func run() throws {
		try output.reporting {
			try setCompletion(true, of: reminders, dryRun: dryRun, as: output)
		}
	}
}

struct Uncomplete: ParsableCommand {
	static let configuration = CommandConfiguration(abstract: "Mark reminders as not completed.")

	@Argument(help: "The ID or URL of each reminder.") var reminders: [String] = []
	@Flag(help: "Print the change and make no change.") var dryRun = false
	@OptionGroup var output: OutputOptions

	func validate() throws {
		try requireReminderIDs(reminders, for: "uncomplete")
	}

	func run() throws {
		try output.reporting {
			try setCompletion(false, of: reminders, dryRun: dryRun, as: output)
		}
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
