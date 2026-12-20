import ArgumentParser
import Foundation

struct TemplateChange {
	enum Kind: String {
		case create, delete, none
	}

	let kind: Kind
	let dryRun: Bool
	let id: UUID?
	let name: String
	var listID: UUID?
}

enum TemplateOutput {
	private struct Row: Encodable {
		let id: UUID?
		let name: String

		private enum Key: String, CodingKey {
			case id, name
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(id, forKey: .id)
			try row.encode(name, forKey: .name)
		}
	}

	private struct ChangeRow: Encodable {
		let change: String
		let dryRun: Bool
		let listID: UUID?
		let template: Row

		private enum Key: String, CodingKey {
			case change, dryRun, listID, template
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(change, forKey: .change)
			try row.encode(dryRun, forKey: .dryRun)
			try row.encode(listID, forKey: .listID)
			try row.encode(template, forKey: .template)
		}
	}

	static func text(_ templates: [Template]) -> String {
		templates.map { line([$0.name, $0.id.uuidString]) }.joined(separator: "\n")
	}

	static func json(_ templates: [Template]) throws -> String {
		try ListOutput.encoded(templates.map { Row(id: $0.id, name: $0.name) })
	}

	static func text(_ change: TemplateChange) -> String {
		let word = switch change.kind {
		case .create: change.dryRun ? "would create" : "created"
		case .delete: change.dryRun ? "would delete" : "deleted"
		case .none: "unchanged"
		}
		return line([word, change.name, change.id?.uuidString ?? "-", change.listID?.uuidString ?? "-"])
	}

	static func json(_ change: TemplateChange) throws -> String {
		let row = Row(id: change.id, name: change.name)
		return try ListOutput.encoded(
			ChangeRow(change: change.kind.rawValue, dryRun: change.dryRun, listID: change.listID, template: row)
		)
	}

	private static func line(_ fields: [String]) -> String {
		fields.map(ListOutput.singleLine).joined(separator: "\t")
	}
}

extension CommandFailure {
	static func confirmationRequired(deleting template: Template, asJSON: Bool) -> CommandFailure {
		let name = ListOutput.singleLine(template.name)
		return confirmationRequired(
			command: "reminders templates delete \(template.id.uuidString)",
			effect: "templates delete removes the template '\(name)'. The list it came from and the lists made from it stay.",
			asJSON: asJSON
		)
	}
}

private func emit(_ change: TemplateChange, as output: OutputOptions) throws {
	print(output.wantsJSON ? try TemplateOutput.json(change) : TemplateOutput.text(change))
}

struct Templates: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print each template.",
		discussion: """
			With no command, templates prints each template with its ID. A template has no URL that opens it. \
			'reminders lists create NAME --template TEMPLATE' makes a list from a template.
			""",
		subcommands: [Print.self, Create.self, Delete.self],
		defaultSubcommand: Print.self
	)

	struct Print: ParsableCommand {
		static let configuration = CommandConfiguration(abstract: "Print each template.", shouldDisplay: false)

		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let templates = try connect().templates()
				let text = output.wantsJSON ? try TemplateOutput.json(templates) : TemplateOutput.text(templates)
				if !text.isEmpty {
					print(text)
				}
			}
		}
	}

	struct Create: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Create a template from a list. A template that has this name stays as it is.",
			discussion: "The template gets the sections, reminders and subtasks of the list. Completed reminders are left out."
		)

		@Argument(help: "The name of the template.") var name: String
		@Option(help: "The name, ID or URL of the list that the template is made from.") var from: String
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func validate() throws {
			try Lists.requireText(name, of: "template")
			try Lists.requireText(from, of: "list")
		}

		func run() throws {
			try output.reporting {
				let store = try connect()
				let source = try ReminderList.resolve(from, in: Lists.read(from: store))
				let matches = try store.templates().filter { $0.name == name }
				guard matches.count <= 1 else { throw TemplateReferenceError.ambiguous(name, matches) }
				if let existing = matches.first {
					try report(.none, id: existing.id, from: source)
				} else if dryRun {
					try report(.create, id: nil, from: source)
				} else {
					try report(.create, id: create(from: source, store), from: source)
				}
			}
		}

		private func create(from source: ReminderList, _ store: ReminderStore) throws -> UUID {
			let id = try store.createTemplate(named: name, fromListWithID: source.id)
			guard let templates = try? connect().templates(), templates.contains(Template(id: id, name: name)) else {
				throw UnconfirmedChange(detail: "a new read does not show the template")
			}
			return id
		}

		private func report(_ kind: TemplateChange.Kind, id: UUID?, from source: ReminderList) throws {
			try emit(TemplateChange(kind: kind, dryRun: dryRun, id: id, name: name, listID: source.id), as: output)
		}
	}

	struct Delete: ParsableCommand {
		static let configuration = CommandConfiguration(
			abstract: "Delete a template. The lists made from it stay."
		)

		@Argument(help: "The name or ID of the template, or the first 8 or more characters of its ID.") var template: String
		@Flag(help: "Delete the template. With no --yes, nothing is deleted.") var yes = false
		@Flag(help: "Print the change and make no change.") var dryRun = false
		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				let store = try connect()
				let target = try Template.resolve(template, in: store.templates())
				if !dryRun {
					guard yes else {
						throw CommandFailure.confirmationRequired(deleting: target, asJSON: output.wantsJSON)
					}
					try delete(target, store)
				}
				try emit(TemplateChange(kind: .delete, dryRun: dryRun, id: target.id, name: target.name), as: output)
			}
		}

		private func delete(_ target: Template, _ store: ReminderStore) throws {
			try store.deleteTemplate(target)
			guard let templates = try? connect().templates(), !templates.contains(where: { $0.id == target.id }) else {
				throw UnconfirmedChange(detail: "a new read does not show that the template is gone")
			}
		}
	}
}
