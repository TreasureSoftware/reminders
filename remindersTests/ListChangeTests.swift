import ArgumentParser
import Foundation
import Testing

private let id = UUID(uuidString: "AAAAAAAA-1111-4111-8111-111111111111")!
private let url = "x-apple-reminderkit://REMCDList/AAAAAAAA-1111-4111-8111-111111111111/contents"
private let list = ReminderList(id: id, name: "Work", group: nil, incompleteCount: 1)

struct ListChangeTests {
	@Test func writesAPlannedCreateWithNoIDAndNoURL() throws {
		let change = ListChange(kind: .create, dryRun: true, name: "Work", list: nil, removedReminderCount: 0)

		#expect(
			try ListOutput.json(change)
				== #"{"change":"create","dryRun":true,"list":{"group":null,"id":null,"incompleteCount":0,"name":"Work","url":null},"removedReminderCount":0}"#
		)
		#expect(ListOutput.text(change) == "would create\tWork\t-\t0\t-\t-")
	}

	@Test func writesADeleteWithTheListAsItWasAndTheCountOfItsReminders() throws {
		let change = ListChange(kind: .delete, dryRun: false, name: "Work", list: list, removedReminderCount: 3)

		#expect(
			try ListOutput.json(change)
				== #"{"change":"delete","dryRun":false,"list":{"group":null,"id":"\#(id.uuidString)","incompleteCount":1,"name":"Work","url":"\#(url)"},"removedReminderCount":3}"#
		)
		#expect(ListOutput.text(change) == "deleted\tWork\t-\t1\t\(id.uuidString)\t\(url)\t3")
	}

	@Test(arguments: [
		(ListChange.Kind.create, false, "created"),
		(.delete, true, "would delete"),
		(.none, false, "unchanged"),
		(.none, true, "unchanged"),
	])
	func startsTheTextWithWhatHappens(kind: ListChange.Kind, dryRun: Bool, word: String) {
		let change = ListChange(kind: kind, dryRun: dryRun, name: "Work", list: list, removedReminderCount: 0)

		#expect(ListOutput.text(change).hasPrefix("\(word)\tWork\t"))
	}

	@Test(arguments: [[""], ["  "], ["\n"]])
	func refusesAListNameWithNoText(arguments: [String]) {
		#expect(throws: (any Error).self) {
			try Lists.Create.parse(arguments)
		}
	}

	@Test func refusesADeleteWithNoYesWithExitCodeTwoAndBothCommands() {
		let failure = CommandFailure.confirmationRequired(deleting: list, reminderCount: 3, asJSON: false)

		#expect(failure.exitCode == 2)
		#expect(failure.code == "confirmation-required")
		#expect(failure.message == "lists delete removes the list 'Work' and its 3 reminders. Nothing was deleted.")
		#expect(failure.hint.contains("reminders lists delete \(id.uuidString) --yes"))
		#expect(failure.hint.contains("reminders lists delete \(id.uuidString) --dry-run"))
		#expect(CommandFailure(failure).exitCode == 2)
	}

	@Test func keepsTheJSONFlagInTheCommandsOfTheHint() {
		let failure = CommandFailure.confirmationRequired(deleting: list, reminderCount: 1, asJSON: true)

		#expect(failure.message.contains("its 1 reminder."))
		#expect(failure.hint.contains("--yes --json"))
		#expect(failure.hint.contains("--dry-run --json"))
	}

	@Test func givesAMissingListExitCodeOne() {
		let failure = CommandFailure(ListReferenceError.notFound("Nope"))

		#expect(failure.exitCode == 1)
		#expect(failure.code == "not-found")
		#expect(failure.message == "No list matches 'Nope'.")
	}

	@Test func givesTheIDOfEachMatchOfAnAmbiguousReference() {
		let other = ReminderList(id: UUID(), name: "Work", group: ReminderGroup(id: UUID(), name: "Office"), incompleteCount: 0)

		let failure = CommandFailure(ListReferenceError.ambiguous("Work", [list, other]))

		#expect(failure.exitCode == 1)
		#expect(failure.code == "ambiguous")
		#expect(failure.message == "'Work' matches 2 lists: \(id.uuidString), \(other.id.uuidString) (group Office).")
	}

	@Test func tellsTheReaderToReadTheStateAfterAnUnconfirmedChange() {
		let failure = CommandFailure(UnconfirmedChange(detail: "the connection ended"))

		#expect(failure.exitCode == 4)
		#expect(failure.code == "unconfirmed-change")
		#expect(failure.message == "Reminders did not confirm the change: the connection ended")
		#expect(failure.hint.contains("reminders lists"))
	}
}
