import Foundation
import Testing

private let absent = "00000000-0000-4000-8000-000000000000"

private func contents(of listIDs: [String]) throws -> [String] {
	try listIDs.map { id in
		let run = try liveRun(["show", id, "--completed", "--json"])
		try #require(run.status == 0, "show stopped with status \(run.status)")
		return run.output
	}
}

private func requireFailure(
	_ arguments: [String],
	in list: TestList,
	exit: Int32 = 1,
	code: String
) throws -> [String: String] {
	let run = try list.runWithoutChange(arguments + ["--json"]) { $0.refuses(exit, code: code) }
	#expect(run.status == exit, "\(arguments)")
	#expect(run.output.isEmpty, "\(arguments)")
	let failure = try errorObject(of: run)
	#expect(failure["error"] == code, "\(arguments)")
	return failure
}

extension LiveListsTests {
	@Test func showsTheSameIncompleteAndCompletedRemindersOnEachRun() throws {
		var completedCount = 0
		for list in try readLists() {
			let open = try liveRun(["show", list.id, "--json"])
			try #require(open.status == 0, "show stopped with status \(open.status)")
			let again = try liveRun(["show", list.url, "--format", "json"])
			let openRows = try JSONDecoder().decode(ShownList.self, from: Data(open.output.utf8)).reminders
			let allRows = try shown(list.id)
			let allIDs = Set(allRows.map(\.id))
			completedCount += allRows.count { $0.completed }

			let stable = open.output == again.output
			#expect(stable)
			let countsMatch = openRows.count == list.incompleteCount
			#expect(countsMatch)
			let onlyIncomplete = openRows.allSatisfy { !$0.completed && allIDs.contains($0.id) }
			#expect(onlyIncomplete)
			let restIsCompleted = allRows.count { !$0.completed } == openRows.count
			#expect(restIsCompleted)
		}
		print("completed reminders seen: \(completedCount > 0)")
	}

	@Test func previewsTheDefaultListWithNoWrite() throws {
		let before = try readLists()
		let first = try reminderWrite(["add", "reminders test planned", "--dry-run"])
		let second = try reminderWrite(["add", "reminders test planned", "--dry-run"])

		#expect(first.change == "create" && first.dryRun)
		let reminder = try #require(first.reminder)
		#expect(reminder.id == nil && reminder.url == nil)
		let targetExists = before.contains { $0.id == reminder.list.id }
		#expect(targetExists)
		let stable = second.reminder == first.reminder
		#expect(stable)
		let found = try contents(of: [reminder.list.id]).allSatisfy { !$0.contains("reminders test planned") }
		#expect(found)
	}

	@Test func remindersAndSubtasksAreAddedShownAndDeletedWithNoOtherChange() throws {
		let list = try TestList.create()
		defer { stopUnfinished(list) }
		let others = try readLists().map(\.id).filter { $0 != list.id }
		let otherContents = try contents(of: others)

		let parent = try list.add("reminders test parent")
		let child = try list.add("reminders test child", subtaskOf: parent)
		let second = try list.add("reminders test second child", subtaskOf: parent)
		let sibling = try list.add("reminders test sibling")
		let parentID = try #require(parent.id)
		let childID = try #require(child.id)
		let childURL = try #require(child.url)
		let secondID = try #require(second.id)
		let siblingID = try #require(sibling.id)

		let members = try list.requireOwnedContents()
		#expect(members.map(\.id) == [parentID, childID, secondID, siblingID])
		#expect(members.map(\.parentID) == [nil, parentID, parentID, nil])
		#expect(members[0].subtaskIDs == [childID, secondID])
		#expect(childURL == "x-apple-reminderkit://REMCDReminder/\(childID)")
		for reference in [childID, childURL, childID.lowercased(), String(childID.prefix(8))] {
			let run = try liveRun(["show", reference, "--json"])
			#expect(run.status == 0, "\(run.errorOutput)")
			#expect(try JSONDecoder().decode(ShownReminder.self, from: Data(run.output.utf8)) == members[1])
		}
		let text = try liveRun(["show", list.id])
		#expect(
			text.output.split(separator: "\n").first.map(String.init)
				== "open\t\(parent.title)\t\(TestList.name)\t-\t-\t\(parentID)\t\(parent.url ?? "")"
		)

		_ = try requireFailure(["add", "reminders test nested", "--parent", childID], in: list, code: "usage")
		_ = try requireFailure(["add", "reminders test lost", "--parent", absent, "--dry-run"], in: list, code: "not-found")
		_ = try requireFailure(["add", "reminders test lost", "--list", absent, "--dry-run"], in: list, code: "not-found")
		let planned = try reminderWrite(["add", "reminders test planned", "--parent", parentID, "--dry-run"])
		#expect(planned.dryRun && planned.reminder?.id == nil && planned.reminder?.parentID == parentID)
		let plannedDelete = try reminderWrite(["delete", parentID, "--dry-run"])
		#expect(plannedDelete.dryRun && plannedDelete.removedReminderCount == 3)
		#expect(plannedDelete.reminders?.map(\.id) == [parentID, childID, secondID])
		_ = try requireFailure(["delete", childID, absent, "--dry-run"], in: list, code: "not-found")
		_ = try requireFailure(["delete", childID, "2", "--dry-run"], in: list, code: "usage")
		#expect(try list.requireOwnedContents() == members)

		let single = try list.delete([childURL])
		#expect(!single.dryRun && single.removedReminderCount == 1)
		#expect(single.reminders?.map(\.id) == [childID])
		let afterSingle = try list.requireOwnedContents()
		#expect(afterSingle.map(\.id) == [parentID, secondID, siblingID])
		#expect(afterSingle.map(\.title) == [parent.title, second.title, sibling.title])
		#expect(afterSingle[0].subtaskIDs == [secondID])
		#expect(afterSingle[2] == members[3])
		_ = try requireFailure(["delete", childID, "--dry-run"], in: list, code: "not-found")

		let batch = try list.delete([parentID, siblingID, parentID])
		#expect(batch.removedReminderCount == 3)
		#expect(batch.reminders?.map(\.id) == [parentID, secondID, siblingID])
		#expect(try list.requireOwnedContents().isEmpty)

		let again = try list.add("reminders test parent")
		_ = try list.add("reminders test child", subtaskOf: again)
		_ = try list.add("reminders test sibling")
		let cascade = try list.requireOwnedContents()
		try #require(cascade.count == 3)
		let preview = try write(["lists", "delete", list.id, "--dry-run"])
		#expect(preview.removedReminderCount == 3)
		let refusal = try requireFailure(["lists", "delete", list.id], in: list, exit: 2, code: "confirmation-required")
		#expect(refusal["message"] == "lists delete removes the list '\(TestList.name)' and its 3 reminders. Nothing was deleted.")
		#expect(try list.requireOwnedContents() == cascade)
		let removed = try list.deleteList()
		#expect(removed.change == "delete" && removed.removedReminderCount == 3)
		for member in cascade {
			_ = try requireFailure(["show", member.id ?? absent], in: list, code: "not-found")
		}

		let unchanged = try contents(of: others) == otherContents
		try #require(unchanged, "the reminders of the other lists changed")
		try list.delete()
	}
}
