import AppKit
import Carbon.HIToolbox
import Testing

private let first = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
private let second = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

private struct Representation: Equatable {
	let type: String
	let data: Data?
}

private func contents(of pasteboard: NSPasteboard) -> [[Representation]] {
	(pasteboard.pasteboardItems ?? []).map { item in
		item.types.map { Representation(type: $0.rawValue, data: item.data(forType: $0)) }
	}
}

private func item(_ representations: [(String, Data)]) -> NSPasteboardItem {
	let item = NSPasteboardItem()
	for (type, data) in representations {
		item.setData(data, forType: NSPasteboard.PasteboardType(type))
	}
	return item
}

private func replace(_ pasteboard: NSPasteboard, with items: [NSPasteboardItem]) {
	pasteboard.clearContents()
	pasteboard.writeObjects(items)
}

private func text(_ value: String) -> NSPasteboardItem {
	item([("public.utf8-plain-text", Data(value.utf8))])
}

private func archive(_ rows: [[String: Any]]) throws -> Data {
	let related = try PropertyListSerialization.data(fromPropertyList: ["parent": second.uuidString], format: .binary, options: 0)
	let copied = try PropertyListSerialization.data(fromPropertyList: rows, format: .binary, options: 0)
	return try NSKeyedArchiver.archivedData(withRootObject: [related, copied] as NSArray, requiringSecureCoding: false)
}

private func row(_ id: String) -> [String: Any] {
	["reminder": ["objectIDUUID": id]]
}

private func reminderCopy(_ ids: UUID...) throws -> NSPasteboardItem {
	item([
		("com.apple.reminders.reminderCopyPaste", try archive(ids.map { row($0.uuidString) })),
		("public.utf8-plain-text", Data("synthetic title".utf8)),
	])
}

private func clipboard(_ pasteboard: NSPasteboard, deadline: TimeInterval = 0.5) -> ClipboardCopy {
	ClipboardCopy(pasteboard: pasteboard, deadline: deadline, signals: [])
}

private final class Provider: NSObject, NSPasteboardItemDataProvider {
	func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {}
}

enum EarlierContent: CaseIterable {
	case nothing, plainText, imageAndFiles, olderReminderCopy

	fileprivate func items() throws -> [NSPasteboardItem] {
		switch self {
		case .nothing:
			[]
		case .plainText:
			[text("synthetic earlier text")]
		case .imageAndFiles:
			[
				item([("public.png", Data([0x89, 0x50, 0x4E, 0x47, 0, 1, 2, 3])), ("io.decoding.synthetic", Data([0, 255]))]),
				item([("public.file-url", Data("file:///synthetic/one".utf8))]),
				item([("public.file-url", Data("file:///synthetic/two".utf8))]),
			]
		case .olderReminderCopy:
			[try reminderCopy(second)]
		}
	}
}

@Suite(.serialized)
struct SelectionClipboardTests {
	@Test(arguments: EarlierContent.allCases)
	func aCopyGivesTheIDAndPutsTheEarlierContentBack(_ earlier: EarlierContent) throws {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		replace(pasteboard, with: try earlier.items())
		let before = contents(of: pasteboard)

		let ids = try clipboard(pasteboard).reminderIDs { replace(pasteboard, with: [try reminderCopy(first)]) }

		#expect(ids == [first])
		#expect(contents(of: pasteboard) == before)
	}

	@Test(arguments: EarlierContent.allCases)
	func aSelectionThatCopiesNothingIsNoReminderAndWritesNothing(_ earlier: EarlierContent) throws {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		replace(pasteboard, with: try earlier.items())
		let count = pasteboard.changeCount

		#expect(throws: SelectionError.noReminderSelected) {
			try clipboard(pasteboard).reminderIDs {}
		}
		#expect(pasteboard.changeCount == count)
	}

	@Test func contentThatAnotherAppWritesInPlaceOfTheCopyStays() {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		replace(pasteboard, with: [text("synthetic earlier text")])

		#expect(throws: SelectionError.noReminderSelected) {
			try clipboard(pasteboard).reminderIDs { replace(pasteboard, with: [text("synthetic newer text")]) }
		}
		#expect(pasteboard.string(forType: .string) == "synthetic newer text")
	}

	@Test func contentWrittenAfterTheCopyStays() throws {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		replace(pasteboard, with: [text("synthetic earlier text")])
		let earlier = try ClipboardSnapshot.take(of: pasteboard)
		replace(pasteboard, with: [try reminderCopy(first)])
		let copied = pasteboard.changeCount
		replace(pasteboard, with: [text("synthetic newer text")])

		try earlier.restore(to: pasteboard, ifUnchangedSince: copied)
		#expect(pasteboard.string(forType: .string) == "synthetic newer text")

		try earlier.restore(to: pasteboard, ifUnchangedSince: pasteboard.changeCount)
		#expect(pasteboard.string(forType: .string) == "synthetic earlier text")
	}

	@Test(arguments: ["com.apple.pasteboard.promised-file-url", "Apple files promise pasteboard type"])
	func aPromisedFileIsRefusedBeforeTheCopy(type: String) {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		let declared = NSPasteboard.PasteboardType(type)
		pasteboard.declareTypes([declared], owner: nil)
		pasteboard.setData(Data("synthetic".utf8), forType: declared)
		let count = pasteboard.changeCount
		var copied = false
		#expect(pasteboard.types?.isEmpty == false)

		#expect(throws: SelectionError.clipboardNotSaveable) {
			try clipboard(pasteboard).reminderIDs { copied = true }
		}
		#expect(!copied)
		#expect(pasteboard.changeCount == count)
	}

	@Test func aTypeWithNoDataIsRefusedBeforeTheCopy() {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		let provider = Provider()
		let empty = NSPasteboardItem()
		empty.setDataProvider(provider, forTypes: [NSPasteboard.PasteboardType("io.decoding.synthetic")])
		replace(pasteboard, with: [empty])
		var copied = false

		#expect(throws: SelectionError.clipboardNotSaveable) {
			try clipboard(pasteboard).reminderIDs { copied = true }
		}
		#expect(!copied)
		withExtendedLifetime(provider) {}
	}

	@Test func theEarlierContentComesBackWhenTheCopyFails() {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		replace(pasteboard, with: [text("synthetic earlier text")])

		#expect(throws: SelectionError.copyNotSent) {
			try clipboard(pasteboard).reminderIDs {
				replace(pasteboard, with: [try reminderCopy(first)])
				throw SelectionError.copyNotSent
			}
		}
		#expect(pasteboard.string(forType: .string) == "synthetic earlier text")
	}

	@Test func theEarlierContentComesBackWhenTheCopyCannotBeRead() {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		replace(pasteboard, with: [text("synthetic earlier text")])

		#expect(throws: SelectionError.unreadableCopy) {
			try clipboard(pasteboard).reminderIDs {
				replace(pasteboard, with: [item([("com.apple.reminders.reminderCopyPaste", Data([1, 2, 3]))])])
			}
		}
		#expect(pasteboard.string(forType: .string) == "synthetic earlier text")
	}

	@Test func aCopyThatArrivesLaterIsStillRead() throws {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		replace(pasteboard, with: [text("synthetic earlier text")])
		let data = try archive([row(first.uuidString)])
		let name = pasteboard.name

		let ids = try clipboard(pasteboard, deadline: 5).reminderIDs {
			DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
				replace(NSPasteboard(name: name), with: [item([("com.apple.reminders.reminderCopyPaste", data)])])
			}
		}

		#expect(ids == [first])
		#expect(pasteboard.string(forType: .string) == "synthetic earlier text")
	}

	@Test func aSignalDuringTheCopyArrivesAfterTheContentIsBack() throws {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		replace(pasteboard, with: [text("synthetic earlier text")])
		let previous = signal(SIGUSR2) { _ in }
		defer { signal(SIGUSR2, previous) }
		var delivered: [Int32] = []
		var restored = false
		var copy = clipboard(pasteboard)
		copy.signals = [SIGUSR2]
		copy.deliver = { number in
			delivered.append(number)
			restored = pasteboard.string(forType: .string) == "synthetic earlier text"
		}

		_ = try copy.reminderIDs {
			replace(pasteboard, with: [try reminderCopy(first)])
			raise(SIGUSR2)
		}

		#expect(delivered == [SIGUSR2])
		#expect(restored)
	}
}

struct SelectionCommandTests {
	@Test(arguments: [["help", "selection"], ["selection", "--help"]])
	func theHelpNamesTheNeededPermissionAndTheJSONOptions(arguments: [String]) throws {
		let run = try BuiltTool.run(arguments)

		#expect(run.status == 0)
		#expect(run.output.contains("Accessibility"))
		#expect(run.output.contains("--json"))
		#expect(run.output.contains("--format"))
	}

	@Test func theToolNamesSelectionInItsHelp() throws {
		#expect(try BuiltTool.run(["--help"]).output.contains("reminders selection"))
	}

	@Test func anArgumentIsAUsageErrorBeforeAnythingIsRead() throws {
		let run = try BuiltTool.run(["selection", "extra", "--json"])

		#expect(run.status == 1)
		#expect(run.output.isEmpty)
		#expect(run.errorOutput.contains(#""error":"usage""#))
	}
}

struct SelectionReadingTests {
	@Test func readsEachCopiedReminderAndNoRelatedID() throws {
		let third = UUID()
		let copies = [try archive([row(first.uuidString), row(third.uuidString)]), try archive([row(first.uuidString)])]

		#expect(try CopiedReminders.ids(in: copies) == [first, third])
	}

	@Test func refusesACopyWithNoReminderIdentity() throws {
		let copies = [
			[], [Data([1, 2, 3])], [try archive([])], [try archive([row("synthetic")])],
			[try archive([["reminder": [String: String]()]])], [try archive([row(first.uuidString), ["section": "synthetic"]])],
		]
		for data in copies {
			#expect(throws: SelectionError.unreadableCopy) { try CopiedReminders.ids(in: data) }
		}
	}

	@Test func withoutAccessibilityNothingIsReadOrCopied() {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		let count = pasteboard.changeCount
		var looked = false
		let reader = SelectionReader(isTrusted: false, clipboard: clipboard(pasteboard)) {
			looked = true
			return nil
		}

		#expect(throws: SelectionError.accessibilityMissing) { try reader.reminderIDs() }
		#expect(!looked)
		#expect(pasteboard.changeCount == count)
	}

	@Test func nothingIsCopiedWhenRemindersIsClosedOrATitleIsBeingEdited() {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		var copied = false
		let editing = RemindersWindow(isEditingText: { true }, copy: { copied = true })

		for window in [nil, editing] {
			let reader = SelectionReader(isTrusted: true, clipboard: clipboard(pasteboard)) { window }
			#expect(throws: SelectionError.noReminderSelected) { try reader.reminderIDs() }
		}
		#expect(!copied)
	}

	@Test func theReaderCopiesInTheWindowOfReminders() throws {
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		let window = RemindersWindow(isEditingText: { false }) {
			replace(pasteboard, with: [try reminderCopy(first)])
		}

		let reader = SelectionReader(isTrusted: true, clipboard: clipboard(pasteboard)) { window }

		#expect(try reader.reminderIDs() == [first])
	}

	@Test func onlyTextEntryRolesCountAsEditing() {
		#expect(["AXTextField", "AXTextArea", "AXComboBox"].allSatisfy(RemindersWindow.isTextEntry))
		#expect(!["AXOutline", "AXRow", "AXCell", "AXWindow"].contains(where: RemindersWindow.isTextEntry))
	}

	@Test func theCopyIsOneCommandCWithNoOtherModifier() throws {
		let events = try RemindersWindow.copyEvents()

		#expect(events.map(\.type) == [.keyDown, .keyUp])
		#expect(events.allSatisfy { $0.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_C) })
		#expect(events.allSatisfy { $0.flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate]) == .maskCommand })
	}

	@Test func oneCopiedIDNamesTheSelectedReminder() throws {
		let reminders = [first, second].map {
			Reminder(id: $0, title: "synthetic", listID: UUID(), parentID: nil, isCompleted: false, created: .distantPast)
		}

		#expect(try Reminder.selected(among: [second], in: reminders).id == second)
		#expect(throws: SelectionError.severalReminders(2)) { try Reminder.selected(among: [first, second], in: reminders) }
		#expect(throws: SelectionError.noReminderSelected) { try Reminder.selected(among: [], in: reminders) }
		let unknown = UUID()
		#expect(throws: ReminderReferenceError.notFound(unknown.uuidString)) {
			try Reminder.selected(among: [unknown], in: reminders)
		}
	}

	@Test(arguments: [
		(SelectionError.accessibilityMissing, "permission-denied", 3, "Accessibility"),
		(.clipboardDenied, "permission-denied", 3, "Paste from Other Apps"),
		(.noReminderSelected, "not-found", 1, "reminders selection"),
		(.severalReminders(2), "ambiguous", 1, "reminders selection"),
		(.clipboardNotSaveable, "clipboard-not-safe", 4, "reminders selection"),
		(.clipboardNotRestored, "clipboard-not-restored", 4, "Copy it again"),
		(.unreadableCopy, "reminders-error", 4, "Reminders"),
		(.copyNotSent, "reminders-error", 4, "Reminders"),
	])
	func eachFailureHasItsCodeExitAndHint(error: SelectionError, code: String, exit: Int32, hint: String) {
		let failure = CommandFailure(error)

		#expect(failure.code == code)
		#expect(failure.exitCode == exit)
		#expect(failure.hint.contains(hint))
	}
}
