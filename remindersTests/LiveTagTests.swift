import Foundation
import Testing

private struct TagResult: Decodable {
	let change: String
	let changedReminderCount: Int
	let dryRun: Bool
	let oldName: String?
	let tag: ShownTag
}

private let home = "reminders test"
private let away = "reminders test second"

private func reminder(_ id: String) throws -> ShownReminder {
	try liveResult(["show", id])
}

private func tagged(_ tags: [String], completed: Bool = false) throws -> [String] {
	let arguments = ["show"] + tags.flatMap { ["--tag", $0] } + (completed ? ["--completed"] : [])
	return try liveResult(arguments, as: ShownList.self).reminders.compactMap(\.id)
}

private func result(_ run: ToolRun) throws -> TagResult {
	try #require(run.status == 0, "\(run.errorOutput)")
	return try JSONDecoder().decode(TagResult.self, from: Data(run.output.utf8))
}

private func listed(_ name: String) -> ([ShownTag]) -> Bool {
	{ tags in tags.filter { $0.name.lowercased() == name.lowercased() }.map(\.name) == [name] }
}

private func gone(_ name: String) -> ([ShownTag]) -> Bool {
	{ tags in !tags.contains { $0.name.lowercased() == name.lowercased() } }
}

private func unchanged(_ fields: ShownReminder.Fields, _ other: ShownReminder.Fields) -> Bool {
	fields.title == other.title && fields.notes == other.notes && fields.link == other.link
		&& fields.priority == other.priority && fields.flagged == other.flagged && fields.due == other.due
		&& fields.repeatRule == other.repeatRule && fields.location == other.location
}

extension LiveListsTests {
	@Test func aTagNameLeavesTheTagsWhenNoReminderHasIt() throws {
		try requireNoTestTags()
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let list = try space.createList(home)
		let name = TestTag.name("Only")

		let added = try space.add("reminders test tagged", ["--list", list, "--tag", name])
		let id = try #require(added.id)
		#expect(added.tags == [name])
		#expect(try reminder(id).tags == [name])
		let appeared = try tagsSettle(listed(name))
		#expect(appeared, "the new tag is not in the tags")

		#expect(try space.changed([id], ["edit", id, "--remove-tag", name.uppercased()]).change == "edit")
		#expect(try reminder(id).tags == [])
		let left = try tagsSettle(gone(name))
		#expect(left, "the tag with no reminder is still in the tags")
		try space.dismantle()
		try requireNoTestTags(within: 60)
	}

	@Test func theSpellingOfATagIsReusedAtOnceByAddAndEdit() throws {
		try requireNoTestTags()
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let list = try space.createList(home)
		let name = TestTag.name("AtOnce")
		let target = try space.add("reminders test target", ["--list", list])
		let targetID = try #require(target.id)

		let first = try space.add("reminders test first", ["--list", list, "--tag", name])
		let second = try space.add("reminders test second", ["--list", list, "--tag", name.uppercased()])
		#expect(first.tags == [name])
		#expect(second.tags == [name])
		#expect(try space.changed([targetID], ["edit", targetID, "--add-tag", name.lowercased()]).change == "edit")
		#expect(try reminder(targetID).tags == [name])

		let recased = name.uppercased()
		#expect(try result(space.changeTag(["rename", name, recased], of: [name])).changedReminderCount == 3)
		let third = try space.add("reminders test third", ["--list", list, "--tag", name])
		#expect(third.tags == [recased])
		#expect(try space.changed([targetID], ["edit", targetID, "--remove-tag", name]).change == "edit")
		#expect(try space.changed([targetID], ["edit", targetID, "--add-tag", name.lowercased()]).change == "edit")
		#expect(try reminder(targetID).tags == [recased])

		try space.dismantle()
		try requireNoTestTags(within: 60)
	}

	@Test func tagsAreAddedReadFilteredRenamedAndDeletedWithNoOtherChange() throws {
		try requireNoTestTags()
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let first = try space.createList(home)
		let second = try space.createList(away)
		let shared = TestTag.name("Shared")
		let other = TestTag.name("other")
		let fresh = TestTag.name("Fresh")
		let fields = [
			"--notes", "synthetic", "--url", "https://example.com/synthetic", "--priority", "high", "--flagged", "--due",
			"2030-05-05T09:00", "--location", "47.4979,19.0402", "--arriving",
		]

		let planned = try reminderWrite(["add", "reminders test a", "--list", first, "--tag", shared, "--dry-run"])
		#expect(planned.dryRun && planned.reminder?.tags == [shared])
		try requireNoTestTags()
		let a = try space.add("reminders test a", ["--list", first, "--tag", "#" + shared, "--tag", other] + fields)
		let aID = try #require(a.id)
		#expect(a.tags == [other, shared].sorted { $0.lowercased() < $1.lowercased() })

		let b = try space.add("reminders test b", ["--list", second, "--tag", shared.uppercased()])
		let bID = try #require(b.id)
		#expect(b.tags == [shared])
		let child = try space.add("reminders test child", ["--parent", aID, "--tag", shared.lowercased()])
		let childID = try #require(child.id)
		#expect(child.tags == [shared])
		let appeared = try tagsSettle { listed(shared)($0) && listed(other)($0) }
		#expect(appeared)
		let done = try space.add("reminders test done", ["--list", first, "--tag", shared])
		let doneID = try #require(done.id)
		_ = try space.changed([doneID], ["complete", doneID])
		let repeating = try space.add(
			"reminders test repeating",
			["--list", second, "--tag", shared, "--due", "2030-06-06", "--repeat", "weekly"]
		)
		let repeatingID = try #require(repeating.id)
		let completion = try space.changed([repeatingID], ["complete", repeatingID])
		let copyID = try #require(completion.reminders?.compactMap(\.id).first { $0 != repeatingID })
		#expect(try reminder(repeatingID).tags == [shared])
		#expect(try reminder(copyID).tags == [shared])

		#expect(try Set(tagged([shared.uppercased()])) == [aID, bID, childID, repeatingID])
		#expect(try Set(tagged([shared], completed: true)) == [aID, bID, childID, repeatingID, doneID, copyID])
		#expect(try tagged([shared, other]) == [aID])
		#expect(try tagged([TestTag.name("absent")]) == [])
		#expect(try liveResult(["show", second, "--tag", shared], as: ShownList.self).reminders.count == 2)
		let text = try liveRun(["show", bID])
		#expect(text.output.split(separator: "\n").contains(Substring("tags\t\(shared)")))
		let found = try readTags().filter { TestTag.isTestName($0.name) }
		#expect(found.count == 2 && found.allSatisfy { $0.id != nil })
		#expect(found.map(\.url).contains("x-apple-reminderkit://tagged/contents?labels=\(shared)"))

		let same = try space.changed([aID], ["edit", aID, "--add-tag", shared.uppercased(), "--remove-tag", fresh])
		#expect(same.change == "none")
		let preview = try reminderWrite(["edit", bID, "--add-tag", other, "--dry-run"])
		#expect(preview.dryRun && preview.reminder?.tags.count == 2)
		#expect(try reminder(bID).tags == [shared])
		#expect(try space.changed([bID], ["edit", bID, "--add-tag", other.uppercased()]).change == "edit")
		#expect(try reminder(bID).tags.count == 2 && reminder(bID).tags.contains(other))
		#expect(try space.changed([bID], ["edit", bID, "--remove-tag", other]).change == "edit")
		#expect(try reminder(bID).tags == [shared])

		let before = try reminder(aID)
		let dry = try result(space.changeTag(["rename", shared, fresh, "--dry-run"], of: [shared]))
		#expect(dry.change == "rename" && dry.dryRun && dry.changedReminderCount == 6)
		#expect(try reminder(bID).tags == [shared])
		let renamed = try result(space.changeTag(["rename", shared.uppercased(), fresh], of: [shared, fresh]))
		#expect(renamed.change == "rename" && renamed.changedReminderCount == 6 && renamed.oldName == shared)
		for id in [bID, childID, doneID, repeatingID, copyID] {
			#expect(try reminder(id).tags == [fresh])
		}
		let after = try reminder(aID)
		#expect(after.tags == [fresh, other].sorted { $0.lowercased() < $1.lowercased() })
		#expect(unchanged(after.fields, before.fields) && after.completed == before.completed)
		#expect(try reminder(doneID).completed)
		#expect(try reminder(childID).parentID == aID)
		let moved = try tagsSettle { gone(shared)($0) && listed(fresh)($0) }
		#expect(moved, "the tags do not show the new name in place of the old name")

		let recased = fresh.uppercased()
		let cased = try result(space.changeTag(["rename", fresh, recased], of: [fresh]))
		#expect(cased.change == "rename" && cased.changedReminderCount == 6)
		#expect(try reminder(bID).tags == [recased])
		#expect(try result(space.changeTag(["rename", recased, recased], of: [recased])).change == "none")

		let merged = try result(space.changeTag(["rename", recased, other.uppercased()], of: [recased, other]))
		#expect(merged.change == "rename" && merged.changedReminderCount == 6 && merged.tag.name == other)
		#expect(try reminder(aID).tags == [other])
		#expect(try reminder(copyID).tags == [other])
		#expect(try space.move(bID, ["--list", first]).reminder?.tags == [other])

		let refused = try space.changeTag(["delete", other], of: [other])
		#expect(refused.status == 2 && refused.output.isEmpty)
		#expect(try errorObject(of: refused)["error"] == "confirmation-required")
		let planning = try result(space.changeTag(["delete", other, "--dry-run"], of: [other]))
		#expect(planning.dryRun && planning.changedReminderCount == 6)
		#expect(try reminder(bID).tags == [other])
		let deleted = try result(space.changeTag(["delete", other.uppercased(), "--yes"], of: [other]))
		#expect(deleted.change == "delete" && deleted.changedReminderCount == 6)
		for id in [aID, bID, childID, doneID, repeatingID, copyID] {
			#expect(try reminder(id).tags == [])
		}
		#expect(unchanged(try reminder(aID).fields, before.fields))
		#expect(try reminder(doneID).completed)

		try space.requireOwned()
		try space.dismantle()
		try requireNoTestTags(within: 60)
	}
}
