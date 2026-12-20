import Foundation

enum ListOutput {
	private struct Row: Encodable {
		let name: String
		let list: ReminderList?

		private enum Key: String, CodingKey {
			case id, name, url, group, incompleteCount
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(list?.id, forKey: .id)
			try row.encode(name, forKey: .name)
			try row.encode(list?.url, forKey: .url)
			try row.encode(list?.group.map { ["id": $0.id.uuidString, "name": $0.name, "url": $0.url] }, forKey: .group)
			try row.encode(list?.incompleteCount ?? 0, forKey: .incompleteCount)
		}
	}

	private struct ChangeRow: Encodable {
		let change: String
		let dryRun: Bool
		let list: Row
		let removedReminderCount: Int
	}

	static func text(_ lists: [ReminderList]) -> String {
		lists
			.map { line(fields(of: $0.name, $0)) }
			.joined(separator: "\n")
	}

	static func text(_ change: ListChange) -> String {
		let word = switch (change.kind, change.dryRun) {
		case (.none, _): "unchanged"
		case (.create, false): "created"
		case (.create, true): "would create"
		case (.delete, false): "deleted"
		case (.delete, true): "would delete"
		}
		let removed = change.kind == .delete ? [String(change.removedReminderCount)] : []
		return line([word] + fields(of: change.name, change.list) + removed)
	}

	static func json(_ lists: [ReminderList]) throws -> String {
		try encoded(lists.map { Row(name: $0.name, list: $0) })
	}

	static func json(_ change: ListChange) throws -> String {
		try encoded(
			ChangeRow(
				change: change.kind.rawValue,
				dryRun: change.dryRun,
				list: Row(name: change.name, list: change.list),
				removedReminderCount: change.removedReminderCount
			)
		)
	}

	static func singleLine(_ field: String) -> String {
		field.components(separatedBy: CharacterSet.newlines.union(.controlCharacters)).joined(separator: " ")
	}

	private static func fields(of name: String, _ list: ReminderList?) -> [String] {
		[name, list?.group?.name ?? "-", String(list?.incompleteCount ?? 0), list?.id.uuidString ?? "-", list?.url ?? "-"]
	}

	private static func line(_ fields: [String]) -> String {
		fields.map(singleLine).joined(separator: "\t")
	}

	private static func encoded(_ value: some Encodable) throws -> String {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
		return String(decoding: try encoder.encode(value), as: UTF8.self)
	}
}
