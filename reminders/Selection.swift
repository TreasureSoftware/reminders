import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum SelectionError: Error, Equatable {
	case accessibilityMissing
	case clipboardDenied
	case noReminderSelected
	case severalReminders(Int)
	case clipboardNotSaveable
	case clipboardNotRestored
	case unreadableCopy
	case copyNotSent
}

struct RemindersWindow {
	let isEditingText: () -> Bool
	let copy: () throws -> Void

	static func ofRunningReminders() -> RemindersWindow? {
		let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.reminders")
		guard let process = running.first?.processIdentifier else { return nil }
		AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 2)
		let application = AXUIElementCreateApplication(process)
		return RemindersWindow(
			isEditingText: {
				let focused = element(kAXFocusedUIElementAttribute, of: application)
				let role = focused.flatMap { attribute(kAXRoleAttribute, of: $0) as? String }
				return role.map(isTextEntry) ?? false
			},
			copy: {
				if !pressCopyItem(of: application) {
					try copyEvents().forEach { $0.postToPid(process) }
				}
			}
		)
	}

	static func isTextEntry(role: String) -> Bool {
		[kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role)
	}

	static func copyEvents() throws -> [CGEvent] {
		try [true, false].map { isDown in
			guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: isDown) else {
				throw SelectionError.copyNotSent
			}
			event.flags = .maskCommand
			return event
		}
	}

	private static func pressCopyItem(of application: AXUIElement) -> Bool {
		guard let menuBar = element(kAXMenuBarAttribute, of: application) else { return false }
		let items = children(of: menuBar).flatMap(children).flatMap(children)
		let copyItem = items.first { item in
			attribute(kAXMenuItemCmdCharAttribute, of: item) as? String == "C"
				&& attribute(kAXMenuItemCmdModifiersAttribute, of: item) as? Int == 0
				&& attribute(kAXEnabledAttribute, of: item) as? Bool == true
		}
		guard let copyItem else { return false }
		return AXUIElementPerformAction(copyItem, kAXPressAction as CFString) == .success
	}

	private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
		var value: CFTypeRef?
		return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
	}

	private static func element(_ name: String, of element: AXUIElement) -> AXUIElement? {
		guard let value = attribute(name, of: element), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
		return (value as! AXUIElement)
	}

	private static func children(of element: AXUIElement) -> [AXUIElement] {
		attribute(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? []
	}
}

struct SelectionReader {
	let isTrusted: Bool
	let clipboard: ClipboardCopy
	let window: () -> RemindersWindow?

	static func live() -> SelectionReader {
		let prompting = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
		return SelectionReader(
			isTrusted: AXIsProcessTrustedWithOptions(prompting),
			clipboard: ClipboardCopy(pasteboard: .general),
			window: RemindersWindow.ofRunningReminders
		)
	}

	func reminderIDs() throws -> Set<UUID> {
		guard isTrusted else { throw SelectionError.accessibilityMissing }
		guard let window = window(), !window.isEditingText() else { throw SelectionError.noReminderSelected }
		return try clipboard.reminderIDs(after: window.copy)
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
