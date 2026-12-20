import ArgumentParser
import Foundation

private func emit(_ change: SectionChange, as output: OutputOptions) throws {
	print(output.wantsJSON ? try ContainerOutput.json(change) : ContainerOutput.text(change))
}

private func requireText(_ name: String) throws {
	guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
		throw ValidationError("The name of a section needs some text.")
	}
}

private struct Target {
	let section: ReminderSection
	let list: ReminderList

	static func resolve(_ reference: String, list listReference: String?, in store: ReminderStore) throws -> Target {
		let lists = try Lists.read(from: store)
		let named = try listReference.map { try ReminderList.resolve($0, in: lists) }
		let section = try ReminderSection.resolve(reference, in: named, sections: store.sections(), lists: lists)
		guard let list = lists.first(where: { $0.id == section.listID }) else {
			throw ReminderStoreError(detail: "a section is in a list that the result does not have")
		}
		return Target(section: section, list: list)
	}
}

struct Sections: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print each section of a list, or of all lists.",
		discussion: "With no command, sections prints each section. With --list LIST, it prints the sections of one list.",
		subcommands: [Print.self, Create.self, Edit.self, Delete.self],
		defaultSubcommand: Print.self
	)

	struct Print: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Print each section of a list, or of all lists.",
			shouldDisplay: false
		)

		@Option(help: "The name, ID or URL of the list.") var list: String?
		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let store = try connect()
				let lists = try Lists.read(from: store)
				let named = try list.map { try ReminderList.resolve($0, in: lists) }
				let all = try store.sections()
				let sections = (named.map { [$0] } ?? lists).flatMap { list in all.filter { $0.listID == list.id } }
				let text = output.wantsJSON
					? try ContainerOutput.json(sections, in: lists)
					: try ContainerOutput.text(sections, in: lists)
				if !text.isEmpty {
					print(text)
				}
			}
		}
	}

	struct Create: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Create a section in a list. A section that has this name stays as it is."
		)

		@Argument(help: "The name of the section.") var name: String
		@Option(help: "The name, ID or URL of the list.") var list: String
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func validate() throws {
			try requireText(name)
		}

		func run() throws {
			try output.reporting {
				let store = try connect()
				let target = try ReminderList.resolve(list, in: Lists.read(from: store))
				let matches = try store.sections().filter { $0.listID == target.id && $0.name == name }
				guard matches.count <= 1 else { throw ContainerReferenceError.ambiguousSection(name, matches) }
				if let existing = matches.first {
					try report(.none, existing, in: target)
				} else if dryRun {
					try report(.create, nil, in: target)
				} else {
					try report(.create, create(in: target, store), in: target)
				}
			}
		}

		private func create(in target: ReminderList, _ store: ReminderStore) throws -> ReminderSection {
			let id = try store.createSection(named: name, inListWithID: target.id)
			let expected = ReminderSection(id: id, name: name, listID: target.id)
			guard let sections = try? connect().sections(), sections.contains(expected) else {
				throw UnconfirmedChange(detail: "a new read does not show the section")
			}
			return expected
		}

		private func report(_ kind: ListChange.Kind, _ section: ReminderSection?, in target: ReminderList) throws {
			try emit(SectionChange(kind: kind, dryRun: dryRun, name: name, list: target, section: section), as: output)
		}
	}

	struct Edit: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Change the name of a section."
		)

		@Argument(help: "The name, ID or URL of the section.") var section: String
		@Option(help: "The new name of the section.") var name: String
		@Option(help: "The list of the section, when the name is in more than one list.") var list: String?
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func validate() throws {
			try requireText(name)
		}

		func run() throws {
			try output.reporting {
				let store = try connect()
				let target = try Target.resolve(section, list: list, in: store)
				let kind: ListChange.Kind = target.section.name == name ? .none : .edit
				let result = ReminderSection(id: target.section.id, name: name, listID: target.section.listID)
				if kind == .edit, !dryRun {
					try store.renameSection(target.section, to: name)
					guard let sections = try? connect().sections(), sections.contains(result) else {
						throw UnconfirmedChange(detail: "a new read does not show the new name of the section")
					}
				}
				try emit(SectionChange(kind: kind, dryRun: dryRun, name: name, list: target.list, section: result), as: output)
			}
		}
	}

	struct Delete: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Delete a section. Its reminders stay in the list."
		)

		@Argument(help: "The name, ID or URL of the section.") var section: String
		@Option(help: "The list of the section, when the name is in more than one list.") var list: String?
		@Flag(help: "Delete the section. With no --yes, nothing is deleted.") var yes = false
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let store = try connect()
				let target = try Target.resolve(section, list: list, in: store)
				if !dryRun {
					let members = try store.reminders().filter { $0.listID == target.list.id }
					guard yes else {
						let sectionIDs = try store.sectionIDs(of: members, in: store.sections())
						let count = sectionIDs.values.count { $0 == target.section.id }
						throw CommandFailure.confirmationRequired(
							deleting: target.section,
							reminderCount: count,
							asJSON: output.wantsJSON
						)
					}
					try delete(target.section, keeping: members, in: store)
				}
				try emit(
					SectionChange(kind: .delete, dryRun: dryRun, name: target.section.name, list: target.list, section: target.section),
					as: output
				)
			}
		}

		private func delete(_ section: ReminderSection, keeping members: [Reminder], in store: ReminderStore) throws {
			try store.deleteSection(section)
			let fresh = try? connect()
			guard let sections = try? fresh?.sections(), !sections.contains(where: { $0.id == section.id }) else {
				throw UnconfirmedChange(detail: "a new read does not show that the section is gone")
			}
			let ids = Set((try? fresh?.reminders())?.filter { $0.listID == section.listID }.map(\.id) ?? [])
			guard members.allSatisfy({ ids.contains($0.id) }) else {
				throw UnconfirmedChange(detail: "a new read does not show each reminder of the section")
			}
		}
	}
}
