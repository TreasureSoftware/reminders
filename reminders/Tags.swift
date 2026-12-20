import ArgumentParser
import Foundation

struct TagChange {
	enum Kind: String {
		case rename, delete, none
	}

	let kind: Kind
	let dryRun: Bool
	let tag: Tag
	var oldName: String? = nil
	let changedReminderCount: Int
}

enum TagOutput {
	private struct Row: Encodable {
		let tag: Tag

		private enum Key: String, CodingKey {
			case id, name, url
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(tag.id, forKey: .id)
			try row.encode(tag.name, forKey: .name)
			try row.encode(tag.url, forKey: .url)
		}
	}

	private struct ChangeRow: Encodable {
		let change: TagChange

		private enum Key: String, CodingKey {
			case change, changedReminderCount, dryRun, oldName, tag
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(change.kind.rawValue, forKey: .change)
			try row.encode(change.changedReminderCount, forKey: .changedReminderCount)
			try row.encode(change.dryRun, forKey: .dryRun)
			try row.encode(change.oldName, forKey: .oldName)
			try row.encode(Row(tag: change.tag), forKey: .tag)
		}
	}

	static func text(_ tags: [Tag]) -> String {
		tags.map { line([$0.name, $0.id?.uuidString ?? "-", $0.url]) }.joined(separator: "\n")
	}

	static func rows(_ tags: [Tag]) -> [some Encodable] {
		tags.map(Row.init)
	}

	static func json(_ tags: [Tag]) throws -> String {
		try ListOutput.encoded(rows(tags))
	}

	static func text(_ change: TagChange) -> String {
		let word = switch change.kind {
		case .rename: change.dryRun ? "would rename" : "renamed"
		case .delete: change.dryRun ? "would delete" : "deleted"
		case .none: "unchanged"
		}
		let names = (change.oldName.map { [$0] } ?? []) + [change.tag.name]
		return line([word] + names + [String(change.changedReminderCount), change.tag.url])
	}

	static func json(_ change: TagChange) throws -> String {
		try ListOutput.encoded(ChangeRow(change: change))
	}

	private static func line(_ fields: [String]) -> String {
		fields.map(ListOutput.singleLine).joined(separator: "\t")
	}
}

private func emit(_ change: TagChange, as output: OutputOptions) throws {
	print(output.wantsJSON ? try TagOutput.json(change) : TagOutput.text(change))
}

private func requireName(_ input: String) throws {
	guard Tag.name(in: input) != nil else {
		throw ValidationError("The name of a tag is one word with no space or comma, such as work.")
	}
}

private func write(_ edits: [(current: Reminder, wanted: Reminder)], in store: ReminderStore) throws {
	guard !edits.isEmpty else { return }
	try store.editReminders(edits)
	let after = try? connect().reminders()
	let isConfirmed = edits.allSatisfy { edit in
		after?.contains { $0.id == edit.current.id && $0.tags == edit.wanted.tags && $0.isCompleted == edit.current.isCompleted }
			?? false
	}
	guard isConfirmed else {
		throw UnconfirmedChange(detail: "a new read does not show the new tags of each reminder")
	}
}

struct Tags: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print each tag.",
		discussion: "With no command, tags prints each tag that Reminders has.",
		subcommands: [Print.self, Rename.self, Delete.self],
		defaultSubcommand: Print.self
	)

	struct Print: ParsableCommand {
		static let configuration = CommandConfiguration(abstract: "Print each tag.", shouldDisplay: false)

		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let tags = try connect().tags()
				let text = output.wantsJSON ? try TagOutput.json(tags) : TagOutput.text(tags)
				if !text.isEmpty {
					print(text)
				}
			}
		}
	}

	struct Rename: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Change the name of a tag on each reminder that has it, also the completed ones."
		)

		@Argument(help: "The name, ID or URL of the tag.") var tag: String
		@Argument(help: "The new name. A tag that has this name takes the reminders.") var name: String
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func validate() throws {
			try requireName(name)
		}

		func run() throws {
			try output.reporting {
				let store = try connect()
				let reminders = try store.reminders()
				let tags = Tag.known(try store.tags(), on: reminders)
				let old = try Tag.resolve(tag, in: tags)
				let new = Tag.spelling(renaming: old, to: name, in: tags)
				let edits = reminders
					.map { (current: $0, wanted: $0.replacingTag(old.name, with: new)) }
					.filter { $0.current != $0.wanted }
				if !dryRun {
					try write(edits, in: store)
				}
				let known = tags.first { Tag.canonical($0.name) == Tag.canonical(new) }
				try emit(
					TagChange(
						kind: edits.isEmpty ? .none : .rename,
						dryRun: dryRun,
						tag: Tag(id: known?.id, name: new),
						oldName: old.name,
						changedReminderCount: edits.count
					),
					as: output
				)
			}
		}
	}

	struct Delete: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Remove a tag from each reminder that has it, also the completed ones. The reminders stay."
		)

		@Argument(help: "The name, ID or URL of the tag.") var tag: String
		@Flag(help: "Delete the tag. With no --yes, nothing is deleted.") var yes = false
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let store = try connect()
				let reminders = try store.reminders()
				let target = try Tag.resolve(tag, in: Tag.known(try store.tags(), on: reminders))
				let edits = reminders
					.filter { $0.carries([target.name]) }
					.map { (current: $0, wanted: $0.replacingTag(target.name, with: nil)) }
				if !dryRun {
					guard yes else {
						throw CommandFailure.confirmationRequired(deleting: target, reminderCount: edits.count, asJSON: output.wantsJSON)
					}
					try write(edits, in: store)
				}
				try emit(
					TagChange(kind: .delete, dryRun: dryRun, tag: target, changedReminderCount: edits.count),
					as: output
				)
			}
		}
	}
}
