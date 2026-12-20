import AppKit

struct ClipboardSnapshot {
	let changeCount: Int
	private let items: [[(NSPasteboard.PasteboardType, Data)]]

	static func take(of pasteboard: NSPasteboard) throws -> ClipboardSnapshot {
		let changeCount = pasteboard.changeCount
		guard let items = pasteboard.pasteboardItems else { throw SelectionError.clipboardNotSaveable }
		let names = (pasteboard.types ?? []) + items.flatMap(\.types)
		guard !names.contains(where: { $0.rawValue.localizedCaseInsensitiveContains("promise") }) else {
			throw SelectionError.clipboardNotSaveable
		}
		let saved = try items.map { item in
			try item.types.map { type in
				guard let data = item.data(forType: type) else { throw SelectionError.clipboardNotSaveable }
				return (type, data)
			}
		}
		guard pasteboard.changeCount == changeCount else { throw SelectionError.clipboardNotSaveable }
		return ClipboardSnapshot(changeCount: changeCount, items: saved)
	}

	func restore(to pasteboard: NSPasteboard, ifUnchangedSince count: Int) throws {
		let restored = try items.map { representations in
			let item = NSPasteboardItem()
			for (type, data) in representations {
				guard item.setData(data, forType: type) else { throw SelectionError.clipboardNotRestored }
			}
			return item
		}
		guard pasteboard.changeCount == count else { return }
		pasteboard.clearContents()
		guard restored.isEmpty || pasteboard.writeObjects(restored) else { throw SelectionError.clipboardNotRestored }
	}
}

private var heldSignal: Int32 = 0

struct ClipboardCopy {
	static let reminderType = NSPasteboard.PasteboardType("com.apple.reminders.reminderCopyPaste")

	let pasteboard: NSPasteboard
	var deadline: TimeInterval = 3
	var signals: [Int32] = [SIGHUP, SIGINT, SIGQUIT, SIGTERM]
	var deliver: (Int32) -> Void = { raise($0) }

	func reminderIDs(preparing: () throws -> Void = {}, after copy: () throws -> Void) throws -> Set<UUID> {
		guard pasteboard.accessBehavior != .alwaysDeny else { throw SelectionError.clipboardDenied }
		let earlier = try ClipboardSnapshot.take(of: pasteboard)
		try preparing()
		guard pasteboard.changeCount == earlier.changeCount else { throw SelectionError.clipboardChanged }
		let copies = try holdingSignals {
			let outcome = Result {
				try copy()
				waitForReminders(since: earlier.changeCount)
			}
			let copies = try takeBack(earlier)
			try outcome.get()
			return copies
		}
		guard !copies.isEmpty else { throw SelectionError.noReminderSelected }
		return try CopiedReminders.ids(in: copies)
	}

	private func holdsReminders(since count: Int) -> Bool {
		pasteboard.changeCount != count
			&& (pasteboard.types ?? []).contains { $0.rawValue.hasPrefix("com.apple.reminders.") }
	}

	private func waitForReminders(since count: Int) {
		let end = ProcessInfo.processInfo.systemUptime + deadline
		while !holdsReminders(since: count) {
			guard ProcessInfo.processInfo.systemUptime < end else { return }
			Thread.sleep(forTimeInterval: 0.005)
		}
		Thread.sleep(forTimeInterval: 0.1)
	}

	private func takeBack(_ earlier: ClipboardSnapshot) throws -> [Data] {
		let count = pasteboard.changeCount
		guard count != earlier.changeCount else { return [] }
		guard holdsReminders(since: earlier.changeCount) else { throw SelectionError.clipboardChanged }
		let copies = (pasteboard.pasteboardItems ?? []).compactMap { $0.data(forType: Self.reminderType) }
		try earlier.restore(to: pasteboard, ifUnchangedSince: count)
		return copies
	}

	private func holdingSignals<Value>(_ body: () throws -> Value) rethrows -> Value {
		heldSignal = 0
		let previous = signals.map { number in (number, signal(number) { heldSignal = $0 }) }
		defer {
			for (number, handler) in previous {
				signal(number, handler)
			}
			if heldSignal != 0 {
				deliver(heldSignal)
			}
		}
		return try body()
	}
}
