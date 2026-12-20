import ArgumentParser
import Foundation

struct Lists: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print each list with its group and its count of incomplete reminders.",
		subcommands: [Create.self, Delete.self]
	)

	@OptionGroup var output: OutputOptions

	func run() throws {
		try output.reporting {
			let lists = try Self.read(from: connect())
			let text = output.wantsJSON ? try ListOutput.json(lists) : ListOutput.text(lists)
			if !text.isEmpty {
				print(text)
			}
		}
	}

	private static func read(from store: ReminderStore) throws -> [ReminderList] {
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
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func validate() throws {
			guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
				throw ValidationError("The name of a list needs some text.")
			}
		}

		func run() throws {
			try output.reporting {
				let store = try connect()
				let matches = try Lists.read(from: store).filter { $0.name == name }
				guard matches.count <= 1 else { throw ListReferenceError.ambiguous(name, matches) }
				if let existing = matches.first {
					try report(.none, existing)
				} else if dryRun {
					try report(.create, nil)
				} else {
					try report(.create, create())
				}
			}
		}

		private func create() throws -> ReminderList {
			let id = try connect().createList(named: name)
			guard let created = (try? connect().lists())?.first(where: { $0.id == id && $0.name == name }) else {
				throw UnconfirmedChange(detail: "a new read does not show the list")
			}
			return created
		}

		private func report(_ kind: ListChange.Kind, _ list: ReminderList?) throws {
			let change = ListChange(kind: kind, dryRun: dryRun, name: name, list: list, removedReminderCount: 0)
			try Lists.emit(change, as: output)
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

private func connect() throws -> ReminderStore {
	try RemindersAccess.requireFullAccess()
	return try ReminderStore()
}
