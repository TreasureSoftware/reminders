import ArgumentParser
import Foundation

struct Lists: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print each list with its group and its count of incomplete reminders.",
		subcommands: [Create.self, Edit.self, Delete.self]
	)

	@OptionGroup var output: OutputOptions

	func run() throws {
		try output.reporting {
			let lists = try Self.read(from: connect())
			try output.printUnlessEmpty(json: ListOutput.json(lists), text: ListOutput.text(lists))
		}
	}

	static func read(from store: ReminderStore) throws -> [ReminderList] {
		let lists = try store.lists()
		try ReminderList.requireEveryList(RemindersAccess.listIdentifiers(), in: lists)
		return lists
	}

	private static func emit(_ change: ListChange, as output: OutputOptions) throws {
		print(output.wantsJSON ? try ListOutput.json(change) : ListOutput.text(change))
	}

	struct Create: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Create a list. A list that has this name stays as it is."
		)

		@Argument(help: "The name of the list.") var name: String
		@Option(help: "The name, ID or URL of the group of the list.") var group: String?
		@Option(help: "The name or ID of a template. The new list gets its sections and reminders.") var template: String?
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func validate() throws {
			try Lists.requireText(name, of: "list")
			try group.map { try Lists.requireText($0, of: "group") }
			try template.map { try Lists.requireText($0, of: "template") }
		}

		func run() throws {
			try output.reporting {
				let store = try connect()
				let lists = try Lists.read(from: store)
				let target = try group.map { try ReminderGroup.resolve($0, in: store.groups().map(\.group)) }
				let source = try template.map { try Template.resolve($0, in: store.templates()) }
				let matches = lists.filter { $0.name == name }
				guard matches.count <= 1 else { throw ListReferenceError.ambiguous(name, matches) }
				if let existing = matches.first {
					if let target, existing.group?.id != target.id {
						throw ListPlacementError.inAnotherGroup(existing, target)
					}
					try report(.none, existing, from: source)
				} else if dryRun {
					try report(.create, nil, in: target, from: source)
				} else {
					try report(.create, create(in: target, from: source, store), from: source)
				}
			}
		}

		private func create(in group: ReminderGroup?, from source: Template?, _ store: ReminderStore) throws -> ReminderList {
			let id = try store.createList(named: name, inGroupWithID: group?.id, from: source)
			let created = (try? connect().lists())?.first { $0.id == id && $0.name == name && $0.group?.id == group?.id }
			guard let created else {
				throw UnconfirmedChange(detail: "a new read does not show the list")
			}
			return created
		}

		private func report(
			_ kind: ListChange.Kind,
			_ list: ReminderList?,
			in group: ReminderGroup? = nil,
			from source: Template?
		) throws {
			let change = ListChange(
				kind: kind, dryRun: dryRun, name: name, list: list, removedReminderCount: 0, group: group, template: source
			)
			try Lists.emit(change, as: output)
		}
	}

	static func requireText(_ text: String, of kind: String) throws {
		guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
			throw ValidationError("The name of a \(kind) needs some text.")
		}
	}

	struct Edit: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Change the name or the group of a list."
		)

		@Argument(help: "The name, ID or URL of the list, or the first 8 or more characters of its ID.") var list: String
		@Option(help: "The new name of the list.") var name: String?
		@Option(help: "The name, ID or URL of the group that gets the list.") var group: String?
		@Flag(help: "Move the list out of its group.") var noGroup = false
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func validate() throws {
			guard name != nil || group != nil || noGroup else {
				throw ValidationError("lists edit needs --name, --group or --no-group.")
			}
			guard group == nil || !noGroup else {
				throw ValidationError("Use --group or --no-group, not both.")
			}
			try name.map { try Lists.requireText($0, of: "list") }
			try group.map { try Lists.requireText($0, of: "group") }
		}

		func run() throws {
			try output.reporting {
				let store = try connect()
				let target = try ReminderList.resolve(list, in: Lists.read(from: store))
				let named = try group.map { try ReminderGroup.resolve($0, in: store.groups().map(\.group)) }
				let edited = ReminderList(
					id: target.id,
					name: name ?? target.name,
					group: noGroup ? nil : named ?? target.group,
					incompleteCount: target.incompleteCount
				)
				let kind: ListChange.Kind = edited.name == target.name && edited.group?.id == target.group?.id ? .none : .edit
				if edited.group?.id != target.group?.id {
					try store.requireMove(ofListsWithIDs: [target.id], toGroupWithID: edited.group?.id)
				}
				var result = edited
				if kind == .edit, !dryRun {
					result = try save(edited, over: target, in: store)
				}
				let change = ListChange(kind: kind, dryRun: dryRun, name: result.name, list: result, removedReminderCount: 0)
				try Lists.emit(change, as: output)
			}
		}

		private func save(_ edited: ReminderList, over target: ReminderList, in store: ReminderStore) throws -> ReminderList {
			if edited.name != target.name {
				try store.renameContainer(withID: target.id, from: target.name, to: edited.name)
			}
			if edited.group?.id != target.group?.id {
				do {
					try store.moveLists(withIDs: [target.id], toGroupWithID: edited.group?.id)
				} catch let failure as ReminderStoreError where edited.name != target.name {
					throw UnconfirmedChange(
						detail: "the list is now named '\(ListOutput.singleLine(edited.name))', but \(failure.detail)"
					)
				}
			}
			let fresh = (try? connect().lists())?.first {
				$0.id == target.id && $0.name == edited.name && $0.group?.id == edited.group?.id
			}
			guard let fresh else {
				throw UnconfirmedChange(detail: "a new read does not show the list as it was edited")
			}
			return fresh
		}
	}

	struct Delete: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Delete a list and its reminders."
		)

		@Argument(help: "The name, ID or URL of the list, or the first 8 or more characters of its ID.") var list: String
		@Flag(help: "Delete the list. With no --yes, nothing is deleted.") var yes = false
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let store = try connect()
				let target = try ReminderList.resolve(list, in: Lists.read(from: store))
				let count = try store.reminderCount(inListWithID: target.id)
				if !dryRun {
					guard yes else {
						throw CommandFailure.confirmationRequired(deleting: target, reminderCount: count, asJSON: output.wantsJSON)
					}
					try delete(target, in: store)
				}
				let change = ListChange(kind: .delete, dryRun: dryRun, name: target.name, list: target, removedReminderCount: count)
				try Lists.emit(change, as: output)
			}
		}

		private func delete(_ target: ReminderList, in store: ReminderStore) throws {
			try store.deleteList(withID: target.id, named: target.name)
			guard let lists = try? connect().lists(), !lists.contains(where: { $0.id == target.id }) else {
				throw UnconfirmedChange(detail: "a new read does not show that the list is gone")
			}
		}
	}
}

func connect() throws -> ReminderStore {
	try RemindersAccess.requireFullAccess()
	return try ReminderStore()
}
