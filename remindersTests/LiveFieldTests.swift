import Foundation
import Testing

private let first = "reminders test"
private let second = "reminders test second"
private let note = "- synthetic note\nsecond line"
private let address = "https://example.com/synthetic"
private let allFields = [
	"--notes", note, "--url", address, "--priority", "high", "--flagged", "--due", "2030-01-01T09:00", "--repeat", "monthly",
	"--repeat-every", "2", "--location", "47.4979,19.0402", "--arriving",
]
private let clearFlags = [
	"--no-notes", "--no-url", "--no-priority", "--no-flagged", "--no-due", "--no-repeat", "--no-location",
]

private func reminder(_ id: String) throws -> ShownReminder {
	try liveResult(["show", id])
}

private func day(after days: Int) -> String {
	let formatter = DateFormatter()
	formatter.locale = Locale(identifier: "en_US_POSIX")
	formatter.dateFormat = "yyyy-MM-dd"
	return formatter.string(from: Calendar.current.date(byAdding: .day, value: days, to: Date())!)
}

private func refusal(_ arguments: [String], in space: TestSpace, code: String = "usage") throws {
	let run = try space.runWithoutChange(arguments + ["--json"]) { $0.refuses(1, code: code) }
	#expect(run.status == 1, "\(arguments)")
	#expect(run.output.isEmpty, "\(arguments)")
	#expect(try errorObject(of: run)["error"] == code, "\(arguments)")
}

private func requireAllFields(_ found: ShownReminder, title: String) {
	#expect(found.title == title)
	#expect(found.notes == note)
	#expect(found.link == address)
	#expect(found.priority == "high")
	#expect(found.flagged)
	#expect(found.due == "2030-01-01T09:00")
	#expect(found.repeatRule == ShownReminder.Repeat(custom: false, frequency: "monthly", interval: 2))
	#expect(found.location?.latitude == 47.4979)
	#expect(found.location?.longitude == 19.0402)
	#expect(found.location?.proximity == "arriving")
	#expect(found.location?.radius == 100)
}

extension LiveListsTests {
	@Test func eachFieldIsWrittenReadChangedKeptThroughMovesAndCleared() throws {
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let home = try space.createList(first)
		let away = try space.createList(second)

		let planned = try reminderWrite(["add", "reminders test full", "--list", home, "--dry-run"] + allFields)
		#expect(planned.dryRun && planned.reminder?.id == nil)
		requireAllFields(try #require(planned.reminder), title: "reminders test full")
		try space.requireOwned()

		let full = try space.add("reminders test full", ["--list", home] + allFields)
		let id = try #require(full.id)
		requireAllFields(full, title: "reminders test full")
		requireAllFields(try reminder(id), title: "reminders test full")

		let dated = try space.add("reminders test today", ["--list", home, "--due", "today"])
		#expect(dated.due == day(after: 0))
		let datedID = try #require(dated.id)
		#expect(try space.changed([datedID], ["edit", datedID, "--due", "tomorrow"]).change == "edit")
		#expect(try reminder(datedID).due == day(after: 1))
		try refusal(["edit", datedID, "--due", "next monday"], in: space)
		try refusal(["edit", id, "--no-due"], in: space)
		#expect(try space.changed([datedID], ["edit", datedID, "--no-due"]).change == "edit")
		#expect(try reminder(datedID).due == nil)
		let repeatWithNoDue = try space.change([datedID], ["edit", datedID, "--repeat", "daily"])
		#expect(repeatWithNoDue.status == 1)
		requireAllFields(try reminder(id), title: "reminders test full")

		let preview = try reminderWrite(["edit", id, "--priority", "low", "--dry-run"])
		#expect(preview.change == "edit" && preview.dryRun && preview.reminder?.priority == "low")
		requireAllFields(try reminder(id), title: "reminders test full")
		#expect(try space.changed([id], ["edit", id] + allFields).change == "none")

		var expected = try reminder(id).fields
		#expect(try space.changed([id], ["edit", id, "--title", "reminders test renamed"]).change == "edit")
		var found = try reminder(id)
		#expect(found.title == "reminders test renamed")
		#expect(found.notes == expected.notes && found.due == expected.due && found.location == expected.location)
		#expect(found.repeatRule == expected.repeatRule && found.link == expected.link && found.priority == expected.priority)

		let changes = [
			"--notes", "changed", "--url", "https://example.com/other", "--priority", "medium", "--due", "2030-02-02T10:30",
			"--repeat", "weekly", "--location", "47.5,19.05", "--leaving",
		]
		#expect(try space.changed([id], ["edit", id] + changes).change == "edit")
		found = try reminder(id)
		#expect(found.notes == "changed" && found.link == "https://example.com/other" && found.priority == "medium")
		#expect(found.due == "2030-02-02T10:30" && found.flagged && found.title == "reminders test renamed")
		#expect(found.repeatRule == ShownReminder.Repeat(custom: false, frequency: "weekly", interval: 1))
		#expect(found.location?.latitude == 47.5 && found.location?.longitude == 19.05)
		#expect(found.location?.proximity == "leaving")
		#expect(try space.changed([id], ["edit", id] + changes).change == "none")

		for frequency in ["daily", "yearly"] {
			#expect(try space.changed([id], ["edit", id, "--repeat", frequency, "--repeat-every", "3"]).change == "edit")
			#expect(try reminder(id).repeatRule == ShownReminder.Repeat(custom: false, frequency: frequency, interval: 3))
		}

		let child = try space.add("reminders test child", ["--parent", id] + allFields)
		let childID = try #require(child.id)
		requireAllFields(child, title: "reminders test child")
		expected = try reminder(id).fields
		let section = try space.createSection("reminders test section", in: away)
		for target in [["--list", away], ["--section", section], ["--list", home]] {
			#expect(try space.move(id, target).change == "move", "\(target)")
			#expect(try reminder(id).fields == expected, "\(target)")
			requireAllFields(try reminder(childID), title: "reminders test child")
		}
		let top = try space.add("reminders test top", ["--list", home])
		let topID = try #require(top.id)
		expected = try reminder(childID).fields
		#expect(try space.move(childID, ["--parent", topID]).change == "move")
		#expect(try reminder(childID).fields == expected)

		let text = try liveRun(["show", childID])
		let lines = text.output.split(separator: "\n").map(String.init)
		#expect(lines.contains("priority\thigh") && lines.contains("flagged\tyes"))
		#expect(lines.contains("due\t2030-01-01T09:00") && lines.contains("repeat\tmonthly, every 2"))

		#expect(try space.changed([childID], ["edit", childID] + clearFlags).change == "edit")
		let cleared = try reminder(childID)
		#expect(cleared.notes == nil && cleared.link == nil && cleared.priority == "none" && !cleared.flagged)
		#expect(cleared.due == nil && cleared.repeatRule == nil && cleared.location == nil)
		#expect(cleared.title == "reminders test child" && cleared.parentID == topID)
		#expect(try space.changed([childID], ["edit", childID] + clearFlags).change == "none")
		try space.requireOwned()
		try space.requireOutsideUnchanged()
		try space.dismantle()
	}

	@Test func remindersAreCompletedAndUncompletedWithNoDuplicateEffect() throws {
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let list = try space.createList(first)

		let fields = ["--notes", note, "--priority", "low", "--flagged", "--due", "2030-03-03"]
		let parent = try space.add("reminders test parent", ["--list", list] + fields)
		let parentID = try #require(parent.id)
		let child = try space.add("reminders test child", ["--parent", parentID])
		let childID = try #require(child.id)
		let sibling = try space.add("reminders test sibling", ["--list", list] + fields)
		let siblingID = try #require(sibling.id)

		let preview = try reminderWrite(["complete", siblingID, "--dry-run"])
		#expect(preview.dryRun && preview.change == "complete" && preview.changedReminderCount == 1)
		#expect(try !reminder(siblingID).completed)
		try refusal(["complete", siblingID, "00000000-0000-4000-8000-000000000000", "--dry-run"], in: space, code: "not-found")
		try space.requireOwned()

		let done = try space.changed([siblingID], ["complete", siblingID, siblingID])
		#expect(done.change == "complete" && done.changedReminderCount == 1 && done.reminders?.map(\.id) == [siblingID])
		#expect(try reminder(siblingID).completed)
		#expect(try reminder(siblingID).fields == sibling.fields)
		#expect(try shownList(list, completed: false).reminders.compactMap(\.id) == [parentID, childID])
		let again = try space.changed([siblingID], ["complete", siblingID])
		#expect(again.change == "none" && again.changedReminderCount == 0)

		#expect(try space.changed([parentID, siblingID], ["complete", parentID, siblingID]).changedReminderCount == 1)
		#expect(try reminder(parentID).completed)
		#expect(try !reminder(childID).completed)
		#expect(try reminder(childID).parentID == parentID)
		#expect(try shownList(list, completed: false).reminders.compactMap(\.id) == [childID])
		#expect(try shownList(list).reminders.compactMap(\.id) == [parentID, childID, siblingID])

		let undone = try space.changed([siblingID], ["uncomplete", siblingID])
		#expect(undone.change == "uncomplete" && undone.changedReminderCount == 1)
		#expect(try !reminder(siblingID).completed)
		#expect(try reminder(siblingID).fields == sibling.fields)
		#expect(try space.changed([siblingID], ["uncomplete", siblingID]).change == "none")

		let late = try space.add("reminders test late child", ["--parent", parentID])
		#expect(late.parentID == parentID && !late.completed)

		#expect(try space.changed([siblingID], ["complete", siblingID]).changedReminderCount == 1)
		let asked = try liveRun(["lists", "delete", list, "--dry-run", "--json"])
		let counted = try JSONDecoder().decode(WriteResult.self, from: Data(asked.output.utf8))
		#expect(counted.removedReminderCount == 4)
		try space.deleteReminders([siblingID])
		#expect(space.reminders.count == 3)
		let cascade = try reminderWrite(["delete", parentID, "--dry-run"])
		#expect(cascade.removedReminderCount == 3)
		try space.deleteReminders([parentID])
		#expect(space.reminders.isEmpty)
		try space.requireOwned()
		try space.requireOutsideUnchanged()
		try space.dismantle()
	}

	@Test func completingARepeatingReminderLeavesOneCompletedAndOneNextOccurrence() throws {
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let list = try space.createList(first)

		let fields = ["--due", "2030-04-04T08:00", "--repeat", "weekly", "--notes", note, "--priority", "high"]
		let added = try space.add("reminders test repeating", ["--list", list] + fields)
		let id = try #require(added.id)

		let run = try space.change([id, id], ["complete", id, id])
		let after = try shown(list)
		let open = after.filter { !$0.completed }
		let finished = after.filter(\.completed)
		#expect(run.status == 0)
		try #require(open.count == 1 && finished.count == 1)
		#expect(open[0].id == id)
		#expect(open[0].due == "2030-04-11T08:00")
		#expect(open[0].repeatRule == added.repeatRule)
		#expect(open[0].notes == note && open[0].priority == "high")
		#expect(finished[0].due == "2030-04-04T08:00")
		#expect(finished[0].notes == note && finished[0].priority == "high")
		#expect(finished[0].repeatRule == nil)

		let finishedID = try #require(finished[0].id)
		let result = try JSONDecoder().decode(ReminderResult.self, from: Data(run.output.utf8))
		#expect(result.change == "complete" && result.changedReminderCount == 1)
		#expect(result.reminders?.map(\.id) == [id, finishedID])
		#expect(try space.changed([finishedID], ["complete", finishedID]).change == "none")
		#expect(try shown(list).count == 2)
		try space.requireOwned()
		try space.requireOutsideUnchanged()
		try space.dismantle()
	}
}
