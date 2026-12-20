import Foundation

enum ReminderChange {
	case planned(title: String, list: ReminderList, parent: Reminder?)
	case created(Reminder)
	case deleted([Reminder], dryRun: Bool)
}

struct ReminderOutput {
	private struct Row: Encodable {
		let title: String
		let list: ReminderList
		let parentID: UUID?
		let isCompleted: Bool
		let reminder: Reminder?
		let subtaskIDs: [String]

		private enum Key: String, CodingKey {
			case completed, id, list, parentID, subtaskIDs, title, url
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(isCompleted, forKey: .completed)
			try row.encode(reminder?.id, forKey: .id)
			try row.encode(["id": list.id.uuidString, "name": list.name, "url": list.url], forKey: .list)
			try row.encode(parentID, forKey: .parentID)
			try row.encode(subtaskIDs, forKey: .subtaskIDs)
			try row.encode(title, forKey: .title)
			try row.encode(reminder?.url, forKey: .url)
		}

		var fields: [String] {
			[
				isCompleted ? "done" : "open", title, list.name, parentID?.uuidString ?? "-",
				reminder?.id.uuidString ?? "-", reminder?.url ?? "-",
			]
		}
	}

	private struct CreateRow: Encodable {
		let change = "create"
		let dryRun: Bool
		let reminder: Row
	}

	private struct DeleteRow: Encodable {
		let change = "delete"
		let dryRun: Bool
		let removedReminderCount: Int
		let reminders: [Row]
	}

	let lists: [ReminderList]
	let reminders: [Reminder]

	func text(_ shown: [Reminder]) throws -> String {
		try shown.map { line(try row($0).fields) }.joined(separator: "\n")
	}

	func json(_ shown: [Reminder]) throws -> String {
		try encoded(try shown.map(row))
	}

	func json(_ shown: Reminder) throws -> String {
		try encoded(try row(shown))
	}

	func text(_ change: ReminderChange) throws -> String {
		switch change {
		case .planned(let title, let list, let parent):
			line(["would create"] + planned(title, list, parent).fields)
		case .created(let reminder):
			line(["created"] + (try row(reminder)).fields)
		case .deleted(let deleted, let dryRun):
			try deleted
				.map { line([dryRun ? "would delete" : "deleted"] + (try row($0)).fields) }
				.joined(separator: "\n")
		}
	}

	func json(_ change: ReminderChange) throws -> String {
		switch change {
		case .planned(let title, let list, let parent):
			try encoded(CreateRow(dryRun: true, reminder: planned(title, list, parent)))
		case .created(let reminder):
			try encoded(CreateRow(dryRun: false, reminder: try row(reminder)))
		case .deleted(let deleted, let dryRun):
			try encoded(DeleteRow(dryRun: dryRun, removedReminderCount: deleted.count, reminders: try deleted.map(row)))
		}
	}

	private func row(_ reminder: Reminder) throws -> Row {
		guard let list = lists.first(where: { $0.id == reminder.listID }) else {
			throw ReminderStoreError(detail: "a reminder is in a list that the result does not have")
		}
		return Row(
			title: reminder.title,
			list: list,
			parentID: reminder.parentID,
			isCompleted: reminder.isCompleted,
			reminder: reminder,
			subtaskIDs: Reminder.outline(of: reminders.filter { $0.parentID == reminder.id }).map(\.id.uuidString)
		)
	}

	private func planned(_ title: String, _ list: ReminderList, _ parent: Reminder?) -> Row {
		Row(title: title, list: list, parentID: parent?.id, isCompleted: false, reminder: nil, subtaskIDs: [])
	}

	private func line(_ fields: [String]) -> String {
		fields.map(ListOutput.singleLine).joined(separator: "\t")
	}

	private func encoded(_ value: some Encodable) throws -> String {
		try ListOutput.encoded(value)
	}
}
