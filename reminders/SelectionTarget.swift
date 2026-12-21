import AppKit
import ApplicationServices

protocol AccessibilityNode: Equatable {
	var role: String? { get }
	var identifier: String? { get }
	var parent: Self? { get }
	var window: Self? { get }
	var children: [Self] { get }
	var selectedRows: [Self]? { get }
}

struct RemindersWindow<Node: AccessibilityNode> {
	let focus: () -> (element: Node?, window: Node?)
	let copyMenuItem: () -> (() -> Void)?
	let postCopy: () throws -> Void
}

enum ReminderSelection {
	static func row<Node: AccessibilityNode>(focused: Node?, in window: Node?) throws -> Node {
		guard let focused, let window, focused.window == window, let list = list(holding: focused) else {
			throw SelectionError.noReminderSelected
		}
		let rows = list.selectedRows ?? []
		guard !rows.isEmpty, rows.allSatisfy(isReminder) else { throw SelectionError.noReminderSelected }
		guard rows.count == 1 else { throw SelectionError.severalReminders(rows.count) }
		return rows[0]
	}

	static func isScreenLocked(session: [String: Any]?) -> Bool {
		guard let session else { return true }
		return session["CGSSessionScreenIsLocked"] as? Bool == true
	}

	private static func list<Node: AccessibilityNode>(holding node: Node) -> Node? {
		switch node.role {
		case kAXOutlineRole: node
		case kAXRowRole, kAXCellRole: node.parent.flatMap(list)
		default: nil
		}
	}

	private static func isReminder<Node: AccessibilityNode>(_ row: Node) -> Bool {
		row.role == kAXRowRole && row.children.contains { cell in
			cell.role == kAXCellRole && holdsReminderView(cell)
		}
	}

	private static func holdsReminderView<Node: AccessibilityNode>(_ node: Node) -> Bool {
		node.identifier == "TTRMRemindersListCellView" && holdsTitleField(node) || node.children.contains(where: holdsReminderView)
	}

	private static func holdsTitleField<Node: AccessibilityNode>(_ node: Node) -> Bool {
		node.role == kAXTextFieldRole && node.identifier == "_NS:31" || node.children.contains(where: holdsTitleField)
	}
}

struct AXNode: AccessibilityNode {
	let element: AXUIElement

	var role: String? { attribute(kAXRoleAttribute) as? String }
	var identifier: String? { attribute(kAXIdentifierAttribute) as? String }
	var parent: AXNode? { node(kAXParentAttribute) }
	var window: AXNode? { node(kAXWindowAttribute) }
	var children: [AXNode] { nodes(kAXChildrenAttribute) ?? [] }
	var selectedRows: [AXNode]? { nodes(kAXSelectedRowsAttribute) }

	static func == (left: AXNode, right: AXNode) -> Bool {
		CFEqual(left.element, right.element)
	}

	func enabledCopyMenuItem() -> AXNode? {
		let items = (node(kAXMenuBarAttribute)?.children ?? []).flatMap(\.children).flatMap(\.children)
		return items.first { item in
			item.attribute(kAXMenuItemCmdCharAttribute) as? String == "C"
				&& item.attribute(kAXMenuItemCmdModifiersAttribute) as? Int == 0
				&& item.attribute(kAXEnabledAttribute) as? Bool == true
		}
	}

	func node(_ name: String) -> AXNode? {
		guard let value = attribute(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
		return AXNode(element: value as! AXUIElement)
	}

	private func nodes(_ name: String) -> [AXNode]? {
		(attribute(name) as? [AXUIElement])?.map { AXNode(element: $0) }
	}

	private func attribute(_ name: String) -> CFTypeRef? {
		var value: CFTypeRef?
		return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
	}
}

extension RemindersWindow where Node == AXNode {
	static func ofRunningReminders() -> RemindersWindow? {
		let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.reminders")
		guard let reminders = running.first else { return nil }
		AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 2)
		let application = AXNode(element: AXUIElementCreateApplication(reminders.processIdentifier))
		return RemindersWindow(
			focus: { (application.node(kAXFocusedUIElementAttribute), application.node(kAXFocusedWindowAttribute)) },
			copyMenuItem: {
				application.enabledCopyMenuItem().map { item in
					{ _ = AXUIElementPerformAction(item.element, kAXPressAction as CFString) }
				}
			},
			postCopy: {
				let earlier = NSWorkspace.shared.frontmostApplication
				defer { earlier.map(bringToFront) }
				bringToFront(reminders)
				let end = ProcessInfo.processInfo.systemUptime + 2
				var item = application.enabledCopyMenuItem()
				while item == nil && ProcessInfo.processInfo.systemUptime < end {
					Thread.sleep(forTimeInterval: 0.01)
					item = application.enabledCopyMenuItem()
				}
				guard let item else { throw SelectionError.copyNotSent }
				_ = AXUIElementPerformAction(item.element, kAXPressAction as CFString)
			}
		)
	}

	private static func bringToFront(_ app: NSRunningApplication) {
		guard let url = app.bundleURL else { return }
		let configuration = NSWorkspace.OpenConfiguration()
		configuration.activates = true
		let done = DispatchSemaphore(value: 0)
		NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in done.signal() }
		_ = done.wait(timeout: .now() + 1)
	}
}

extension SelectionReader where Node == AXNode {
	static func live() -> SelectionReader {
		let prompting = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
		return SelectionReader(
			isTrusted: AXIsProcessTrustedWithOptions(prompting),
			isScreenLocked: {
				ReminderSelection.isScreenLocked(session: CGSessionCopyCurrentDictionary() as? [String: Any])
			},
			clipboard: ClipboardCopy(pasteboard: .general),
			window: RemindersWindow<AXNode>.ofRunningReminders
		)
	}
}
