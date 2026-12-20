import Foundation

enum ReminderChange {
	case planned(title: String, list: ReminderList, parent: Reminder?, section: ReminderSection? = nil)
	case created(Reminder)
	case deleted([Reminder], dryRun: Bool)
	case moved(Reminder, to: ReminderPlacement?, dryRun: Bool)
}

struct ReminderOutput {
	private struct Row: Encodable {
		let title: String
		let list: ReminderList
		let parentID: UUID?
		let section: ReminderSection?
		let isCompleted: Bool
		let reminder: Reminder?
		let subtaskIDs: [String]

		private enum Key: String, CodingKey {
			case completed, id, list, parentID, section, subtaskIDs, title, url
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(isCompleted, forKey: .completed)
			try row.encode(reminder?.id, forKey: .id)
			try row.encode(["id": list.id.uuidString, "name": list.name, "url": list.url], forKey: .list)
			try row.encode(parentID, forKey: .parentID)
			try row.encode(section.map(SectionReference.init), forKey: .section)
			try row.encode(subtaskIDs, forKey: .subtaskIDs)
			try row.encode(title, forKey: .title)
			try row.encode(reminder?.url, forKey: .url)
		}

		var fields: [String] {
			[
				isCompleted ? "done" : "open", title, list.name, section?.name ?? "-", parentID?.uuidString ?? "-",
				reminder?.id.uuidString ?? "-", reminder?.url ?? "-",
			]
		}
	}

	private struct SectionReference: Encodable {
		let id: UUID
		let name: String
		let url: String

		init(_ section: ReminderSection) {
			id = section.id
			name = section.name
			url = section.url
		}
	}

	private struct LayoutRow: Encodable {
		let reminders: [Row]
		let sections: [SectionReference]
	}

	private struct MoveRow: Encodable {
		let change: String
		let dryRun: Bool
		let reminder: Row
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
	var sections: [ReminderSection] = []
	var sectionIDs: [UUID: UUID] = [:]

	func text(_ parts: [ListSectionLayout.Part]) throws -> String {
		try parts.flatMap { part in
			let header = try part.section.map { section in
				guard let list = lists.first(where: { $0.id == section.listID }) else {
					throw ReminderStoreError(detail: "a section is in a list that the result does not have")
				}
				return line(["section", section.name, list.name, section.id.uuidString, section.url])
			}
			return (header.map { [$0] } ?? []) + (try part.reminders.map { line(try row($0).fields) })
		}
		.joined(separator: "\n")
	}

	func json(_ parts: [ListSectionLayout.Part]) throws -> String {
		try encoded(
			LayoutRow(
				reminders: try parts.flatMap(\.reminders).map(row),
				sections: parts.compactMap(\.section).map(SectionReference.init)
			)
		)
	}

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
		case .planned(let title, let list, let parent, let section):
			line(["would create"] + planned(title, list, parent, section).fields)
		case .created(let reminder):
			line(["created"] + (try row(reminder)).fields)
		case .deleted(let deleted, let dryRun):
			try deleted
				.map { line([dryRun ? "would delete" : "deleted"] + (try row($0)).fields) }
				.joined(separator: "\n")
		case .moved(let reminder, let target, let dryRun):
			line([target == nil ? "unchanged" : dryRun ? "would move" : "moved"] + (try row(reminder, to: target, dryRun)).fields)
		}
	}

	func json(_ change: ReminderChange) throws -> String {
		switch change {
		case .planned(let title, let list, let parent, let section):
			try encoded(CreateRow(dryRun: true, reminder: planned(title, list, parent, section)))
		case .created(let reminder):
			try encoded(CreateRow(dryRun: false, reminder: try row(reminder)))
		case .deleted(let deleted, let dryRun):
			try encoded(DeleteRow(dryRun: dryRun, removedReminderCount: deleted.count, reminders: try deleted.map(row)))
		case .moved(let reminder, let target, let dryRun):
			try encoded(
				MoveRow(change: target == nil ? "none" : "move", dryRun: dryRun, reminder: try row(reminder, to: target, dryRun))
			)
		}
	}

	private func row(_ reminder: Reminder, to target: ReminderPlacement?, _ dryRun: Bool) throws -> Row {
		let current = try row(reminder)
		guard dryRun, let target else { return current }
		return Row(
			title: current.title,
			list: target.list,
			parentID: target.parent?.id,
			section: target.section ?? target.parent.flatMap { section(of: $0.id) },
			isCompleted: current.isCompleted,
			reminder: reminder,
			subtaskIDs: current.subtaskIDs
		)
	}

	private func section(of reminderID: UUID) -> ReminderSection? {
		sections.first { $0.id == sectionIDs[reminderID] }
	}

	private func row(_ reminder: Reminder) throws -> Row {
		guard let list = lists.first(where: { $0.id == reminder.listID }) else {
			throw ReminderStoreError(detail: "a reminder is in a list that the result does not have")
		}
		return Row(
			title: reminder.title,
			list: list,
			parentID: reminder.parentID,
			section: section(of: reminder.id),
			isCompleted: reminder.isCompleted,
			reminder: reminder,
			subtaskIDs: Reminder.outline(of: reminders.filter { $0.parentID == reminder.id }).map(\.id.uuidString)
		)
	}

	private func planned(_ title: String, _ list: ReminderList, _ parent: Reminder?, _ section: ReminderSection?) -> Row {
		Row(
			title: title,
			list: list,
			parentID: parent?.id,
			section: section ?? parent.flatMap { self.section(of: $0.id) },
			isCompleted: false,
			reminder: nil,
			subtaskIDs: []
		)
	}

	private func line(_ fields: [String]) -> String {
		fields.map(ListOutput.singleLine).joined(separator: "\t")
	}

	private func encoded(_ value: some Encodable) throws -> String {
		try ListOutput.encoded(value)
	}
}
