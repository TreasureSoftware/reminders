import ArgumentParser
import Foundation

struct SmartListChange {
	enum Kind: String {
		case create, delete, none
	}

	let kind: Kind
	let dryRun: Bool
	let id: UUID?
	let name: String
	let filter: ReminderFilter?
}

enum SmartListOutput {
	private struct FilterRow: Encodable {
		let filter: ReminderFilter

		private enum Key: String, CodingKey {
			case due, flagged, listIDs, tags
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(filter.due?.text, forKey: .due)
			try row.encode(filter.isFlagged, forKey: .flagged)
			try row.encode(filter.listIDs.map(\.uuidString), forKey: .listIDs)
			try row.encode(filter.tags, forKey: .tags)
		}
	}

	private struct Row: Encodable {
		let id: UUID?
		let name: String
		let url: String?
		let filter: ReminderFilter?

		private enum Key: String, CodingKey {
			case filter, id, name, url
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(filter.map(FilterRow.init), forKey: .filter)
			try row.encode(id, forKey: .id)
			try row.encode(name, forKey: .name)
			try row.encode(url, forKey: .url)
		}
	}

	private struct ChangeRow: Encodable {
		let change: String
		let dryRun: Bool
		let smartList: Row
	}

	static func text(_ smartLists: [SmartList]) -> String {
		smartLists.map { line([$0.name, $0.id.uuidString, $0.url, summary($0.filter)]) }.joined(separator: "\n")
	}

	static func rows(_ smartLists: [SmartList]) -> [some Encodable] {
		smartLists.map { Row(id: $0.id, name: $0.name, url: $0.url, filter: $0.filter) }
	}

	static func json(_ smartLists: [SmartList]) throws -> String {
		try ListOutput.encoded(rows(smartLists))
	}

	static func text(_ change: SmartListChange) -> String {
		let word = switch change.kind {
		case .create: change.dryRun ? "would create" : "created"
		case .delete: change.dryRun ? "would delete" : "deleted"
		case .none: "unchanged"
		}
		return line([word, change.name, change.id?.uuidString ?? "-", url(of: change) ?? "-", summary(change.filter)])
	}

	static func json(_ change: SmartListChange) throws -> String {
		let row = Row(id: change.id, name: change.name, url: url(of: change), filter: change.filter)
		return try ListOutput.encoded(ChangeRow(change: change.kind.rawValue, dryRun: change.dryRun, smartList: row))
	}

	private static func url(of change: SmartListChange) -> String? {
		change.id.map { SmartList(id: $0, name: change.name, filter: change.filter).url }
	}

	private static func summary(_ filter: ReminderFilter?) -> String {
		guard let filter else { return "unreadable" }
		let parts = filter.tags.map { "tag=\($0)" } + (filter.isFlagged ? ["flagged"] : [])
			+ (filter.due.map { ["due=\($0.text)"] } ?? []) + filter.listIDs.map { "list=\($0.uuidString)" }
		return parts.joined(separator: " ")
	}

	private static func line(_ fields: [String]) -> String {
		fields.map(ListOutput.singleLine).joined(separator: "\t")
	}
}

private extension DueFilter {
	var text: String {
		switch self {
		case .today: "today"
		case .on(let date): date.text
		}
	}
}

extension CommandFailure {
	static func confirmationRequired(deleting smartList: SmartList, asJSON: Bool) -> CommandFailure {
		confirmationRequired(
			command: "reminders smart-lists delete \(smartList.id.uuidString)",
			effect: "smart-lists delete removes the smart list '\(ListOutput.singleLine(smartList.name))'. Its reminders stay.",
			asJSON: asJSON
		)
	}
}

private func emit(_ change: SmartListChange, as output: OutputOptions) throws {
	print(output.wantsJSON ? try SmartListOutput.json(change) : SmartListOutput.text(change))
}

struct SmartLists: ParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "smart-lists",
		abstract: "Print each custom smart list.",
		discussion: "With no command, smart-lists prints each custom smart list with its ID, URL and filter.",
		subcommands: [Print.self, Create.self, Delete.self],
		defaultSubcommand: Print.self
	)

	struct Print: ParsableCommand {
		static let configuration = CommandConfiguration(abstract: "Print each custom smart list.", shouldDisplay: false)

		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let smartLists = try connect().smartLists()
				let text = output.wantsJSON ? try SmartListOutput.json(smartLists) : SmartListOutput.text(smartLists)
				if !text.isEmpty {
					print(text)
				}
			}
		}
	}

	struct Create: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Create a custom smart list that shows the reminders that match each filter.",
			discussion: """
				The filters are those of show. 'reminders show NAME' then prints what 'reminders show' prints with the same filters. \
				--due today moves with the day. tomorrow and a date stay on that day. A smart list cannot filter by section.
				"""
		)

		@Argument(help: "The name of the smart list.") var name: String
		@Option(name: .customLong("tag"), help: "Show the reminders that have this tag. Repeat it to need each tag.")
		var tags: [String] = []
		@Flag(help: "Show the flagged reminders.") var flagged = false
		@Option(help: "Show the reminders due on this day: YYYY-MM-DD, today or tomorrow.") var due: String?
		@Option(help: "Show the reminders of this list, by name, ID or URL.") var list: String?
		@Option(help: .hidden) var section: String?
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func validate() throws {
			guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
				throw ValidationError("The name of a smart list needs some text.")
			}
			guard section == nil else {
				throw ValidationError("A smart list cannot filter by section. Use --list, --tag, --flagged or --due.")
			}
			guard !tags.isEmpty || flagged || due != nil || list != nil else {
				throw ValidationError("smart-lists create needs --tag, --flagged, --due or --list.")
			}
			_ = try filter(listIDs: [])
		}

		func filter(listIDs: [UUID]) throws -> ReminderFilter {
			let names = tags.compactMap(Tag.name)
			guard names.count == tags.count else {
				throw ValidationError("The name of a tag is one word with no space or comma, such as work.")
			}
			let day = try due.map { text in
				guard let day = DueFilter(text, now: Date(), calendar: .ofTheMac) else {
					throw ValidationError("'\(text)' is not a date. Use YYYY-MM-DD, today or tomorrow.")
				}
				if case .on(let date) = day, date.time != nil {
					throw ValidationError("A smart list filters by day, so give --due with no time.")
				}
				return day
			}
			return ReminderFilter(tags: names, isFlagged: flagged, due: day, listIDs: listIDs)
		}

		func run() throws {
			try output.reporting {
				let store = try connect()
				let lists = try Lists.read(from: store)
				var wanted = try filter(listIDs: list.map { [try ReminderList.resolve($0, in: lists).id] } ?? [])
				if !wanted.tags.isEmpty {
					let known = Tag.known(try store.tags(), on: try store.reminders())
					wanted.tags = wanted.tags.map { Tag.spelling(of: $0, in: known) }
				}
				let named = try store.smartLists().filter { $0.name == name }
				guard named.count <= 1 else { throw SmartListReferenceError.ambiguous(name, named) }
				if let existing = named.first {
					guard existing.filter?.showsTheSame(as: wanted) == true else { throw SmartListError.nameTaken(existing) }
					try report(.none, id: existing.id, existing.filter)
				} else if dryRun {
					try report(.create, id: nil, wanted)
				} else {
					try report(.create, id: create(wanted, store), wanted)
				}
			}
		}

		private func create(_ filter: ReminderFilter, _ store: ReminderStore) throws -> UUID {
			let id = try store.createSmartList(named: name, filter: filter)
			guard let smartLists = try? connect().smartLists(),
				smartLists.contains(SmartList(id: id, name: name, filter: filter))
			else {
				throw UnconfirmedChange(detail: "a new read does not show the smart list with its filter")
			}
			return id
		}

		private func report(_ kind: SmartListChange.Kind, id: UUID?, _ filter: ReminderFilter?) throws {
			try emit(SmartListChange(kind: kind, dryRun: dryRun, id: id, name: name, filter: filter), as: output)
		}
	}

	struct Delete: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Delete a custom smart list. Its reminders stay."
		)

		@Argument(help: "The name, ID or URL of the smart list.") var smartList: String
		@Flag(help: "Delete the smart list. With no --yes, nothing is deleted.") var yes = false
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let store = try connect()
				let target = try SmartList.resolve(smartList, in: store.smartLists())
				if !dryRun {
					guard yes else {
						throw CommandFailure.confirmationRequired(deleting: target, asJSON: output.wantsJSON)
					}
					try delete(target, store)
				}
				try emit(
					SmartListChange(kind: .delete, dryRun: dryRun, id: target.id, name: target.name, filter: target.filter),
					as: output
				)
			}
		}

		private func delete(_ target: SmartList, _ store: ReminderStore) throws {
			let before = try store.reminders().map(\.id)
			try store.deleteSmartList(target)
			let fresh = try? connect()
			guard let smartLists = try? fresh?.smartLists(), !smartLists.contains(where: { $0.id == target.id }) else {
				throw UnconfirmedChange(detail: "a new read does not show that the smart list is gone")
			}
			let after = Set((try? fresh?.reminders())?.map(\.id) ?? [])
			guard before.allSatisfy(after.contains) else {
				throw UnconfirmedChange(detail: "a new read does not show each reminder that there was before the delete")
			}
		}
	}
}

private extension ReminderFilter {
	func showsTheSame(as other: ReminderFilter) -> Bool {
		Set(tags.map(Tag.canonical)) == Set(other.tags.map(Tag.canonical)) && isFlagged == other.isFlagged && due == other.due
			&& Set(listIDs) == Set(other.listIDs)
	}
}
