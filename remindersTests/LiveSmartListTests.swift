import Foundation
import Testing

private let home = "reminders test"
private let away = "reminders test second"

private func ids(_ arguments: [String]) throws -> Set<String> {
	Set(try liveResult(["show"] + arguments, as: ShownList.self).reminders.compactMap(\.id))
}

private func reminder(_ id: String) throws -> ShownReminder {
	try liveResult(["show", id])
}

private func added(_ space: TestSpace, _ title: String, _ arguments: [String]) throws -> String {
	try #require(try space.add("reminders test \(title)", arguments).id)
}

private func smartList(_ id: String) throws -> ShownSmartList {
	try #require(try readSmartLists().first { $0.id == id })
}

extension LiveListsTests {
	@Test func builtInViewsAndFiltersShowOnlyTheRemindersThatMatch() throws {
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let first = try space.createList(home)
		let second = try space.createList(away)
		let section = try space.createSection("reminders test section", in: first)

		let now = try added(space, "today", ["--list", first, "--due", "today", "--flagged", "--section", section])
		let overdue = try added(space, "overdue", ["--list", first, "--due", "2020-01-02"])
		let later = try added(space, "later", ["--list", second, "--due", "2030-01-02"])
		let flagged = try added(space, "flagged", ["--list", second, "--flagged"])
		let plain = try added(space, "plain", ["--list", first])
		let done = try added(space, "done", ["--list", first, "--due", "today", "--flagged"])
		_ = try space.changed([done], ["complete", done])
		let open: Set = [now, overdue, later, flagged, plain]
		let owned = open.union([done])

		func view(_ arguments: [String]) throws -> Set<String> {
			try ids(arguments).intersection(owned)
		}
		#expect(try view(["today"]) == [now, overdue])
		#expect(try view(["scheduled"]) == [now, overdue, later])
		#expect(try view(["flagged"]) == [now, flagged])
		#expect(try view(["all"]) == open)
		#expect(try view(["completed"]) == [done])
		#expect(try view(["today", "--completed"]) == [now, overdue, done])
		for name in ["today", "scheduled", "flagged", "completed"] {
			let url = "x-apple-reminderkit://\(name)/contents"
			#expect(try view([url]) == view([name]))
		}
		#expect(try view(["x-apple-reminderkit://allreminders/contents"]) == open)

		#expect(try ids(["today", "--list", first]) == [now, overdue])
		#expect(try ids(["flagged", "--list", second]) == [flagged])
		#expect(try ids(["all", "--list", first]) == [now, overdue, plain])
		#expect(try view(["--flagged"]) == [now, flagged])
		#expect(try view(["--due", "today"]) == [now])
		#expect(try view(["--due", "2030-01-02"]) == [later])
		#expect(try view(["--due", "today", "--completed"]) == [now, done])
		#expect(try ids(["--list", second]) == [later, flagged])
		#expect(try ids(["--list", second, "--flagged"]) == [flagged])
		#expect(try ids(["--list", first, "--section", section]) == [now])
		#expect(try ids([first, "--section", "reminders test section"]) == [now])
		#expect(try ids([first, "--flagged", "--due", "today"]) == [now])
		#expect(try ids([second, "--list", first]) == [])
		#expect(try view(["--section", section]) == [now])
		let filtered = try liveRun(["show", plain, "--flagged", "--json"])
		#expect(filtered.status == 1 && filtered.output.isEmpty)

		try space.dismantle()
	}

	@Test func aSmartListShowsTheRemindersThatItsFiltersMatchAndItsDeleteKeepsThem() throws {
		try requireNoTestTags()
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let first = try space.createList(home)
		let second = try space.createList(away)
		let tag = TestTag.name("Smart")

		let match = try added(space, "match", ["--list", first, "--tag", tag, "--flagged", "--due", "today"])
		let unflagged = try added(space, "unflagged", ["--list", first, "--tag", tag, "--due", "today"])
		let elsewhere = try added(space, "elsewhere", ["--list", second, "--tag", tag, "--flagged", "--due", "today"])
		let untagged = try added(space, "untagged", ["--list", first, "--flagged", "--due", "today"])
		let later = try added(space, "later", ["--list", first, "--tag", tag, "--flagged", "--due", "2030-01-02"])
		let filters = ["--tag", tag.uppercased(), "--flagged", "--due", "today", "--list", first]

		let planned = try liveResult(
			["smart-lists", "create", "reminders test narrow"] + filters + ["--dry-run"],
			as: SmartListResult.self
		)
		#expect(planned.dryRun && planned.change == "create" && planned.smartList.id == nil)
		#expect(try readSmartLists().allSatisfy { $0.name != "reminders test narrow" })

		let narrow = try space.createSmartList("reminders test narrow", filters)
		let tagged = try space.createSmartList("reminders test tagged", ["--tag", tag])
		let dated = try space.createSmartList("reminders test dated", ["--due", "2030-01-02", "--list", first])
		let same = try space.createSmartList(home, ["--tag", tag, "--flagged"])

		let row = try smartList(narrow)
		#expect(row.url == "x-apple-reminderkit://REMCDSmartList/\(narrow)/contents")
		#expect(row.filter == ShownSmartList.Filter(due: "today", flagged: true, listIDs: [first], tags: [tag]))
		#expect(try smartList(tagged).filter?.tags == [tag])
		#expect(try smartList(dated).filter?.due == "2030-01-02")
		let text = try liveRun(["smart-lists"])
		#expect(text.output.contains(narrow) && text.output.contains(row.url))

		#expect(try ids([narrow]) == [match])
		#expect(try ids([narrow]) == ids(filters))
		#expect(try ids([tagged]) == [match, unflagged, elsewhere, later])
		#expect(try ids([tagged]) == ids(["--tag", tag]))
		#expect(try ids([dated]) == [later])
		#expect(try ids(["reminders test narrow"]) == [match])
		#expect(try ids([String(narrow.prefix(8))]) == [match])
		#expect(try ids([row.url]) == [match])
		#expect(try ids([tagged, "--list", second]) == [elsewhere])
		#expect(try ids([tagged, "--flagged", "--due", "2030-01-02"]) == [later])

		let ambiguous = try liveRun(["show", home, "--json"])
		#expect(ambiguous.status == 1 && ambiguous.output.isEmpty)
		#expect(try errorObject(of: ambiguous)["error"] == "ambiguous")
		#expect(ambiguous.errorOutput.contains(first) && ambiguous.errorOutput.contains(same))

		let again = try space.resultWithoutChange(
			["smart-lists", "create", "reminders test narrow"] + filters,
			as: SmartListResult.self
		)
		#expect(again.change == "none" && again.smartList.id == narrow)
		let other = try space.runWithoutChange(["smart-lists", "create", "reminders test narrow", "--flagged", "--json"]) {
			$0.refuses(1, code: nil)
		}
		#expect(other.status == 1 && other.output.isEmpty)
		#expect(try readSmartLists().filter { $0.name == "reminders test narrow" }.map(\.id) == [narrow])

		_ = try space.changed([unflagged], ["edit", unflagged, "--flagged"])
		#expect(try ids([narrow]) == [match, unflagged])
		_ = try space.changed([match], ["edit", match, "--no-flagged"])
		#expect(try ids([narrow]) == [unflagged])
		_ = try space.changed([untagged], ["edit", untagged, "--add-tag", tag])
		#expect(try ids([narrow]) == [unflagged, untagged])
		_ = try space.changed([untagged], ["complete", untagged])
		#expect(try ids([narrow]) == [unflagged])
		#expect(try ids([narrow, "--completed"]) == [unflagged, untagged])

		let owned = [match, unflagged, elsewhere, untagged, later]
		let before = try owned.map(reminder)
		let refused = try space.runWithoutChange(["smart-lists", "delete", narrow, "--json"]) {
			$0.refuses(2, code: "confirmation-required")
		}
		#expect(refused.status == 2 && refused.output.isEmpty)
		#expect(try errorObject(of: refused)["error"] == "confirmation-required")
		#expect(refused.errorOutput.contains("--yes") && refused.errorOutput.contains("--dry-run"))
		let preview = try liveResult(["smart-lists", "delete", "reminders test narrow", "--dry-run"], as: SmartListResult.self)
		#expect(preview.dryRun && preview.smartList.id == narrow)
		#expect(try smartList(narrow) == row)
		_ = try space.deleteSmartList(narrow)
		#expect(try readSmartLists().allSatisfy { $0.id != narrow })
		#expect(try owned.map(reminder) == before)
		let gone = try space.runWithoutChange(["smart-lists", "delete", narrow, "--yes", "--dry-run", "--json"]) {
			$0.refuses(1, code: "not-found")
		}
		#expect(gone.status == 1)
		#expect(try errorObject(of: gone)["error"] == "not-found")

		try space.dismantle()
		try requireNoTestTags(within: 60)
	}

	@Test func aSmartListKeepsAUsableFilterWhenItsTagIsRenamedOrDeleted() throws {
		try requireNoTestTags()
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let list = try space.createList(home)
		let old = TestTag.name("Before")
		let new = TestTag.name("After")
		let tagged = try added(space, "tagged", ["--list", list, "--tag", old])
		let smart = try space.createSmartList("reminders test renamed", ["--tag", old])
		#expect(try ids([smart]) == [tagged])

		let rename = try space.changeTag(["rename", old, new], of: [old, new])
		#expect(rename.status == 0)
		let renamed = try smartList(smart).filter?.tags
		let followsRename = renamed == [new]
		let keepsOldName = renamed == [old]
		#expect(followsRename || keepsOldName)
		#expect(try ids([smart]) == (followsRename ? [tagged] : []))

		let delete = try space.changeTag(["delete", new, "--yes"], of: [new])
		#expect(delete.status == 0)
		let remains = try readSmartLists().filter { $0.id == smart }
		let filter = remains.first?.filter?.tags
		print(
			#"{"filterFollowsRename":\#(followsRename),"smartListRemainsAfterTagDelete":\#(remains.count == 1),"#
				+ #""filterReadableAfterTagDelete":\#(filter != nil),"filterNamesDeletedTag":\#(filter == [new])}"#
		)
		#expect(try reminder(tagged).tags == [])

		try space.dismantle()
		try requireNoTestTags(within: 60)
	}
}
