import ArgumentParser

private struct ExportDocument: Encodable {
	let groups: [ListGroup]
	let lists: [ReminderList]
	let sections: [ReminderSection]
	let reminders: [Reminder]
	let tags: [Tag]
	let smartLists: [SmartList]
	let output: ReminderOutput

	private enum Key: String, CodingKey {
		case groups, lists, reminders, sections, smartLists, tags
	}

	func encode(to encoder: any Encoder) throws {
		var document = encoder.container(keyedBy: Key.self)
		try document.encode(ContainerOutput.rows(groups), forKey: .groups)
		try document.encode(ListOutput.rows(lists), forKey: .lists)
		try document.encode(output.rows(reminders), forKey: .reminders)
		try document.encode(ContainerOutput.rows(sections, in: lists), forKey: .sections)
		try document.encode(SmartListOutput.rows(smartLists), forKey: .smartLists)
		try document.encode(TagOutput.rows(tags), forKey: .tags)
	}

	static func read(onlyList reference: String?, from store: ReminderStore) throws -> ExportDocument {
		let lists = try Lists.read(from: store)
		let only = try reference.map { try ReminderList.resolve($0, in: lists) }
		let exported = only.map { [$0] } ?? lists
		let all = try store.reminders()
		let members = exported.flatMap { list in all.filter { $0.listID == list.id } }
		let output = try reminderOutput(showing: members, of: all, in: lists, from: store)
		let reminders = exported.flatMap { list in
			ListSectionLayout.parts(
				of: members.filter { $0.listID == list.id },
				sections: output.sections.filter { $0.listID == list.id },
				sectionIDs: output.sectionIDs
			)
			.flatMap(\.reminders)
		}
		var tags = Tag.known(try store.tags(), on: all)
		if only != nil {
			let carried = Set(reminders.flatMap(\.tags).map(Tag.canonical))
			tags = tags.filter { carried.contains(Tag.canonical($0.name)) }
		}
		return ExportDocument(
			groups: only == nil ? try store.groups() : [],
			lists: exported,
			sections: exported.flatMap { list in output.sections.filter { $0.listID == list.id } },
			reminders: reminders,
			tags: tags,
			smartLists: only == nil ? try store.smartLists() : [],
			output: output
		)
	}
}

struct Export: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print the data of Reminders as one JSON document.",
		discussion: """
			The document has the groups, lists, sections, reminders, tags and custom smart lists. \
			With --list, it has only that list, its sections, its reminders and their tags. \
			The output is always JSON.
			"""
	)

	@Option(help: "Export only this list, by name, ID or URL.") var list: String?
	@OptionGroup var output: OutputOptions

	func run() throws {
		try output.reporting {
			print(try ListOutput.encoded(ExportDocument.read(onlyList: list, from: connect())))
		}
	}
}
