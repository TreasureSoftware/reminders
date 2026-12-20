import Foundation

enum ListOutput {
	private struct Row: Encodable {
		let list: ReminderList

		private enum Key: String, CodingKey {
			case id, name, url, group, incompleteCount
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(list.id, forKey: .id)
			try row.encode(list.name, forKey: .name)
			try row.encode(list.url, forKey: .url)
			try row.encode(list.group.map { ["id": $0.id.uuidString, "name": $0.name, "url": $0.url] }, forKey: .group)
			try row.encode(list.incompleteCount, forKey: .incompleteCount)
		}
	}

	static func text(_ lists: [ReminderList]) -> String {
		lists
			.map { list in
				[list.name, list.group?.name ?? "-", String(list.incompleteCount), list.id.uuidString, list.url]
					.map(singleLine)
					.joined(separator: "\t")
			}
			.joined(separator: "\n")
	}

	static func json(_ lists: [ReminderList]) throws -> String {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
		return String(decoding: try encoder.encode(lists.map(Row.init)), as: UTF8.self)
	}

	private static func singleLine(_ field: String) -> String {
		field.components(separatedBy: CharacterSet.newlines.union(.controlCharacters)).joined(separator: " ")
	}
}
