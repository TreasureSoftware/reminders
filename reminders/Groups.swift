import ArgumentParser
import Foundation

private func emit(_ change: GroupChange, as output: OutputOptions) throws {
	print(output.wantsJSON ? try ContainerOutput.json(change) : ContainerOutput.text(change))
}

private func requireText(_ name: String) throws {
	guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
		throw ValidationError("The name of a group needs some text.")
	}
}

private func resolve(_ reference: String, in groups: [ListGroup]) throws -> ListGroup {
	let group = try ReminderGroup.resolve(reference, in: groups.map(\.group))
	return groups.first { $0.group.id == group.id } ?? ListGroup(group: group, lists: [])
}

struct Groups: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print each list group with its lists.",
		subcommands: [Create.self, Edit.self, Delete.self]
	)

	@OptionGroup var output: OutputOptions

	func run() throws {
		try output.reporting {
			let groups = try connect().groups()
			let text = output.wantsJSON ? try ContainerOutput.json(groups) : ContainerOutput.text(groups)
			if !text.isEmpty {
				print(text)
			}
		}
	}

	struct Create: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Create a list group. A group that has this name stays as it is."
		)

		@Argument(help: "The name of the group.") var name: String
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func validate() throws {
			try requireText(name)
		}

		func run() throws {
			try output.reporting {
				let store = try connect()
				let matches = try store.groups().filter { $0.group.name == name }
				guard matches.count <= 1 else {
					throw ContainerReferenceError.ambiguousGroup(name, matches.map(\.group))
				}
				if let existing = matches.first {
					try report(.none, existing)
				} else if dryRun {
					try report(.create, nil)
				} else {
					try report(.create, create(in: store))
				}
			}
		}

		private func create(in store: ReminderStore) throws -> ListGroup {
			let id = try store.createGroup(named: name)
			guard let created = (try? connect().groups())?.first(where: { $0.group.id == id && $0.group.name == name }) else {
				throw UnconfirmedChange(detail: "a new read does not show the group")
			}
			return created
		}

		private func report(_ kind: ListChange.Kind, _ group: ListGroup?) throws {
			try emit(GroupChange(kind: kind, dryRun: dryRun, name: name, group: group), as: output)
		}
	}

	struct Edit: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Change the name of a list group."
		)

		@Argument(help: "The name, ID or URL of the group.") var group: String
		@Option(help: "The new name of the group.") var name: String
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func validate() throws {
			try requireText(name)
		}

		func run() throws {
			try output.reporting {
				let store = try connect()
				let target = try resolve(group, in: store.groups())
				let kind: ListChange.Kind = target.group.name == name ? .none : .edit
				var result = ListGroup(group: ReminderGroup(id: target.group.id, name: name), lists: target.lists)
				if kind == .edit, !dryRun {
					try store.renameContainer(withID: target.group.id, from: target.group.name, to: name)
					guard let fresh = (try? connect().groups())?.first(where: { $0.group == result.group }) else {
						throw UnconfirmedChange(detail: "a new read does not show the new name of the group")
					}
					result = fresh
				}
				try emit(GroupChange(kind: kind, dryRun: dryRun, name: name, group: result), as: output)
			}
		}
	}

	struct Delete: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Delete a list group. Its lists stay."
		)

		@Argument(help: "The name, ID or URL of the group.") var group: String
		@Flag(help: "Delete the group. With no --yes, nothing is deleted.") var yes = false
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let store = try connect()
				let target = try resolve(group, in: store.groups())
				try store.requireNoSmartList(inGroupWithID: target.group.id)
				if !dryRun {
					guard yes else {
						throw CommandFailure.confirmationRequired(deleting: target, asJSON: output.wantsJSON)
					}
					try delete(target, in: store)
				}
				try emit(GroupChange(kind: .delete, dryRun: dryRun, name: target.group.name, group: target), as: output)
			}
		}

		private func delete(_ target: ListGroup, in store: ReminderStore) throws {
			let listIDs = target.lists.map(\.id)
			func requireListsOutside() throws {
				let lists = try? connect().lists()
				guard let lists, listIDs.allSatisfy({ id in lists.contains { $0.id == id && $0.group == nil } }) else {
					throw UnconfirmedChange(detail: "a new read does not show the lists outside the group")
				}
			}
			if !listIDs.isEmpty {
				try store.moveLists(withIDs: listIDs, toGroupWithID: nil)
				try requireListsOutside()
			}
			try store.deleteGroup(withID: target.group.id, named: target.group.name)
			guard let groups = try? connect().groups(), !groups.contains(where: { $0.group.id == target.group.id }) else {
				throw UnconfirmedChange(detail: "a new read does not show that the group is gone")
			}
			try requireListsOutside()
		}
	}
}
