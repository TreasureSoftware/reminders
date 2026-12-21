import Foundation

enum SelectionError: Error, Equatable {
	case accessibilityMissing
	case clipboardDenied
	case noReminderSelected
	case severalReminders(Int)
	case clipboardNotSaveable
	case clipboardNotRestored
	case unreadableCopy
	case copyNotSent
	case copyNotReceived
	case screenLocked
	case clipboardChanged
}

struct SelectionReader<Node: AccessibilityNode> {
	let isTrusted: Bool
	let isScreenLocked: () -> Bool
	let clipboard: ClipboardCopy
	let window: () -> RemindersWindow<Node>?

	func reminderIDs() throws -> Set<UUID> {
		guard isTrusted else { throw SelectionError.accessibilityMissing }
		guard let window = window() else { throw SelectionError.noReminderSelected }
		let row = try selectedRow(in: window)
		var press: (() -> Void)?
		return try clipboard.reminderIDs(preparing: {
			press = window.copyMenuItem()
			guard try selectedRow(in: window) == row else { throw SelectionError.noReminderSelected }
		}, after: {
			if let press {
				press()
			} else {
				try window.postCopy()
			}
		})
	}

	private func selectedRow(in window: RemindersWindow<Node>) throws -> Node {
		guard !isScreenLocked() else { throw SelectionError.screenLocked }
		let focus = window.focus()
		return try ReminderSelection.row(focused: focus.element, in: focus.window)
	}
}

enum CopiedReminders {
	static func ids(in copies: [Data]) throws -> Set<UUID> {
		guard !copies.isEmpty else { throw SelectionError.unreadableCopy }
		return try copies.reduce(into: []) { found, copy in
			found.formUnion(try ids(in: copy))
		}
	}

	private static func ids(in copy: Data) throws -> [UUID] {
		let archive = propertyList(copy) as? [String: Any]
		let nested = (archive?["$objects"] as? [Any] ?? []).compactMap { $0 as? Data }
		let rows = nested
			.compactMap { propertyList($0) as? [[String: Any]] }
			.filter { $0.contains { $0["reminder"] != nil } }
			.flatMap { $0 }
		let ids = rows.compactMap { row in
			((row["reminder"] as? [String: Any])?["objectIDUUID"] as? String).flatMap(UUID.init)
		}
		guard !rows.isEmpty, ids.count == rows.count else { throw SelectionError.unreadableCopy }
		return ids
	}

	private static func propertyList(_ data: Data) -> Any? {
		try? PropertyListSerialization.propertyList(from: data, format: nil)
	}
}

extension Reminder {
	static func selected(among ids: Set<UUID>, in reminders: [Reminder]) throws -> Reminder {
		guard let id = ids.first else { throw SelectionError.noReminderSelected }
		guard ids.count == 1 else { throw SelectionError.severalReminders(ids.count) }
		guard let reminder = reminders.first(where: { $0.id == id }) else {
			throw ReminderReferenceError.notFound(id.uuidString)
		}
		return reminder
	}
}
