import Foundation

struct GroupChange {
	let kind: ListChange.Kind
	let dryRun: Bool
	let name: String
	let group: ListGroup?
}

struct SectionChange {
	let kind: ListChange.Kind
	let dryRun: Bool
	let name: String
	let list: ReminderList
	let section: ReminderSection?
}

enum ContainerOutput {
	private struct GroupRow: Encodable {
		let name: String
		let group: ListGroup?

		private enum Key: String, CodingKey {
			case id, lists, name, url
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(group?.group.id, forKey: .id)
			try row.encode((group?.lists ?? []).map(Reference.init), forKey: .lists)
			try row.encode(name, forKey: .name)
			try row.encode(group?.group.url, forKey: .url)
		}
	}

	private struct SectionRow: Encodable {
		let name: String
		let list: ReminderList
		let section: ReminderSection?

		private enum Key: String, CodingKey {
			case id, list, name, url
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(section?.id, forKey: .id)
			try row.encode(Reference(list), forKey: .list)
			try row.encode(name, forKey: .name)
			try row.encode(section?.url, forKey: .url)
		}
	}

	private struct Reference: Encodable {
		let id: UUID
		let name: String
		let url: String

		init(_ list: ReminderList) {
			id = list.id
			name = list.name
			url = list.url
		}
	}

	private struct GroupChangeRow: Encodable {
		let change: String
		let dryRun: Bool
		let group: GroupRow
	}

	private struct SectionChangeRow: Encodable {
		let change: String
		let dryRun: Bool
		let section: SectionRow
	}

	static func text(_ groups: [ListGroup]) -> String {
		groups.map { line(fields(of: $0.group.name, $0)) }.joined(separator: "\n")
	}

	static func rows(_ groups: [ListGroup]) -> [some Encodable] {
		groups.map { GroupRow(name: $0.group.name, group: $0) }
	}

	static func json(_ groups: [ListGroup]) throws -> String {
		try ListOutput.encoded(rows(groups))
	}

	static func text(_ change: GroupChange) -> String {
		line([change.kind.word(dryRun: change.dryRun)] + fields(of: change.name, change.group))
	}

	static func json(_ change: GroupChange) throws -> String {
		try ListOutput.encoded(
			GroupChangeRow(
				change: change.kind.rawValue,
				dryRun: change.dryRun,
				group: GroupRow(name: change.name, group: change.group)
			)
		)
	}

	static func text(_ sections: [ReminderSection], in lists: [ReminderList]) throws -> String {
		try sections
			.map { section in
				line(fields(of: section.name, try list(of: section, in: lists), section))
			}
			.joined(separator: "\n")
	}

	static func rows(_ sections: [ReminderSection], in lists: [ReminderList]) throws -> [some Encodable] {
		try sections.map { SectionRow(name: $0.name, list: try list(of: $0, in: lists), section: $0) }
	}

	static func json(_ sections: [ReminderSection], in lists: [ReminderList]) throws -> String {
		try ListOutput.encoded(rows(sections, in: lists))
	}

	static func text(_ change: SectionChange) -> String {
		line([change.kind.word(dryRun: change.dryRun)] + fields(of: change.name, change.list, change.section))
	}

	static func json(_ change: SectionChange) throws -> String {
		try ListOutput.encoded(
			SectionChangeRow(
				change: change.kind.rawValue,
				dryRun: change.dryRun,
				section: SectionRow(name: change.name, list: change.list, section: change.section)
			)
		)
	}

	private static func list(of section: ReminderSection, in lists: [ReminderList]) throws -> ReminderList {
		guard let list = lists.first(where: { $0.id == section.listID }) else {
			throw ReminderStoreError(detail: "a section is in a list that the result does not have")
		}
		return list
	}

	private static func fields(of name: String, _ group: ListGroup?) -> [String] {
		[
			name, group?.group.id.uuidString ?? "-", group?.group.url ?? "-",
			(group?.lists ?? []).map(\.name).joined(separator: ", "),
		]
	}

	private static func fields(of name: String, _ list: ReminderList, _ section: ReminderSection?) -> [String] {
		[name, list.name, section?.id.uuidString ?? "-", section?.url ?? "-"]
	}

	private static func line(_ fields: [String]) -> String {
		fields.map(ListOutput.singleLine).joined(separator: "\t")
	}
}
