import ArgumentParser
import Foundation
import Testing

private func id(_ digit: Character) -> UUID {
	UUID(uuidString: "\(String(repeating: digit, count: 8))-1111-4111-8111-111111111111")!
}

private let work = ReminderList(id: id("A"), name: "Work", group: nil, incompleteCount: 3)
private let home = ReminderList(id: id("B"), name: "Home", group: nil, incompleteCount: 0)

private func reminder(
	_ digit: Character,
	_ title: String,
	list: ReminderList = work,
	parent: Character? = nil,
	completed: Bool = false,
	at seconds: TimeInterval
) -> Reminder {
	Reminder(
		id: id(digit),
		title: title,
		listID: list.id,
		parentID: parent.map(id),
		isCompleted: completed,
		created: Date(timeIntervalSince1970: seconds)
	)
}

private let parent = reminder("1", "Plan", at: 10)
private let child = reminder("2", "Draft", parent: "1", at: 30)
private let secondChild = reminder("3", "Send", parent: "1", completed: true, at: 40)
private let sibling = reminder("4", "Call", at: 20)
private let all = [sibling, secondChild, child, parent]

private let listURL = "x-apple-reminderkit://REMCDList/\(work.id.uuidString)/contents"
private let listJSON = #"{"id":"\#(work.id.uuidString)","name":"Work","url":"\#(listURL)"}"#

private func url(_ reminder: Reminder) -> String {
	"x-apple-reminderkit://REMCDReminder/\(reminder.id.uuidString)"
}

private func row(id: String?, parent: String?, subtasks: [UUID] = [], title: String, url: String?) -> String {
	func quoted(_ value: String?) -> String {
		value.map { "\"\($0)\"" } ?? "null"
	}
	let subtaskIDs = subtasks.map { quoted($0.uuidString) }.joined(separator: ",")
	return #"{"attachments":[],"completed":false,"due":null,"flagged":false,"id":\#(quoted(id)),"link":null,"list":\#(listJSON),"#
		+ #""location":null,"notes":null,"parentID":\#(quoted(parent)),"priority":"none","repeat":null,"section":null,"#
		+ #""subtaskIDs":[\#(subtaskIDs)],"tags":[],"title":"\#(title)","url":\#(quoted(url))}"#
}

struct ReminderTests {
	@Test func putsEachSubtaskAfterItsParentInTheOrderOfCreation() {
		#expect(Reminder.outline(of: all) == [parent, child, secondChild, sibling])
		#expect(Reminder.outline(of: all.reversed()) == [parent, child, secondChild, sibling])
	}

	@Test func keepsASubtaskWhoseParentIsNotShown() {
		#expect(Reminder.outline(of: [child, sibling]) == [sibling, child])
	}

	@Test func addsTheSubtasksOfEachTargetOnce() {
		#expect(Reminder.withSubtasks([child, parent, sibling, parent], in: all) == [parent, child, secondChild, sibling])
		#expect(Reminder.withSubtasks([child], in: all) == [child])
	}

	@Test(arguments: [
		parent.id.uuidString,
		parent.id.uuidString.lowercased(),
		"11111111",
		url(parent),
		url(parent).lowercased(),
	])
	func findsAReminderByIDPrefixAndURL(reference: String) throws {
		#expect(try Reminder.resolve(reference, in: all) == parent)
	}

	@Test(arguments: ["Plan", "1111111", "x-apple-reminderkit://REMCDList/11111111-1111-4111-8111-111111111111", "99999999"])
	func findsNoReminderForATitleAShortPrefixOrAnotherKind(reference: String) {
		#expect(throws: ReminderReferenceError.notFound(reference)) {
			try Reminder.resolve(reference, in: all)
		}
	}

	@Test func showsAListByNameAndAReminderByID() throws {
		#expect(try ShowTarget.resolve("Work", lists: [work, home], reminders: all) == .list(work))
		#expect(try ShowTarget.resolve(listURL, lists: [work, home], reminders: all) == .list(work))
		#expect(try ShowTarget.resolve(url(child), lists: [work, home], reminders: all) == .reminder(child))
		#expect(try ShowTarget.resolve("22222222", lists: [work, home], reminders: all) == .reminder(child))
	}

	@Test func refusesAReferenceThatNamesAListAndAReminder() {
		let named = ReminderList(id: id("C"), name: "22222222", group: nil, incompleteCount: 0)

		#expect(throws: ReminderReferenceError.ambiguousListOrReminder("22222222", [named.id, child.id])) {
			try ShowTarget.resolve("22222222", lists: [named], reminders: all)
		}
		#expect(throws: ReminderReferenceError.noListOrReminder("Nothing")) {
			try ShowTarget.resolve("Nothing", lists: [work], reminders: all)
		}
	}

	@Test func placesAReminderInTheNamedTheParentOrTheDefaultList() throws {
		func place(_ list: String?, _ parent: String?) throws -> ReminderPlacement {
			try ReminderPlacement.resolve(list: list, parent: parent, defaultListID: home.id, lists: [work, home], reminders: all)
		}

		#expect(try place("Work", nil) == ReminderPlacement(list: work, parent: nil))
		#expect(try place(nil, nil) == ReminderPlacement(list: home, parent: nil))
		#expect(try place(nil, url(parent)) == ReminderPlacement(list: work, parent: parent))
		#expect(try place("Work", "11111111") == ReminderPlacement(list: work, parent: parent))
		#expect(throws: ReminderPlacementError.parentInAnotherList(work)) { try place("Home", url(parent)) }
		#expect(throws: ReminderPlacementError.parentIsSubtask(child)) { try place(nil, url(child)) }
		#expect(throws: ListReferenceError.notFound("Nope")) { try place("Nope", nil) }
		#expect(throws: ReminderReferenceError.notFound("Nope")) { try place(nil, "Nope") }
	}

	@Test func refusesAReminderWhenThereIsNoDefaultList() {
		#expect(throws: ReminderStoreError(detail: "Reminders gives no default list, so use --list")) {
			try ReminderPlacement.resolve(list: nil, parent: nil, defaultListID: nil, lists: [work], reminders: [])
		}
	}

	@Test func writesFixedJSONFieldsWithTheRelationships() throws {
		let output = ReminderOutput(lists: [work], reminders: all)

		#expect(
			try output.json(parent)
				== row(id: parent.id.uuidString, parent: nil, subtasks: [child.id, secondChild.id], title: "Plan", url: url(parent))
		)
		let draft = row(id: child.id.uuidString, parent: parent.id.uuidString, title: "Draft", url: url(child))
		#expect(try output.json([child]) == "[\(draft)]")
		#expect(try output.json([Reminder]()) == "[]")
	}

	@Test func writesOneTextLineForEachReminder() throws {
		let output = ReminderOutput(lists: [work], reminders: all)
		let odd = reminder("5", "Two\nlines\there", at: 50)

		#expect(
			try output.text([child, secondChild])
				== "open\tDraft\tWork\t-\t\(parent.id.uuidString)\t\(child.id.uuidString)\t\(url(child))\n"
				+ "done\tSend\tWork\t-\t\(parent.id.uuidString)\t\(secondChild.id.uuidString)\t\(url(secondChild))"
		)
		#expect(try output.text([odd]) == "open\tTwo lines here\tWork\t-\t-\t\(odd.id.uuidString)\t\(url(odd))")
		#expect(try output.text([Reminder]()) == "")
	}

	@Test func writesAPlannedReminderWithNoIDAndNoURL() throws {
		let output = ReminderOutput(lists: [work], reminders: all)
		let change = ReminderChange.planned(title: "New", list: work, parent: parent)

		let planned = row(id: nil, parent: parent.id.uuidString, title: "New", url: nil)
		#expect(try output.json(change) == #"{"change":"create","dryRun":true,"reminder":\#(planned)}"#)
		#expect(try output.text(change) == "would create\topen\tNew\tWork\t-\t\(parent.id.uuidString)\t-\t-")
	}

	@Test func writesTheCreatedReminderAndEachDeletedReminder() throws {
		let output = ReminderOutput(lists: [work], reminders: all)

		#expect(try output.json(.created(sibling)).hasPrefix(#"{"change":"create","dryRun":false,"reminder":{"#))
		#expect(try output.text(.created(sibling)).hasPrefix("created\topen\tCall\t"))
		#expect(
			try output.json(.deleted([sibling], dryRun: false))
				== #"{"change":"delete","dryRun":false,"reminders":[\#(try output.json(sibling))],"removedReminderCount":1}"#
		)
		#expect(
			try output.text(.deleted([child, sibling], dryRun: true))
				== "would delete\t\(try output.text([child]))\nwould delete\t\(try output.text([sibling]))"
		)
		#expect(try output.text(.deleted([sibling], dryRun: false)).hasPrefix("deleted\topen\tCall\t"))
	}

	@Test func givesEachReferenceFailureExitCodeOne() {
		let missing = CommandFailure(ReminderReferenceError.notFound("Nope"))
		let neither = CommandFailure(ReminderReferenceError.noListOrReminder("Nope"))
		let many = CommandFailure(ReminderReferenceError.ambiguous("11111111", [parent, child]))
		let mixed = CommandFailure(ReminderReferenceError.ambiguousListOrReminder("x", [work.id, child.id]))

		#expect([missing, neither, many, mixed].map(\.exitCode) == [1, 1, 1, 1])
		#expect([missing, neither, many, mixed].map(\.code) == ["not-found", "not-found", "ambiguous", "ambiguous"])
		#expect(missing.message == "No reminder matches 'Nope'.")
		#expect(neither.message == "No list, smart list or reminder matches 'Nope'.")
		#expect(many.message == "'11111111' matches 2 reminders: \(parent.id.uuidString), \(child.id.uuidString).")
		#expect(mixed.message == "'x' matches more than one list, smart list or reminder: \(work.id.uuidString), \(child.id.uuidString).")
	}

	@Test func saysWhyAParentCannotTakeASubtask() {
		let nested = CommandFailure(ReminderPlacementError.parentIsSubtask(child))
		let other = CommandFailure(ReminderPlacementError.parentInAnotherList(work))

		#expect([nested.exitCode, other.exitCode] == [1, 1])
		#expect(nested.message == "A subtask cannot have subtasks.")
		#expect(nested.hint.contains("--parent \(parent.id.uuidString)"))
		#expect(other.message == "The parent is in the list 'Work', not in the list that --list names.")
	}

	@Test(arguments: [[""], ["  "], ["\n"]])
	func refusesAReminderTitleWithNoText(arguments: [String]) {
		#expect(throws: (any Error).self) {
			try Add.parse(arguments)
		}
	}

	@Test(arguments: [["2"], ["AAAAAAAA", "0"], []])
	func refusesToDeleteByNumberOrWithNoReminder(arguments: [String]) {
		#expect(throws: (any Error).self) {
			try DeleteReminders.parse(arguments)
		}
	}
}
