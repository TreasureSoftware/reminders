import Foundation

enum ReminderChange {
	case planned(title: String, list: ReminderList, parent: Reminder?, section: ReminderSection? = nil, edit: ReminderEdit = ReminderEdit())
	case created(Reminder)
	case deleted([Reminder], dryRun: Bool)
	case moved(Reminder, to: ReminderPlacement?, dryRun: Bool)
	case edited(Reminder, changed: Bool, dryRun: Bool)
	case completion(Bool, of: [Reminder], changed: Set<UUID>, copies: Set<UUID> = [], dryRun: Bool)
}

struct ReminderOutput {
	private struct Row: Encodable {
		let values: Reminder
		let list: ReminderList
		let parentID: UUID?
		let section: ReminderSection?
		let reminder: Reminder?
		let subtaskIDs: [String]

		private enum Key: String, CodingKey {
			case attachments, completed, due, flagged, id, link, list, location, notes, parentID, priority, section, subtaskIDs
			case tags, title, url
			case repeatRule = "repeat"
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(values.attachments.map(AttachmentReference.init), forKey: .attachments)
			try row.encode(values.isCompleted, forKey: .completed)
			try row.encode(values.due?.text, forKey: .due)
			try row.encode(values.isFlagged, forKey: .flagged)
			try row.encode(reminder?.id, forKey: .id)
			try row.encode(values.link, forKey: .link)
			try row.encode(["id": list.id.uuidString, "name": list.name, "url": list.url], forKey: .list)
			try row.encode(values.location, forKey: .location)
			try row.encode(values.notes, forKey: .notes)
			try row.encode(parentID, forKey: .parentID)
			try row.encode(values.priority, forKey: .priority)
			try row.encode(values.repeatRule, forKey: .repeatRule)
			try row.encode(section.map(SectionReference.init), forKey: .section)
			try row.encode(subtaskIDs, forKey: .subtaskIDs)
			try row.encode(values.tags, forKey: .tags)
			try row.encode(values.title, forKey: .title)
			try row.encode(reminder?.url, forKey: .url)
		}

		var fields: [String] {
			[
				values.isCompleted ? "done" : "open", values.title, list.name, section?.name ?? "-", parentID?.uuidString ?? "-",
				reminder?.id.uuidString ?? "-", reminder?.url ?? "-",
			]
		}
	}

	private struct AttachmentReference: Encodable {
		let id: UUID?
		let name: String
		let url: String?

		private enum Key: String, CodingKey {
			case id, name, url
		}

		init(_ attachment: Attachment) {
			id = attachment.id
			name = attachment.name
			url = attachment.url
		}

		func encode(to encoder: any Encoder) throws {
			var row = encoder.container(keyedBy: Key.self)
			try row.encode(id, forKey: .id)
			try row.encode(name, forKey: .name)
			try row.encode(url, forKey: .url)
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

	private struct ChangedRow: Encodable {
		let change: String
		let dryRun: Bool
		let reminder: Row
	}

	private struct CompletionRow: Encodable {
		let change: String
		let changedReminderCount: Int
		let dryRun: Bool
		let reminders: [Row]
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

	func rows(_ shown: [Reminder]) throws -> [some Encodable] {
		try shown.map(row)
	}

	func json(_ shown: [Reminder]) throws -> String {
		try encoded(try rows(shown))
	}

	func json(_ shown: Reminder) throws -> String {
		try encoded(try row(shown))
	}

	func text(_ change: ReminderChange) throws -> String {
		switch change {
		case .planned(let title, let list, let parent, let section, let edit):
			line(["would create"] + (try planned(title, list, parent, section, edit)).fields)
		case .created(let reminder):
			line(["created"] + (try row(reminder)).fields)
		case .deleted(let deleted, let dryRun):
			try deleted
				.map { line([dryRun ? "would delete" : "deleted"] + (try row($0)).fields) }
				.joined(separator: "\n")
		case .moved(let reminder, let target, let dryRun):
			line([target == nil ? "unchanged" : dryRun ? "would move" : "moved"] + (try row(reminder, to: target, dryRun)).fields)
		case .edited(let reminder, let changed, let dryRun):
			line([changed ? dryRun ? "would edit" : "edited" : "unchanged"] + (try row(reminder)).fields)
		case .completion(let completed, let targets, let changed, let copies, let dryRun):
			try targets
				.map { target in
					let verb = completed ? "complete" : "uncomplete"
					let word = if copies.contains(target.id) {
						"completed"
					} else if !changed.contains(target.id) {
						"unchanged"
					} else if dryRun {
						"would \(verb)"
					} else {
						completed && !target.isCompleted ? "advanced" : "\(verb)d"
					}
					return line([word] + (try row(target)).fields)
				}
				.joined(separator: "\n")
		}
	}

	func detail(_ reminder: Reminder) throws -> String {
		let row = try row(reminder)
		let rule = reminder.repeatRule.map { rule in
			rule.frequency.rawValue + (rule.interval == 1 ? "" : ", every \(rule.interval)") + (rule.isCustom ? ", custom" : "")
		}
		let location = reminder.location.map { "\($0.proximity.rawValue) \($0.latitude),\($0.longitude)" }
		let fields = [
			("id", reminder.id.uuidString),
			("url", reminder.url),
			("title", reminder.title),
			("status", reminder.isCompleted ? "done" : "open"),
			("list", row.list.name),
			("section", row.section?.name ?? "-"),
			("parent", reminder.parentID?.uuidString ?? "-"),
			("subtasks", row.subtaskIDs.isEmpty ? "-" : row.subtaskIDs.joined(separator: ", ")),
			("notes", reminder.notes ?? "-"),
			("link", reminder.link ?? "-"),
			("tags", reminder.tags.isEmpty ? "-" : reminder.tags.joined(separator: ", ")),
			("priority", reminder.priority.rawValue),
			("flagged", reminder.isFlagged ? "yes" : "no"),
			("due", reminder.due?.text ?? "-"),
			("repeat", rule ?? "-"),
			("location", location ?? "-"),
		]
		let attachments = reminder.attachments.map { ["attachment", $0.id?.uuidString ?? "-", $0.name, $0.url ?? "-"] }
		return (fields.map { [$0.0, $0.1] } + (attachments.isEmpty ? [["attachment", "-"]] : attachments))
			.map(line)
			.joined(separator: "\n")
	}

	func json(_ change: ReminderChange) throws -> String {
		switch change {
		case .planned(let title, let list, let parent, let section, let edit):
			try encoded(CreateRow(dryRun: true, reminder: try planned(title, list, parent, section, edit)))
		case .created(let reminder):
			try encoded(CreateRow(dryRun: false, reminder: try row(reminder)))
		case .deleted(let deleted, let dryRun):
			try encoded(DeleteRow(dryRun: dryRun, removedReminderCount: deleted.count, reminders: try deleted.map(row)))
		case .moved(let reminder, let target, let dryRun):
			try encoded(
				ChangedRow(change: target == nil ? "none" : "move", dryRun: dryRun, reminder: try row(reminder, to: target, dryRun))
			)
		case .edited(let reminder, let changed, let dryRun):
			try encoded(ChangedRow(change: changed ? "edit" : "none", dryRun: dryRun, reminder: try row(reminder)))
		case .completion(let completed, let targets, let changed, _, let dryRun):
			try encoded(
				CompletionRow(
					change: changed.isEmpty ? "none" : completed ? "complete" : "uncomplete",
					changedReminderCount: changed.count,
					dryRun: dryRun,
					reminders: try targets.map(row)
				)
			)
		}
	}

	private func row(_ reminder: Reminder, to target: ReminderPlacement?, _ dryRun: Bool) throws -> Row {
		let current = try row(reminder)
		guard dryRun, let target else { return current }
		return Row(
			values: current.values,
			list: target.list,
			parentID: target.parent?.id,
			section: target.section ?? target.parent.flatMap { section(of: $0.id) },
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
			values: reminder,
			list: list,
			parentID: reminder.parentID,
			section: section(of: reminder.id),
			reminder: reminder,
			subtaskIDs: Reminder.outline(of: reminders.filter { $0.parentID == reminder.id }).map(\.id.uuidString)
		)
	}

	private func planned(
		_ title: String,
		_ list: ReminderList,
		_ parent: Reminder?,
		_ section: ReminderSection?,
		_ edit: ReminderEdit
	) throws -> Row {
		Row(
			values: try Reminder.draft(titled: title, in: list.id, under: parent?.id).applying(edit),
			list: list,
			parentID: parent?.id,
			section: section ?? parent.flatMap { self.section(of: $0.id) },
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
