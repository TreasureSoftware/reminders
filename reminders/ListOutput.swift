import Foundation

enum ListOutput {
	private struct Row: Encodable {
		let name: String
		let list: ReminderList?
		var group: ReminderGroup?

		private enum Key: String, CodingKey {
			case id, name, url, group, incompleteCount
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(list?.id, forKey: .id)
			try row.encode(name, forKey: .name)
			try row.encode(list?.url, forKey: .url)
			let group = list?.group ?? group
			try row.encode(group.map { ["id": $0.id.uuidString, "name": $0.name, "url": $0.url] }, forKey: .group)
			try row.encode(list?.incompleteCount ?? 0, forKey: .incompleteCount)
		}
	}

	private struct ChangeRow: Encodable {
		let change: String
		let dryRun: Bool
		let list: Row
		let removedReminderCount: Int
		let template: [String: String]?
	}

	static func text(_ lists: [ReminderList]) -> String {
		lists
			.map { line(fields(of: $0.name, $0)) }
			.joined(separator: "\n")
	}

	static func text(_ change: ListChange) -> String {
		let removed = change.kind == .delete ? [String(change.removedReminderCount)] : []
		let word = change.kind.word(dryRun: change.dryRun)
		let template = change.template.map { [$0.id.uuidString] } ?? []
		return line([word] + fields(of: change.name, change.list, group: change.group) + removed + template)
	}

	static func rows(_ lists: [ReminderList]) -> [some Encodable] {
		lists.map { Row(name: $0.name, list: $0) }
	}

	static func json(_ lists: [ReminderList]) throws -> String {
		try encoded(rows(lists))
	}

	static func json(_ change: ListChange) throws -> String {
		try encoded(
			ChangeRow(
				change: change.kind.rawValue,
				dryRun: change.dryRun,
				list: Row(name: change.name, list: change.list, group: change.group),
				removedReminderCount: change.removedReminderCount,
				template: change.template.map { ["id": $0.id.uuidString, "name": $0.name] }
			)
		)
	}

	static func singleLine(_ field: String) -> String {
		field.components(separatedBy: CharacterSet.newlines.union(.controlCharacters)).joined(separator: " ")
	}

	private static func fields(of name: String, _ list: ReminderList?, group: ReminderGroup? = nil) -> [String] {
		let groupName = (list?.group ?? group)?.name ?? "-"
		return [name, groupName, String(list?.incompleteCount ?? 0), list?.id.uuidString ?? "-", list?.url ?? "-"]
	}

	private static func line(_ fields: [String]) -> String {
		fields.map(singleLine).joined(separator: "\t")
	}

	static func encoded(_ value: some Encodable) throws -> String {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
		return String(decoding: try encoder.encode(value), as: UTF8.self)
	}
}
