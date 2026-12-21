import AppKit
import Testing

private let selected = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!

private final class Node: AccessibilityNode {
	let role: String?
	let identifier: String?
	var children: [Node]
	var selectedRows: [Node]?
	weak var parent: Node?
	weak var window: Node?

	init(_ role: String, identifier: String? = nil, _ children: [Node] = []) {
		self.role = role
		self.identifier = identifier
		self.children = children
	}

	func adopt(in window: Node) {
		self.window = window
		for child in children {
			child.parent = self
			child.adopt(in: window)
		}
	}

	var cell: Node { children[0] }

	static func == (left: Node, right: Node) -> Bool {
		left === right
	}
}

private func row(group identifier: String?, field: String) -> Node {
	Node("AXRow", [
		Node("AXCell", [
			Node("AXGroup", identifier: identifier, [
				Node("AXUnknown", identifier: "_NS:92"),
				Node("AXTextField", identifier: field),
				Node("AXButton"),
			]),
		]),
	])
}

private func reminderRow() -> Node {
	row(group: "TTRMRemindersListCellView", field: "_NS:31")
}

private final class Screen {
	let listRow = row(group: nil, field: "_NS:31")
	let header = row(group: "TTRMRemindersListCellView", field: "_NS:11")
	let first = reminderRow()
	let second = reminderRow()
	let button = Node("AXButton")
	let sidebar: Node
	let list: Node
	let window: Node
	let otherWindow = Node("AXWindow")

	init() {
		sidebar = Node("AXOutline", [listRow])
		list = Node("AXOutline", [header, first, second])
		window = Node("AXWindow", [sidebar, list, button])
		window.adopt(in: window)
		sidebar.selectedRows = [listRow]
		list.selectedRows = [first]
	}
}

enum EligibleFocus: CaseIterable {
	case outline, row, cell

	fileprivate func element(_ screen: Screen) -> Node {
		switch self {
		case .outline: screen.list
		case .row: screen.first
		case .cell: screen.first.cell
		}
	}
}

enum IneligibleFocus: CaseIterable {
	case noFocus, noWindow, otherWindow, sidebar, editedTitle, button, sectionHeader, nothingSelected, unknownSelection
	case unknownCell, reminderAndHeader, twoReminders

	var error: SelectionError {
		self == .twoReminders ? .severalReminders(2) : .noReminderSelected
	}

	fileprivate func focus(_ screen: Screen) -> (element: Node?, window: Node?) {
		switch self {
		case .noFocus: return (nil, screen.window)
		case .noWindow: return (screen.list, nil)
		case .otherWindow: return (screen.list, screen.otherWindow)
		case .sidebar: return (screen.sidebar, screen.window)
		case .editedTitle: return (screen.first.cell.children[0].children[1], screen.window)
		case .button: return (screen.button, screen.window)
		case .sectionHeader: screen.list.selectedRows = [screen.header]
		case .nothingSelected: screen.list.selectedRows = []
		case .unknownSelection: screen.list.selectedRows = nil
		case .unknownCell: screen.list.selectedRows = [screen.listRow]
		case .reminderAndHeader: screen.list.selectedRows = [screen.first, screen.header]
		case .twoReminders: screen.list.selectedRows = [screen.first, screen.second]
		}
		return (screen.list, screen.window)
	}
}

private final class Run {
	let pasteboard = NSPasteboard.withUniqueName()
	let screen = Screen()
	var locked = false
	var focus: (element: Node?, window: Node?)
	var hasMenuItem = true
	var delivers = true
	var whileLookingUp: () -> Void = {}
	private(set) var lookups = 0
	private(set) var presses = 0
	private(set) var posts = 0
	private(set) var count = 0

	init() {
		focus = (screen.list, screen.window)
		pasteboard.clearContents()
		pasteboard.setString("synthetic earlier text", forType: .string)
		count = pasteboard.changeCount
	}

	deinit {
		pasteboard.releaseGlobally()
	}

	private func copy() {
		guard delivers else { return }
		let rows = [["reminder": ["objectIDUUID": selected.uuidString]]]
		guard
			let nested = try? PropertyListSerialization.data(fromPropertyList: rows, format: .binary, options: 0),
			let data = try? NSKeyedArchiver.archivedData(withRootObject: [nested] as NSArray, requiringSecureCoding: false)
		else { return }
		pasteboard.clearContents()
		pasteboard.setData(data, forType: ClipboardCopy.reminderType)
	}

	func reader(isTrusted: Bool = true, isRunning: Bool = true) -> SelectionReader<Node> {
		let window = RemindersWindow<Node>(
			focus: { self.focus },
			copyMenuItem: {
				self.lookups += 1
				self.whileLookingUp()
				return self.hasMenuItem ? { self.presses += 1; self.copy() } : nil
			},
			postCopy: {
				self.posts += 1
				self.copy()
			}
		)
		return SelectionReader(
			isTrusted: isTrusted,
			isScreenLocked: { self.locked },
			clipboard: ClipboardCopy(pasteboard: pasteboard, deadline: 0.3, signals: []),
			window: { isRunning ? window : nil }
		)
	}

	var sentNothing: Bool {
		presses == 0 && posts == 0
	}

	var earlierContentIsThere: Bool {
		pasteboard.string(forType: .string) == "synthetic earlier text"
	}
}

struct SelectionTargetTests {
	@Test(arguments: EligibleFocus.allCases)
	func theOneSelectedReminderOfTheFocusedListIsTheTarget(_ focus: EligibleFocus) throws {
		let screen = Screen()

		#expect(try ReminderSelection.row(focused: focus.element(screen), in: screen.window) === screen.first)
	}

	@Test(arguments: IneligibleFocus.allCases)
	func anyOtherFocusSendsNoCopy(_ focus: IneligibleFocus) {
		let run = Run()
		run.focus = focus.focus(run.screen)

		#expect(throws: focus.error) { try run.reader().reminderIDs() }
		#expect(run.lookups == 0)
		#expect(run.sentNothing)
		#expect(run.pasteboard.changeCount == run.count)
	}

	@Test func withoutAccessibilityNothingIsReadOrCopied() {
		let run = Run()

		#expect(throws: SelectionError.accessibilityMissing) { try run.reader(isTrusted: false).reminderIDs() }
		#expect(run.lookups == 0)
		#expect(run.pasteboard.changeCount == run.count)
	}

	@Test func aLockedScreenOrClosedRemindersSendsNoCopy() {
		let run = Run()

		#expect(throws: SelectionError.noReminderSelected) { try run.reader(isRunning: false).reminderIDs() }
		run.locked = true
		#expect(throws: SelectionError.screenLocked) { try run.reader().reminderIDs() }
		#expect(run.lookups == 0)
		#expect(run.sentNothing)
		#expect(run.pasteboard.changeCount == run.count)
	}

	@Test func theMenuItemIsPressedOnceWithNoKeyEvent() throws {
		let run = Run()

		#expect(try run.reader().reminderIDs() == [selected])
		#expect(run.presses == 1)
		#expect(run.posts == 0)
		#expect(run.earlierContentIsThere)
	}

	@Test func theKeyEventIsSentOnceWhenThereIsNoMenuItem() throws {
		let run = Run()
		run.hasMenuItem = false

		#expect(try run.reader().reminderIDs() == [selected])
		#expect(run.posts == 1)
		#expect(run.earlierContentIsThere)
	}

	@Test func aPressThatGivesNothingIsNotFollowedByASecondCopy() {
		let run = Run()
		run.delivers = false

		#expect(throws: SelectionError.noReminderSelected) { try run.reader().reminderIDs() }
		#expect(run.presses == 1)
		#expect(run.posts == 0)
		#expect(run.pasteboard.changeCount == run.count)
	}

	@Test(arguments: [true, false], IneligibleFocus.allCases)
	func aTargetThatIsLostBeforeTheCopyGetsNone(hasMenuItem: Bool, focus: IneligibleFocus) {
		let run = Run()
		run.hasMenuItem = hasMenuItem
		run.whileLookingUp = { run.focus = focus.focus(run.screen) }

		#expect(throws: focus.error) { try run.reader().reminderIDs() }
		#expect(run.sentNothing)
		#expect(run.pasteboard.changeCount == run.count)
	}

	@Test(arguments: [true, false])
	func anotherSelectedReminderBeforeTheCopyGetsNone(hasMenuItem: Bool) {
		let run = Run()
		run.hasMenuItem = hasMenuItem
		run.whileLookingUp = { run.screen.list.selectedRows = [run.screen.second] }

		#expect(throws: SelectionError.noReminderSelected) { try run.reader().reminderIDs() }
		#expect(run.sentNothing)
	}

	@Test func aScreenThatLocksBeforeTheCopyGetsNone() {
		let run = Run()
		run.whileLookingUp = { run.locked = true }

		#expect(throws: SelectionError.screenLocked) { try run.reader().reminderIDs() }
		#expect(run.sentNothing)
	}

	@Test func contentThatAnotherAppWritesBeforeTheCopyStaysAndGetsNone() {
		let run = Run()
		run.whileLookingUp = {
			run.pasteboard.clearContents()
			run.pasteboard.setString("synthetic newer text", forType: .string)
		}

		#expect(throws: SelectionError.clipboardChanged) { try run.reader().reminderIDs() }
		#expect(run.sentNothing)
		#expect(run.pasteboard.string(forType: .string) == "synthetic newer text")
	}

	@Test func theSessionSaysIfTheScreenIsLocked() {
		#expect(ReminderSelection.isScreenLocked(session: nil))
		#expect(ReminderSelection.isScreenLocked(session: ["CGSSessionScreenIsLocked": true]))
		#expect(!ReminderSelection.isScreenLocked(session: [:]))
		#expect(!ReminderSelection.isScreenLocked(session: ["CGSSessionScreenIsLocked": false]))
	}
}
