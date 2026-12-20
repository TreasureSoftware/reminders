import ArgumentParser
import Foundation
import Testing

private func id(_ digit: String) -> UUID {
	UUID(uuidString: "\(String(repeating: digit, count: 8))-1111-4111-8111-111111111111")!
}

private let home = ReminderList(id: id("A"), name: "Home", group: nil, incompleteCount: 3)
private let work = ReminderList(id: id("B"), name: "Work", group: ReminderGroup(id: id("9"), name: "Office"), incompleteCount: 1)
private let office = ReminderGroup(id: id("9"), name: "Office")
private let otherOffice = ReminderGroup(id: id("8"), name: "Office")
private let later = ReminderSection(id: id("C"), name: "Later", listID: home.id)
private let soon = ReminderSection(id: id("D"), name: "Soon", listID: home.id)
private let workLater = ReminderSection(id: id("E"), name: "Later", listID: work.id)
private let allSections = [later, soon, workLater]

private func reminder(_ digit: String, list: ReminderList = home, parent: String? = nil, at second: Double) -> Reminder {
	Reminder(
		id: id(digit),
		title: "title \(digit)",
		listID: list.id,
		parentID: parent.map(id),
		isCompleted: false,
		created: Date(timeIntervalSince1970: second)
	)
}

private let first = reminder("1", at: 1)
private let child = reminder("2", parent: "1", at: 2)
private let second = reminder("3", at: 3)
private let third = reminder("4", at: 4)
private let everyReminder = [first, child, second, third]

private func moving(
	_ reminder: Reminder,
	from current: ReminderSection? = nil,
	list: String? = nil,
	section: String? = nil,
	parent: String? = nil
) throws -> ReminderPlacement {
	try ReminderPlacement.resolve(
		moving: reminder,
		from: current,
		list: list,
		section: section,
		parent: parent,
		lists: [home, work],
		reminders: everyReminder,
		sections: allSections
	)
}

struct ContainerReferenceTests {
	@Test(arguments: [
		"Office", "99999999-1111-4111-8111-111111111111", "99999999",
		"x-apple-reminderkit://REMCDList/99999999-1111-4111-8111-111111111111/contents",
	])
	func findsAGroupByNameIDPrefixAndURL(reference: String) throws {
		#expect(try ReminderGroup.resolve(reference, in: [office]) == office)
	}

	@Test func givesEveryGroupThatMatches() {
		#expect(throws: ContainerReferenceError.ambiguousGroup("Office", [office, otherOffice])) {
			try ReminderGroup.resolve("Office", in: [office, otherOffice])
		}
		#expect(throws: ContainerReferenceError.groupNotFound("Home")) {
			try ReminderGroup.resolve("Home", in: [office])
		}
	}

	@Test(arguments: [
		"Soon", "DDDDDDDD-1111-4111-8111-111111111111", "dddddddd",
		"x-apple-reminderkit://REMCDListSection/DDDDDDDD-1111-4111-8111-111111111111",
		"x-apple-reminderkit://REMCDListSection/DDDDDDDD-1111-4111-8111-111111111111/contents",
	])
	func findsASectionByNameIDPrefixAndURL(reference: String) throws {
		#expect(try ReminderSection.resolve(reference, in: allSections) == soon)
	}

	@Test func givesEverySectionThatMatchesAndSearchesOnlyTheNamedList() throws {
		#expect(throws: ContainerReferenceError.ambiguousSection("Later", [later, workLater])) {
			try ReminderSection.resolve("Later", in: allSections)
		}
		#expect(try ReminderSection.resolve("Later", in: work, sections: allSections, lists: [home, work]) == workLater)
		#expect(throws: ReminderPlacementError.sectionInAnotherList(home)) {
			try ReminderSection.resolve("Soon", in: work, sections: allSections, lists: [home, work])
		}
		#expect(throws: ContainerReferenceError.sectionNotFound("Never")) {
			try ReminderSection.resolve("Never", in: work, sections: allSections, lists: [home, work])
		}
	}
}

struct AddPlacementTests {
	private func adding(list: String? = nil, section: String? = nil) throws -> ReminderPlacement {
		try ReminderPlacement.resolve(
			list: list,
			section: section,
			parent: nil,
			defaultListID: work.id,
			lists: [home, work],
			reminders: everyReminder,
			sections: allSections
		)
	}

	@Test func aSectionNamesItsList() throws {
		#expect(try adding(section: "Soon") == ReminderPlacement(list: home, parent: nil, section: soon))
		#expect(try adding(list: "Work", section: "Later") == ReminderPlacement(list: work, parent: nil, section: workLater))
		#expect(throws: ContainerReferenceError.ambiguousSection("Later", [later, workLater])) {
			try adding(section: "Later")
		}
		#expect(throws: ReminderPlacementError.sectionInAnotherList(home)) {
			try adding(list: "Work", section: "Soon")
		}
	}
}

struct MovePlacementTests {
	@Test func aMoveToTheCurrentPlaceChangesNothing() throws {
		#expect(try moving(second, from: soon, list: "Home").holds(second, in: soon))
		#expect(try moving(second, from: soon, section: "Soon").holds(second, in: soon))
		#expect(try moving(child, from: soon, parent: first.id.uuidString).holds(child, in: soon))
	}

	@Test func aMoveToAnotherListLeavesTheSection() throws {
		let placement = try moving(second, from: soon, list: "Work")

		#expect(placement == ReminderPlacement(list: work, parent: nil, section: nil))
		#expect(!placement.holds(second, in: soon))
	}

	@Test func aSectionIsSearchedInTheListOfTheReminder() throws {
		#expect(try moving(second, section: "Later") == ReminderPlacement(list: home, parent: nil, section: later))
		#expect(try moving(second, list: "Work", section: "Later") == ReminderPlacement(list: work, parent: nil, section: workLater))
	}

	@Test func aSubtaskThatMovesToItsListBecomesATopReminderInTheSameSection() throws {
		let placement = try moving(child, from: soon, list: "Home")

		#expect(placement == ReminderPlacement(list: home, parent: nil, section: soon))
		#expect(!placement.holds(child, in: soon))
	}

	@Test func aReminderBecomesASubtaskOfAnotherReminder() throws {
		#expect(try moving(second, parent: third.id.uuidString) == ReminderPlacement(list: home, parent: third, section: nil))
		#expect(throws: ReminderPlacementError.parentIsItself) {
			try moving(second, parent: second.id.uuidString)
		}
		#expect(throws: ReminderPlacementError.parentIsSubtask(child)) {
			try moving(second, parent: child.id.uuidString)
		}
		#expect(throws: ReminderPlacementError.parentHasSubtasks(first)) {
			try moving(first, parent: third.id.uuidString)
		}
		#expect(throws: ReminderPlacementError.parentInAnotherList(home)) {
			try moving(second, list: "Work", parent: third.id.uuidString)
		}
	}
}

struct ListSectionLayoutTests {
	@Test func printsTheRemindersWithNoSectionFirstAndThenEachSection() {
		let parts = ListSectionLayout.parts(
			of: [third, second, child, first],
			sections: [soon, later],
			sectionIDs: [first.id: later.id, child.id: soon.id, third.id: later.id]
		)

		#expect(parts.map(\.section) == [nil, soon, later])
		#expect(parts.map(\.reminders) == [[second], [], [first, child, third]])
	}

	@Test func aSubtaskHasTheSectionOfItsParent() {
		let inherited = ListSectionLayout.sectionIDs(inheritedBy: everyReminder, from: [first.id: later.id, child.id: soon.id])

		#expect(inherited == [first.id: later.id, child.id: later.id])
	}
}

struct ContainerOutputTests {
	private let output = ReminderOutput(
		lists: [home, work],
		reminders: everyReminder,
		sections: allSections,
		sectionIDs: [second.id: soon.id]
	)

	private var sectionJSON: String {
		"{\"id\":\"\(soon.id)\",\"name\":\"Soon\",\"url\":\"\(soon.url)\"}"
	}

	private var reminderJSON: String {
		"{\"attachments\":[],\"completed\":false,\"due\":null,\"flagged\":false,\"id\":\"\(second.id)\",\"link\":null,"
			+ "\"list\":{\"id\":\"\(home.id)\",\"name\":\"Home\",\"url\":\"\(home.url)\"},\"location\":null,\"notes\":null,"
			+ "\"parentID\":null,\"priority\":\"none\",\"repeat\":null,\"section\":\(sectionJSON),\"subtaskIDs\":[],"
			+ "\"tags\":[],\"title\":\"title 3\",\"url\":\"\(second.url)\"}"
	}

	@Test func writesAListWithItsSectionsAndReminders() throws {
		let parts = [ListSectionLayout.Part(section: nil, reminders: []), ListSectionLayout.Part(section: soon, reminders: [second])]

		#expect(try output.json(parts) == "{\"reminders\":[\(reminderJSON)],\"sections\":[\(sectionJSON)]}")
		#expect(try output.text(parts) == "section\tSoon\tHome\t\(soon.id)\t\(soon.url)\n"
			+ "open\ttitle 3\tHome\tSoon\t-\t\(second.id)\t\(second.url)")
	}

	@Test func writesAMoveAndAnUnchangedReminder() throws {
		let target = ReminderPlacement(list: work, parent: nil, section: nil)

		#expect(try output.text(.moved(second, to: target, dryRun: true)) == "would move\topen\ttitle 3\tWork\t-\t-\t\(second.id)\t\(second.url)")
		#expect(try output.text(.moved(second, to: nil, dryRun: false)) == "unchanged\topen\ttitle 3\tHome\tSoon\t-\t\(second.id)\t\(second.url)")
		#expect(try output.json(.moved(second, to: nil, dryRun: false)) == "{\"change\":\"none\",\"dryRun\":false,\"reminder\":\(reminderJSON)}")
	}

	@Test func writesEachGroupWithItsLists() throws {
		let groups = [ListGroup(group: office, lists: [work])]

		#expect(ContainerOutput.text(groups) == "Office\t\(office.id)\t\(office.url)\tWork")
		#expect(
			try ContainerOutput.json(groups)
				== "[{\"id\":\"\(office.id)\",\"lists\":[{\"id\":\"\(work.id)\",\"name\":\"Work\",\"url\":\"\(work.url)\"}],"
				+ "\"name\":\"Office\",\"url\":\"\(office.url)\"}]"
		)
	}

	@Test func writesAPlannedGroupAndAPlannedSection() throws {
		let group = GroupChange(kind: .create, dryRun: true, name: "Office", group: nil)
		let section = SectionChange(kind: .create, dryRun: true, name: "Soon", list: home, section: nil)

		#expect(ContainerOutput.text(group) == "would create\tOffice\t-\t-\t")
		#expect(
			try ContainerOutput.json(group)
				== "{\"change\":\"create\",\"dryRun\":true,\"group\":{\"id\":null,\"lists\":[],\"name\":\"Office\",\"url\":null}}"
		)
		#expect(ContainerOutput.text(section) == "would create\tSoon\tHome\t-\t-")
		#expect(
			try ContainerOutput.json(section)
				== "{\"change\":\"create\",\"dryRun\":true,\"section\":{\"id\":null,"
				+ "\"list\":{\"id\":\"\(home.id)\",\"name\":\"Home\",\"url\":\"\(home.url)\"},\"name\":\"Soon\",\"url\":null}}"
		)
	}

	@Test func writesEachSectionWithItsList() throws {
		#expect(try ContainerOutput.text([soon], in: [home]) == "Soon\tHome\t\(soon.id)\t\(soon.url)")
		#expect(
			try ContainerOutput.json([soon], in: [home])
				== "[{\"id\":\"\(soon.id)\",\"list\":{\"id\":\"\(home.id)\",\"name\":\"Home\",\"url\":\"\(home.url)\"},"
				+ "\"name\":\"Soon\",\"url\":\"\(soon.url)\"}]"
		)
	}

	@Test func saysThatAnEditedListWasEdited() {
		let change = ListChange(kind: .edit, dryRun: true, name: "Home", list: home, removedReminderCount: 0)

		#expect(ListOutput.text(change).hasPrefix("would edit\tHome\t"))
	}
}

struct ContainerFailureTests {
	@Test func aGroupAndASectionNeedYes() {
		let group = CommandFailure.confirmationRequired(deleting: ListGroup(group: office, lists: [work]), asJSON: true)
		let section = CommandFailure.confirmationRequired(deleting: soon, reminderCount: 1, asJSON: false)

		#expect(group.code == "confirmation-required")
		#expect(group.exitCode == 2)
		#expect(group.message == "groups delete removes the group 'Office'. Its 1 list stays. Nothing was deleted.")
		#expect(
			group.hint == "Run 'reminders groups delete \(office.id) --yes --json' to delete, "
				+ "or 'reminders groups delete \(office.id) --dry-run --json' to see the change."
		)
		#expect(section.exitCode == 2)
		#expect(section.message == "sections delete removes the section 'Soon'. Its 1 reminder stays in the list. Nothing was deleted.")
		#expect(
			section.hint == "Run 'reminders sections delete \(soon.id) --yes' to delete, "
				+ "or 'reminders sections delete \(soon.id) --dry-run' to see the change."
		)
	}

	@Test func namesEveryMatchAndTheCorrectCommand() {
		let groups = CommandFailure(ContainerReferenceError.ambiguousGroup("Office", [office, otherOffice]))
		let sections = CommandFailure(ContainerReferenceError.ambiguousSection("Later", [later, workLater]))
		let conflict = CommandFailure(ListPlacementError.inAnotherGroup(home, office))

		#expect([groups.code, sections.code, conflict.code] == ["ambiguous", "ambiguous", "usage"])
		#expect(groups.message.contains(office.id.uuidString) && groups.message.contains(otherOffice.id.uuidString))
		#expect(sections.message.contains(later.id.uuidString) && sections.message.contains(workLater.id.uuidString))
		#expect(conflict.hint == "reminders lists edit \(home.id) --group \(office.id)")
		#expect(CommandFailure(ContainerReferenceError.groupNotFound("x")).code == "not-found")
		#expect(CommandFailure(ContainerReferenceError.sectionNotFound("x")).code == "not-found")
		for error: ReminderPlacementError in [.sectionInAnotherList(home), .parentIsItself, .parentHasSubtasks(first)] {
			#expect(CommandFailure(error).code == "usage")
			#expect(CommandFailure(error).exitCode == 1)
		}
	}
}

struct ContainerCommandTests {
	@Test func aSectionCommandReceivesTheListThatItNames() throws {
		func parse(_ arguments: [String]) throws -> ParsableCommand {
			try Reminders.parseAsRoot(["sections"] + arguments)
		}

		#expect(try (parse(["--list", "Home"]) as? Sections.Print)?.list == "Home")
		#expect(try (parse([]) as? Sections.Print)?.list == nil)
		#expect(try (parse(["create", "Soon", "--list", "Home"]) as? Sections.Create)?.list == "Home")
		#expect(try (parse(["edit", "Soon", "--name", "Later", "--list", "Home"]) as? Sections.Edit)?.list == "Home")
		#expect(try (parse(["delete", "Soon", "--list", "Home"]) as? Sections.Delete)?.list == "Home")
		#expect(try (parse(["delete", "--list", "Home", "Soon", "--json"]) as? Sections.Delete)?.output.wantsJSON == true)
	}

	private static let refused: [(ParsableCommand.Type, [String])] = [
		(Lists.Create.self, ["Groceries", "--group", ""]),
		(Lists.Edit.self, ["Groceries"]),
		(Lists.Edit.self, ["Groceries", "--name", " "]),
		(Lists.Edit.self, ["Groceries", "--group", "Home", "--no-group"]),
		(Groups.Create.self, [" "]),
		(Groups.Edit.self, ["Home", "--name", ""]),
		(Sections.Create.self, [" ", "--list", "Groceries"]),
		(Sections.Edit.self, ["Soon", "--name", ""]),
		(Add.self, ["Milk", "--section", "Soon", "--parent", "1A2B3C4D"]),
		(Move.self, ["1A2B3C4D"]),
		(Move.self, ["1A2B3C4D", "--section", "Soon", "--parent", "1A2B3C4D"]),
		(Move.self, ["3", "--list", "Groceries"]),
	]

	@Test(arguments: 0..<12)
	func refusesACommandBeforeItReadsReminders(index: Int) {
		let (command, arguments) = Self.refused[index]

		#expect(throws: (any Error).self, "\(arguments)") {
			_ = try command.parse(arguments)
		}
	}
}
