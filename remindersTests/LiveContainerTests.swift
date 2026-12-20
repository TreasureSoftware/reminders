import Foundation
import Testing

private let first = "reminders test"
private let second = "reminders test second"
private let groupName = "reminders test group"
private let sectionName = "reminders test section"
private let laterName = "reminders test later"

private func refusal(
	_ arguments: [String],
	in space: TestSpace,
	exit: Int32 = 1,
	code: String
) throws -> [String: String] {
	let run = try space.runWithoutChange(arguments + ["--json"]) { $0.refuses(exit, code: code) }
	#expect(run.status == exit, "\(arguments)")
	#expect(run.output.isEmpty, "\(arguments)")
	let failure = try errorObject(of: run)
	#expect(failure["error"] == code, "\(arguments): \(failure)")
	return failure
}

private func row(_ listID: String) throws -> ListRow {
	try #require(try readLists().first { $0.id == listID })
}

private func reminder(_ id: String) throws -> ShownReminder {
	try liveResult(["show", id])
}

extension LiveListsTests {
	@Test func listsAndGroupsKeepTheirRemindersThroughEachChange() throws {
		let space = try TestSpace()
		defer { stopUnfinished(space) }

		let planned = try liveResult(["groups", "create", groupName, "--dry-run"], as: GroupResult.self)
		#expect(planned.change == "create" && planned.dryRun && planned.group.id == nil)
		try space.requireOwned()

		let group = try space.createGroup(groupName)
		let groupURL = "x-apple-reminderkit://REMCDList/\(group)/contents"
		let again = try space.resultWithoutChange(["groups", "create", groupName], as: GroupResult.self)
		#expect(again.change == "none" && again.group.id == group && again.group.url == groupURL)

		let plannedList = try write(["lists", "create", first, "--group", groupURL, "--dry-run"])
		#expect(plannedList.change == "create" && plannedList.list.group?.id == group)
		let listID = try space.createList(first, in: group)
		for arguments in [[first], [first, "--group", group], [first, "--group", groupName]] {
			let unchanged = try space.resultWithoutChange(["lists", "create"] + arguments, as: WriteResult.self)
			#expect(unchanged.change == "none" && unchanged.list.id == listID, "\(arguments)")
		}

		let otherID = try space.createList(second)
		let conflict = try refusal(["lists", "create", second, "--group", group], in: space, code: "usage")
		#expect(conflict["hint"] == "reminders lists edit \(otherID) --group \(group)")
		#expect(try row(otherID).group == nil)

		let parent = try space.add("reminders test parent", ["--list", otherID])
		let parentID = try #require(parent.id)
		_ = try space.add("reminders test child", ["--parent", parentID])
		let members = try shownList(otherID)

		let plannedEdit = try liveRun(["lists", "edit", otherID, "--group", group, "--dry-run"])
		#expect(plannedEdit.output.hasPrefix("would edit\t\(second)\t\(groupName)\t"), "\(plannedEdit.output)")
		#expect(try row(otherID).group == nil)
		#expect(try space.editList(otherID, ["--group", group]).change == "edit")
		#expect(try space.editList(otherID, ["--group", group]).change == "none")
		let joined = try #require(try readGroups().first { $0.id == group })
		#expect(Set(joined.lists.map(\.id)) == [listID, otherID])
		#expect(try shownList(otherID) == members)

		#expect(try space.editList(otherID, ["--name", first], name: first).change == "edit")
		let matches = [["show", first], ["lists", "delete", first, "--dry-run"], ["lists", "create", first]]
		for arguments in matches {
			let failure = try refusal(arguments, in: space, code: "ambiguous")
			let message = try #require(failure["message"])
			#expect(message.contains(listID) && message.contains(otherID), "\(message)")
		}
		#expect(try space.editList(otherID, ["--name", second], name: second).change == "edit")
		#expect(try row(otherID).group?.id == group)

		#expect(try space.editList(otherID, ["--no-group"]).change == "edit")
		#expect(try row(otherID).group == nil)
		#expect(try space.editList(otherID, ["--no-group"]).change == "none")
		#expect(try space.editList(otherID, ["--group", groupURL]).change == "edit")

		let renamed = "\(groupName) renamed"
		#expect(try space.renameGroup(group, to: renamed).change == "edit")
		#expect(try space.renameGroup(group, to: renamed).change == "none")
		#expect(try row(listID).group?.name == renamed)

		let asked = try refusal(["groups", "delete", group], in: space, exit: 2, code: "confirmation-required")
		#expect(asked["message"] == "groups delete removes the group '\(renamed)'. Its 2 lists stay. Nothing was deleted.")
		let preview = try liveResult(["groups", "delete", renamed, "--dry-run"], as: GroupResult.self)
		#expect(preview.change == "delete" && preview.dryRun && preview.group.lists.count == 2)
		try space.requireOwned()

		#expect(try space.deleteGroup(group).change == "delete")
		#expect(try row(listID).group == nil)
		#expect(try row(otherID).group == nil)
		#expect(try shownList(otherID) == members)
		#expect(try !readGroups().contains { $0.id == group })
		_ = try refusal(["groups", "delete", group, "--yes", "--dry-run"], in: space, code: "not-found")
		try space.requireOwned()
		try space.requireOutsideUnchanged()
		try space.dismantle()
	}

	@Test func sectionsAndMovesKeepTheFieldsAndRelationships() throws {
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let home = try space.createList(first)
		let away = try space.createList(second)

		let planned = try liveResult(["sections", "create", sectionName, "--list", home, "--dry-run"], as: SectionResult.self)
		#expect(planned.change == "create" && planned.dryRun && planned.section.id == nil)
		let soon = try space.createSection(sectionName, in: home)
		let again = try space.resultWithoutChange(["sections", "create", sectionName, "--list", home], as: SectionResult.self)
		#expect(again.change == "none" && again.section.id == soon)
		let far = try space.createSection(sectionName, in: away)
		let both = try refusal(["sections", "delete", sectionName, "--dry-run"], in: space, code: "ambiguous")
		let message = try #require(both["message"])
		#expect(message.contains(soon) && message.contains(far), "\(message)")
		let scoped = try liveResult(["sections", "--list", away], as: [ShownSection].self)
		#expect(scoped.map(\.id) == [far])
		let named = try liveResult(["sections", "delete", sectionName, "--list", away, "--dry-run"], as: SectionResult.self)
		#expect(named.dryRun && named.section.id == far)
		try space.requireOwned()
		let later = try space.createSection(laterName, in: home)

		let one = try space.add("reminders test one", ["--section", soon])
		#expect(one.list.id == home && one.section?.id == soon)
		let two = try space.add("reminders test two", ["--list", home])
		#expect(two.section == nil)
		let three = try space.add("reminders test three", ["--list", home, "--section", laterName])
		#expect(three.section?.id == later)
		let oneID = try #require(one.id)
		let twoID = try #require(two.id)
		let threeID = try #require(three.id)
		let child = try space.add("reminders test child", ["--parent", oneID])
		let childID = try #require(child.id)
		#expect(child.section?.id == soon)
		#expect(try reminder(oneID).section?.id == soon)
		#expect(try reminder(twoID).section == nil)

		let layout = try shownList(home)
		#expect(Set(layout.sections.map(\.id)) == [soon, later])
		#expect(try shownList(home) == layout)
		let order = layout.sections.map(\.id)
		let sectionMembers = [soon: [oneID, childID], later: [threeID]]
		#expect(layout.reminders.compactMap(\.id) == [twoID] + order.flatMap { sectionMembers[$0] ?? [] })
		let text = try liveRun(["show", home]).output.split(separator: "\n").map(String.init)
		#expect(text.first?.hasPrefix("open\treminders test two\t\(first)\t-\t-\t\(twoID)\t") == true, "\(text)")
		#expect(text.count { $0.hasPrefix("section\t") } == 2)

		let plannedMove = try reminderWrite(["move", twoID, "--section", soon, "--dry-run"])
		#expect(plannedMove.change == "move" && plannedMove.dryRun && plannedMove.reminder?.section?.id == soon)
		#expect(try reminder(twoID).section == nil)
		#expect(try space.move(twoID, ["--section", soon]).change == "move")
		#expect(try space.move(twoID, ["--section", soon]).change == "none")
		#expect(try reminder(oneID).section?.id == soon)
		#expect(try reminder(twoID).section?.id == soon)
		#expect(try reminder(threeID).section?.id == later)

		let before = try reminder(oneID)
		let crossed = try space.move(oneID, ["--list", away])
		#expect(crossed.change == "move")
		let moved = try reminder(oneID)
		#expect(moved.list.id == away && moved.section == nil && moved.parentID == nil)
		#expect(moved.title == before.title && moved.url == before.url && moved.completed == before.completed)
		#expect(moved.subtaskIDs == [childID])
		#expect(try reminder(childID).list.id == away)
		#expect(try reminder(childID).parentID == oneID)
		#expect(try reminder(twoID).section?.id == soon)
		#expect(try space.move(oneID, ["--list", away]).change == "none")

		#expect(try space.move(oneID, ["--list", home]).change == "move")
		#expect(try reminder(oneID).list.id == home)
		#expect(try reminder(oneID).section == nil)
		#expect(try reminder(childID).parentID == oneID)

		#expect(try space.move(threeID, ["--parent", twoID]).change == "move")
		let nested = try reminder(threeID)
		#expect(nested.parentID == twoID && nested.section?.id == soon && nested.title == three.title)
		#expect(try reminder(twoID).subtaskIDs == [threeID])
		#expect(try space.move(threeID, ["--parent", twoID]).change == "none")
		_ = try refusal(["move", threeID, "--parent", threeID], in: space, code: "usage")
		_ = try refusal(["move", oneID, "--parent", twoID], in: space, code: "usage")
		_ = try refusal(["move", twoID, "--parent", threeID], in: space, code: "usage")
		_ = try refusal(["move", twoID, "--section", far, "--list", home], in: space, code: "usage")

		#expect(try space.move(threeID, ["--list", home]).change == "move")
		#expect(try reminder(threeID).parentID == nil)
		#expect(try reminder(threeID).section?.id == soon)
		#expect(try reminder(twoID).subtaskIDs == [])

		let elsewhere = try refusal(["move", oneID, "--section", far], in: space, code: "usage")
		#expect(elsewhere["hint"] == "Name that list: --list \(away)")
		#expect(try reminder(oneID).list.id == home)
		#expect(try space.move(oneID, ["--section", far, "--list", away]).change == "move")
		#expect(try reminder(oneID).list.id == away)
		#expect(try reminder(oneID).section?.id == far)
		#expect(try reminder(childID).list.id == away)
		#expect(try reminder(childID).section?.id == far)
		#expect(try reminder(twoID).section?.id == soon)
		#expect(try reminder(threeID).section?.id == soon)

		let renamed = "\(laterName) renamed"
		#expect(try space.renameSection(later, to: renamed).change == "edit")
		#expect(try space.renameSection(later, to: renamed).change == "none")
		#expect(try space.move(threeID, ["--section", later]).change == "move")
		#expect(try reminder(threeID).section?.name == renamed)
		#expect(try reminder(twoID).section?.id == soon)

		let asked = try refusal(["sections", "delete", soon], in: space, exit: 2, code: "confirmation-required")
		#expect(asked["message"] == "sections delete removes the section '\(sectionName)'. Its 1 reminder stays in the list. Nothing was deleted.")
		let preview = try liveResult(["sections", "delete", soon, "--dry-run"], as: SectionResult.self)
		#expect(preview.change == "delete" && preview.dryRun)
		try space.requireOwned()
		#expect(try space.deleteSection(soon).change == "delete")
		let kept = try reminder(twoID)
		#expect(kept.list.id == home && kept.section == nil && kept.title == two.title)
		#expect(try reminder(threeID).section?.id == later)
		#expect(try reminder(oneID).section?.id == far)
		_ = try refusal(["sections", "delete", soon, "--yes", "--dry-run"], in: space, code: "not-found")
		try space.requireOwned()
		try space.requireOutsideUnchanged()
		try space.dismantle()
	}
}
