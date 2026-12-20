import ArgumentParser
import Foundation
import Testing

private let work = ReminderList(
	id: UUID(uuidString: "AAAAAAAA-1111-4111-8111-111111111111")!,
	name: "Work",
	group: nil,
	incompleteCount: 0
)
private let home = ReminderList(
	id: UUID(uuidString: "AAAAAAAA-2222-4111-8111-111111111111")!,
	name: "Home",
	group: nil,
	incompleteCount: 0
)
private let today = DueDate(year: 2030, month: 1, day: 2)
private let errands = SmartList(
	id: UUID(uuidString: "DDDDDDDD-1111-4111-8111-111111111111")!,
	name: "Errands",
	filter: ReminderFilter(tags: ["errand"])
)

private func reminder(
	number: Int = 1,
	listID: UUID = work.id,
	due: DueDate? = nil,
	flagged: Bool = false,
	completed: Bool = false,
	tags: [String] = []
) -> Reminder {
	var reminder = Reminder(
		id: UUID(uuidString: "1111111\(number)-1111-4111-8111-111111111111")!,
		title: "Plan",
		listID: listID,
		parentID: nil,
		isCompleted: completed,
		created: Date(timeIntervalSince1970: 10)
	)
	reminder.due = due
	reminder.isFlagged = flagged
	reminder.tags = tags
	return reminder
}

private func json(_ data: Data) throws -> NSDictionary {
	try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
}

struct ReminderFilterTests {
	@Test func needsEachNamedTagWithNoRegardToCapitalLetters() {
		let filter = ReminderFilter(tags: ["Errand", "home"])

		#expect(filter.matches(reminder(tags: ["errand", "Home"]), today: today))
		#expect(!filter.matches(reminder(tags: ["errand"]), today: today))
	}

	@Test func matchesTheFlagTheDayAndTheList() {
		let filter = ReminderFilter(isFlagged: true, due: .today, listIDs: [work.id])
		let morning = DueDate(year: 2030, month: 1, day: 2, time: DueDate.Time(hour: 9, minute: 0))

		#expect(filter.matches(reminder(due: today, flagged: true), today: today))
		#expect(filter.matches(reminder(due: morning, flagged: true), today: today))
		#expect(!filter.matches(reminder(due: today), today: today))
		#expect(!filter.matches(reminder(flagged: true), today: today))
		#expect(!filter.matches(reminder(due: DueDate(year: 2030, month: 1, day: 1), flagged: true), today: today))
		#expect(!filter.matches(reminder(listID: home.id, due: today, flagged: true), today: today))
	}

	@Test func matchesADayOrAnExactTime() {
		let morning = DueDate(year: 2030, month: 1, day: 2, time: DueDate.Time(hour: 9, minute: 0))

		#expect(ReminderFilter(due: .on(today)).matches(reminder(due: morning), today: today))
		#expect(ReminderFilter(due: .on(morning)).matches(reminder(due: morning), today: today))
		#expect(!ReminderFilter(due: .on(morning)).matches(reminder(due: today), today: today))
	}

	@Test func readsTheDueOption() {
		let now = Date(timeIntervalSince1970: 1_893_578_400)
		let calendar = Calendar.ofTheMac

		#expect(DueFilter("today", now: now, calendar: calendar) == .today)
		#expect(DueFilter("2030-01-02", now: now, calendar: calendar) == .on(today))
		#expect(DueFilter("tomorrow", now: now, calendar: calendar) != nil)
		#expect(DueFilter("next monday", now: now, calendar: calendar) == nil)
	}

	@Test func putsTheSameRemindersInEachBuiltInListAsRemindersDoes() {
		let overdue = reminder(number: 1, due: DueDate(year: 2029, month: 12, day: 31))
		let due = reminder(number: 2, due: today)
		let later = reminder(number: 3, due: DueDate(year: 2030, month: 1, day: 3))
		let flagged = reminder(number: 4, flagged: true)
		let done = reminder(number: 5, due: today, flagged: true, completed: true)
		let all = [overdue, due, later, flagged, done]
		func members(_ list: BuiltInList, completed: Bool = false) -> [Reminder] {
			all.filter { list.holds($0, today: today, completed: completed) }
		}

		#expect(members(.today) == [overdue, due])
		#expect(members(.scheduled) == [overdue, due, later])
		#expect(members(.flagged) == [flagged])
		#expect(members(.all) == [overdue, due, later, flagged])
		#expect(members(.completed) == [done])
		#expect(members(.today, completed: true) == [overdue, due, done])
	}
}

struct SmartFilterDataTests {
	@Test func writesTheFormThatRemindersReads() throws {
		let filter = ReminderFilter(tags: ["a", "B"], isFlagged: true, due: .on(today), listIDs: [work.id])

		let names: NSDictionary = ["include": ["a", "B"], "exclude": [String](), "operation": "and"]

		#expect(try json(filter.smartListData()) == [
			"date": ["onDate": "02-01-2030"],
			"flagged": true,
			"hashtags": ["hashtags": names],
			"lists": ["exclude": [String](), "include": [work.id.uuidString]],
			"operation": "and",
		] as NSDictionary)
		#expect(try json(ReminderFilter(due: .today).smartListData()) == [
			"date": ["today": false], "operation": "and",
		] as NSDictionary)
		#expect(try json(ReminderFilter(tags: ["a", "B"], isFlagged: true).smartListData()) == [
			"flagged": true, "hashtags": ["hashtags": ["a", "B"]],
		] as NSDictionary)
	}

	@Test func readsTheLongFormOfATagFilter() {
		let data = Data(#"{"hashtags":{"hashtags":{"include":["a"],"exclude":[],"operation":"and"}},"operation":"and"}"#.utf8)

		#expect(ReminderFilter(smartListData: data) == ReminderFilter(tags: ["a"]))
	}

	@Test(arguments: [
		ReminderFilter(tags: ["a"]), ReminderFilter(isFlagged: true), ReminderFilter(due: .today),
		ReminderFilter(due: .on(today)), ReminderFilter(listIDs: [work.id, home.id]),
		ReminderFilter(tags: ["a", "b"], isFlagged: true, due: .today, listIDs: [home.id]),
	])
	func readsTheFilterThatItWrites(filter: ReminderFilter) throws {
		#expect(ReminderFilter(smartListData: try filter.smartListData()) == filter)
	}

	@Test func readsAFilterThatLeavesOutTheOperation() {
		let data = Data(#"{"hashtags":{"hashtags":["a"]}}"#.utf8)

		#expect(ReminderFilter(smartListData: data) == ReminderFilter(tags: ["a"]))
	}

	@Test(arguments: [
		"", "{}", "[]", #"{"priorities":["high"]}"#, #"{"flagged":false}"#, #"{"flagged":true,"location":{}}"#,
		#"{"flagged":true,"hashtags":{"hashtags":["a"]},"operation":"or"}"#, #"{"date":{"today":true}}"#,
		#"{"date":{"noDate":""}}"#, #"{"date":{"onDate":"31-02-2030"}}"#, #"{"hashtags":{"any":""}}"#,
		#"{"hashtags":{"hashtags":{"include":["a"],"exclude":["b"],"operation":"or"}}}"#,
		#"{"lists":{"include":[],"exclude":[]}}"#, #"{"lists":{"include":["x"],"exclude":[]}}"#,
	])
	func readsNoPartOfAFilterThatItCannotEvaluate(text: String) {
		#expect(ReminderFilter(smartListData: Data(text.utf8)) == nil)
	}

	@Test(arguments: [
		#"{"hashtags":{"hashtags":["a"],"extra":["b"]}}"#,
		#"{"hashtags":{"hashtags":{"include":["a"],"exclude":[],"operation":"and","extra":["b"]}}}"#,
		#"{"hashtags":{"hashtags":{"include":["a"],"exclude":[],"operation":"xor"}}}"#,
		#"{"hashtags":{"hashtags":{"include":["a"],"exclude":[],"operation":1}}}"#,
		#"{"lists":{"include":["AAAAAAAA-1111-4111-8111-111111111111"],"exclude":[],"extra":["b"]}}"#,
		#"{"flagged":true,"operation":"xor"}"#,
		#"{"flagged":true,"operation":1}"#,
		#"{"hashtags":{"hashtags":["a"],"hashtags":["b"]}}"#,
		#"{"hashtags":{"hashtags":["a"]},"hashtags":{"hashtags":["b"]}}"#,
		#"{"lists":{"include":["AAAAAAAA-1111-4111-8111-111111111111"],"include":["b"],"exclude":[]}}"#,
	])
	func readsNoFilterThatHasAPartItWouldDrop(text: String) {
		#expect(ReminderFilter(smartListData: Data(text.utf8)) == nil)
	}

	@Test(arguments: [
		(#"{"hashtags":{"hashtags":{"include":["a"],"exclude":[],"operation":"or"}},"operation":"or"}"#,
			ReminderFilter(tags: ["a"])),
		(#"{"hashtags":{"hashtags":{"include":["a","b"],"exclude":[],"operation":"and"}},"operation":"and"}"#,
			ReminderFilter(tags: ["a", "b"])),
		(#"{"hashtags":{"hashtags":{"include":["a"],"exclude":[]}}}"#, ReminderFilter(tags: ["a"])),
		(#"{"lists":{"include":["AAAAAAAA-1111-4111-8111-111111111111"],"exclude":[]},"operation":"and"}"#,
			ReminderFilter(listIDs: [work.id])),
		(#"{"flagged":true,"operation":"or"}"#, ReminderFilter(isFlagged: true)),
		(#"{"hashtags":{"hashtags":["a:b","c\":d","e\\"]}}"#, ReminderFilter(tags: ["a:b", "c\":d", "e\\"])),
	])
	func readsEachFormThatDropsNothing(text: String, filter: ReminderFilter) {
		#expect(ReminderFilter(smartListData: Data(text.utf8)) == filter)
	}
}

struct SmartListReferenceTests {
	private let other = SmartList(
		id: UUID(uuidString: "DDDDDDDD-2222-4111-8111-111111111111")!,
		name: "Work",
		filter: nil
	)

	private func resolve(_ reference: String, _ smartLists: [SmartList], lists: [ReminderList] = [work, home]) throws -> ShowTarget {
		try ShowTarget.resolve(reference, lists: lists, smartLists: smartLists, reminders: [reminder()])
	}

	@Test(arguments: [
		"Errands", "DDDDDDDD-1111", "dddddddd-1111-4111-8111-111111111111",
		"x-apple-reminderkit://REMCDSmartList/DDDDDDDD-1111-4111-8111-111111111111/contents",
		"x-apple-reminderkit://remcdsmartlist/DDDDDDDD-1111-4111-8111-111111111111",
	])
	func findsASmartListByItsNameIDOrURL(reference: String) throws {
		#expect(try resolve(reference, [errands]) == .smartList(errands))
		#expect(try SmartList.resolve(reference, in: [errands, other]) == errands)
	}

	@Test func takesANameOnlyWithTheSameCapitalLetters() {
		#expect(throws: ReminderReferenceError.noListOrReminder("errands")) { try resolve("errands", [errands]) }
		#expect(throws: SmartListReferenceError.notFound("errands")) { try SmartList.resolve("errands", in: [errands]) }
	}

	@Test func namesEachMatchWhenAListAndASmartListHaveOneName() {
		#expect(throws: ReminderReferenceError.ambiguousListOrReminder("Work", [work.id, other.id])) {
			try resolve("Work", [errands, other])
		}
		#expect(throws: SmartListReferenceError.ambiguous("Work", [other, other])) {
			try SmartList.resolve("Work", in: [other, other])
		}
	}

	@Test(arguments: [
		("today", BuiltInList.today), ("scheduled", .scheduled), ("flagged", .flagged), ("all", .all),
		("completed", .completed), ("x-apple-reminderkit://allreminders/contents", .all),
		("x-apple-reminderkit://today/contents", .today),
	])
	func findsABuiltInListByItsNameOrURL(reference: String, list: BuiltInList) throws {
		#expect(try resolve(reference, [errands]) == .builtIn(list))
	}

	@Test func asksForTheURLOrTheIDWhenABuiltInNameIsAlsoAListName() throws {
		let flagged = ReminderList(id: work.id, name: "flagged", group: nil, incompleteCount: 0)

		#expect(throws: ReminderReferenceError.ambiguousWithBuiltIn("flagged", .flagged, [work.id])) {
			try resolve("flagged", [], lists: [flagged])
		}
		#expect(try resolve(BuiltInList.flagged.url, [], lists: [flagged]) == .builtIn(.flagged))
		let failure = CommandFailure(ReminderReferenceError.ambiguousWithBuiltIn("flagged", .flagged, [work.id]))
		#expect(failure.code == "ambiguous" && failure.exitCode == 1)
		#expect(failure.message.contains(work.id.uuidString))
		#expect(failure.hint.contains("x-apple-reminderkit://flagged/contents"))
	}
}

struct SmartListCommandTests {
	@Test func readsTheFiltersOfShowAndCreate() throws {
		let show = try Show.parse(["--list", "Work", "--section", "Next", "--flagged", "--due", "today", "--tag", "a"])
		#expect(show.list == "Work" && show.section == "Next" && show.flagged && show.due == "today" && show.tags == ["a"])
		let create = try SmartLists.Create.parse(["Errands", "--tag", "#a", "--flagged", "--due", "2030-01-02"])
		#expect(try create.filter(listIDs: [work.id]) == ReminderFilter(
			tags: ["a"], isFlagged: true, due: .on(today), listIDs: [work.id]
		))
	}

	@Test(arguments: [
		["show", "--due", "soon"], ["smart-lists", "create", "Errands"], ["smart-lists", "create", " ", "--flagged"],
		["smart-lists", "create", "Errands", "--section", "Next"], ["smart-lists", "create", "Errands", "--tag", "a b"],
		["smart-lists", "create", "Errands", "--due", "2030-01-02T09:00"],
		["smart-lists", "create", "Errands", "--due", "soon"], ["smart-lists", "create", "Errands", "--completed"],
		["smart-lists", "delete"],
	])
	func refusesFiltersThatItCannotUse(arguments: [String]) {
		#expect(throws: (any Error).self) { try Reminders.parseAsRoot(arguments) }
	}

	@Test(arguments: [["show", "--flagged"], ["show", "--due", "tomorrow"], ["show", "--list", "Work"], ["show", "--section", "A"]])
	func showsAViewWithOnlyAFilter(arguments: [String]) throws {
		_ = try Reminders.parseAsRoot(arguments)
	}

	@Test func explainsThatASmartListCannotFilterBySection() {
		#expect {
			try Reminders.parseAsRoot(["smart-lists", "create", "Errands", "--section", "Next"])
		} throws: { error in
			Reminders.message(for: error).contains("section")
		}
	}

	@Test func asksForYesBeforeItDeletesASmartList() {
		let failure = CommandFailure.confirmationRequired(deleting: errands, asJSON: true)

		#expect(failure.exitCode == 2 && failure.code == "confirmation-required")
		#expect(failure.message.contains("Its reminders stay."))
		#expect(failure.hint.contains("reminders smart-lists delete \(errands.id.uuidString) --yes --json"))
		#expect(failure.hint.contains("--dry-run --json"))
	}

	@Test func printsEachSmartListWithItsIDURLAndFilter() throws {
		let unread = SmartList(id: work.id, name: "Other", filter: nil)
		let text = SmartListOutput.text([errands, unread]).split(separator: "\n").map(String.init)

		#expect(text == [
			"Errands\t\(errands.id.uuidString)\t\(errands.url)\ttag=errand",
			"Other\t\(work.id.uuidString)\t\(unread.url)\tunreadable",
		])
		let rows = try #require(try JSONSerialization.jsonObject(with: Data(SmartListOutput.json([errands, unread]).utf8))
			as? [NSDictionary])
		#expect(rows.first == [
			"id": errands.id.uuidString, "name": "Errands", "url": errands.url,
			"filter": ["tags": ["errand"], "flagged": false, "due": NSNull(), "listIDs": [String]()],
		] as NSDictionary)
		#expect(rows.last?["filter"] is NSNull)
	}

	@Test func printsTheChangeOfASmartList() throws {
		let change = SmartListChange(kind: .create, dryRun: true, id: nil, name: "Errands", filter: errands.filter)

		#expect(SmartListOutput.text(change) == "would create\tErrands\t-\t-\ttag=errand")
		let row = try #require(try JSONSerialization.jsonObject(with: Data(SmartListOutput.json(change).utf8)) as? NSDictionary)
		#expect(row["change"] as? String == "create" && row["dryRun"] as? Bool == true)
		#expect((row["smartList"] as? NSDictionary)?["id"] is NSNull)
	}
}
