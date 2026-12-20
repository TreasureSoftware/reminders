import ArgumentParser
import Foundation

struct AttachmentChange {
	enum Kind: String {
		case save, delete
	}

	let kind: Kind
	let dryRun: Bool
	let target: AttachmentTarget
	var path: String? = nil
}

enum AttachmentOutput {
	private struct Row: Encodable {
		let id: UUID?
		let name: String
		let reminderID: UUID
		let url: String?

		init(_ target: AttachmentTarget) {
			id = target.attachment.id
			name = target.attachment.name
			reminderID = target.reminder.id
			url = target.attachment.url
		}
	}

	private struct ChangeRow: Encodable {
		let attachment: Row
		let change: String
		let dryRun: Bool
		let path: String?

		private enum Key: String, CodingKey {
			case attachment, change, dryRun, path
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(attachment, forKey: .attachment)
			try row.encode(change, forKey: .change)
			try row.encode(dryRun, forKey: .dryRun)
			try row.encode(path, forKey: .path)
		}
	}

	static func text(_ targets: [AttachmentTarget]) -> String {
		targets.map { line(fields(of: $0)) }.joined(separator: "\n")
	}

	static func json(_ targets: [AttachmentTarget]) throws -> String {
		try ListOutput.encoded(targets.map(Row.init))
	}

	static func text(_ change: AttachmentChange) -> String {
		let word = switch change.kind {
		case .save: change.dryRun ? "would save" : "saved"
		case .delete: change.dryRun ? "would delete" : "deleted"
		}
		return line([word] + fields(of: change.target) + (change.path.map { [$0] } ?? []))
	}

	static func json(_ change: AttachmentChange) throws -> String {
		try ListOutput.encoded(
			ChangeRow(attachment: Row(change.target), change: change.kind.rawValue, dryRun: change.dryRun, path: change.path)
		)
	}

	private static func fields(of target: AttachmentTarget) -> [String] {
		let attachment = target.attachment
		return [attachment.name, attachment.id?.uuidString ?? "-", target.reminder.id.uuidString, attachment.url ?? "-"]
	}

	private static func line(_ fields: [String]) -> String {
		fields.map(ListOutput.singleLine).joined(separator: "\t")
	}
}

private func emit(_ change: AttachmentChange, as output: OutputOptions) throws {
	print(output.wantsJSON ? try AttachmentOutput.json(change) : AttachmentOutput.text(change))
}

struct Attachments: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print, save or delete the attachments of reminders.",
		discussion: """
			With no command, attachments prints each attachment with its file name, ID, reminder ID and URL. \
			'reminders add' and 'reminders edit' attach an image with --attach FILE.
			""",
		subcommands: [Print.self, Save.self, Delete.self],
		defaultSubcommand: Print.self
	)

	struct Print: ParsableCommand {
		static let configuration = CommandConfiguration(abstract: "Print each attachment.", shouldDisplay: false)

		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let targets = Attachment.targets(in: try connect().reminders())
				let text = output.wantsJSON ? try AttachmentOutput.json(targets) : AttachmentOutput.text(targets)
				if !text.isEmpty {
					print(text)
				}
			}
		}
	}

	struct Save: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Save the file of an attachment into a folder. A file that is there stays as it is."
		)

		@Argument(help: "The ID or URL of the attachment, or the first 8 or more characters of its ID.")
		var attachment: String
		@Option(help: "The folder that gets the file. No part of its path can be a link.") var to: String
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let target = try Attachment.resolve(attachment, in: connect().reminders())
				let path = dryRun
					? try AttachmentFiles.destination(for: target.attachment, in: to)
					: try AttachmentFiles.save(target.attachment, to: to)
				try emit(AttachmentChange(kind: .save, dryRun: dryRun, target: target, path: path), as: output)
			}
		}
	}

	struct Delete: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Delete an attachment. Its reminder stays."
		)

		@Argument(help: "The ID or URL of the attachment, or the first 8 or more characters of its ID.")
		var attachment: String
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let store = try connect()
				let target = try Attachment.resolve(attachment, in: store.reminders())
				if !dryRun {
					try delete(target, store)
				}
				try emit(AttachmentChange(kind: .delete, dryRun: dryRun, target: target), as: output)
			}
		}

		private func delete(_ target: AttachmentTarget, _ store: ReminderStore) throws {
			let current = target.reminder
			var wanted = current
			wanted.attachments.removeAll { $0.id == target.attachment.id }
			try store.editReminder(current, to: wanted)
			guard let after = try? connect().reminders(), let edited = after.first(where: { $0.id == current.id }),
				edited.hasTheFields(of: wanted), edited.listID == current.listID, edited.parentID == current.parentID,
				edited.isCompleted == current.isCompleted
			else {
				throw UnconfirmedChange(detail: "a new read does not show the reminder without the attachment")
			}
		}
	}
}
