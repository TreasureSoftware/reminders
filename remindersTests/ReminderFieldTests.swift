import ArgumentParser
import Foundation
import Testing

private let budapest: Calendar = {
	var calendar = Calendar(identifier: .gregorian)
	calendar.timeZone = TimeZone(identifier: "Europe/Budapest")!
	return calendar
}()

private func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
	budapest.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

private let christmas = DueDate(year: 2026, month: 12, day: 24)
private let christmasMorning = DueDate(year: 2026, month: 12, day: 24, time: DueDate.Time(hour: 9, minute: 5))
private let weekly = RepeatRule(frequency: .weekly, interval: 1)
private let place = LocationAlert(latitude: 47.4979, longitude: 19.0402, proximity: .arriving)

private let work = ReminderList(
	id: UUID(uuidString: "AAAAAAAA-1111-4111-8111-111111111111")!,
	name: "Work",
	group: nil,
	incompleteCount: 1
)

private let plain = Reminder(
	id: UUID(uuidString: "11111111-1111-4111-8111-111111111111")!,
	title: "Plan",
	listID: work.id,
	parentID: nil,
	isCompleted: false,
	created: Date(timeIntervalSince1970: 10)
)

private let full: Reminder = {
	var reminder = plain
	reminder.notes = "one\ntwo"
	reminder.link = "https://example.com/a"
	reminder.priority = .high
	reminder.isFlagged = true
	reminder.due = christmasMorning
	reminder.repeatRule = RepeatRule(frequency: .monthly, interval: 2)
	reminder.location = LocationAlert(latitude: 47.5, longitude: 19, proximity: .leaving, radius: 250, title: "Office")
	return reminder
}()

private func edit(_ change: (inout ReminderEdit) -> Void) -> ReminderEdit {
	var edit = ReminderEdit()
	change(&edit)
	return edit
}

struct DueDateTests {
	@Test(arguments: [
		("2026-12-24", christmas),
		("2026-12-24T09:05", christmasMorning),
		("today", DueDate(year: 2026, month: 12, day: 31)),
		("tomorrow", DueDate(year: 2027, month: 1, day: 1)),
	])
	func readsEachAcceptedForm(text: String, expected: DueDate) {
		#expect(DueDate(text, now: moment(2026, 12, 31, 23), calendar: budapest) == expected)
	}

	@Test(arguments: [
		"next monday", "", "2026-13-01", "2026-02-30", "2026-12-24 09:00", "2026-12-24T25:00", "2026-12-24T09:60",
		"2027-03-28T02:30", "24-12-2026", "2026-1-2", "2026-12-24T09:00:00", "Today",
	])
	func refusesEveryOtherFormAndATimeThatDoesNotExist(text: String) {
		#expect(DueDate(text, now: moment(2026, 12, 20), calendar: budapest) == nil)
	}

	@Test func givesADayNoTimeAndNoTimeZone() {
		let day = christmas.components(in: budapest)
		let timed = christmasMorning.components(in: budapest)

		#expect(day.year == 2026 && day.month == 12 && day.day == 24)
		#expect(day.hour == nil && day.minute == nil && day.timeZone == nil)
		#expect(timed.hour == 9 && timed.minute == 5 && timed.timeZone == budapest.timeZone)
	}

	@Test func showsAStoredTimeInTheTimeZoneOfTheMac() {
		let stored = DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 12, day: 24, hour: 8, minute: 5)
		let floating = DateComponents(year: 2026, month: 12, day: 24, hour: 9, minute: 5)

		#expect(DueDate(stored, calendar: budapest) == christmasMorning)
		#expect(DueDate(floating, calendar: budapest) == christmasMorning)
		#expect(DueDate(christmas.components(in: budapest), calendar: budapest) == christmas)
		#expect([christmas.text, christmasMorning.text] == ["2026-12-24", "2026-12-24T09:05"])
	}
}

struct ReminderValueTests {
	@Test(arguments: [(0, Priority.none), (1, .high), (4, .high), (5, .medium), (6, .low), (9, .low)])
	func readsThePriorityNumbersOfReminders(number: Int, priority: Priority) {
		#expect(Priority(number: number) == priority)
	}

	@Test func writesThePriorityNumbersOfReminders() {
		#expect(Priority.allCases.map(\.number) == [0, 9, 5, 1])
	}

	@Test func readsALatitudeAndALongitude() {
		let south = LocationAlert.coordinate("-33.8688,151.2093")

		#expect(south?.latitude == -33.8688 && south?.longitude == 151.2093)
	}

	@Test(arguments: ["47", "47,19,1", "91,0", "0,181", "north,south", "nan,0", "inf,0", "47, 19", ""])
	func refusesAPlaceThatIsNotOnTheEarth(text: String) {
		#expect(LocationAlert.coordinate(text) == nil)
	}

	@Test func changesOnlyTheNamedFields() throws {
		let changed = try full.applying(
			edit {
				$0.title = "Ship"
				$0.priority = .low
			}
		)

		var expected = full
		expected.title = "Ship"
		expected.priority = .low
		#expect(changed == expected)
	}

	@Test func clearsEachField() throws {
		let cleared = try full.applying(
			edit {
				$0.notes = .clear
				$0.link = .clear
				$0.priority = Priority.none
				$0.isFlagged = false
				$0.due = .clear
				$0.repeatRule = .clear
				$0.location = .clear
			}
		)

		#expect(cleared == plain)
	}

	@Test func changesNothingWhenEachValueIsAlreadyThere() throws {
		let same = edit {
			$0.title = full.title
			$0.notes = .set("one\ntwo")
			$0.link = .set("https://example.com/a")
			$0.priority = .high
			$0.isFlagged = true
			$0.due = .set(christmasMorning)
			$0.repeatRule = .set(RepeatRule(frequency: .monthly, interval: 2))
			$0.location = .set(LocationAlert(latitude: 47.5, longitude: 19, proximity: .leaving))
		}

		#expect(try full.applying(same) == full)
		#expect(try plain.applying(edit { $0.due = .clear }) == plain)
	}

	@Test func replacesAPlaceWithAnotherProximityOrPlace() throws {
		let arriving = LocationAlert(latitude: 47.5, longitude: 19, proximity: .arriving)

		#expect(try full.applying(edit { $0.location = .set(arriving) }).location == arriving)
		#expect(try full.applying(edit { $0.location = .set(place) }).location == place)
	}

	@Test func refusesARepeatRuleWithNoDueDate() {
		#expect(throws: ReminderEditError.repeatNeedsDueDate) {
			try plain.applying(edit { $0.repeatRule = .set(weekly) })
		}
		#expect(throws: ReminderEditError.dueDateNeededByRepeat) {
			try full.applying(edit { $0.due = .clear })
		}
	}

	@Test func leavesARepeatRuleWithNoDueDateAloneWhenTheEditDoesNotTouchIt() throws {
		var odd = plain
		odd.repeatRule = weekly

		#expect(try odd.applying(edit { $0.title = "Ship" }).repeatRule == weekly)
	}
}

struct CompletionTests {
	private let repeating: Reminder = {
		var reminder = plain
		reminder.due = christmas
		reminder.repeatRule = weekly
		return reminder
	}()

	private var advanced: Reminder {
		var reminder = repeating
		reminder.due = DueDate(year: 2026, month: 12, day: 31)
		return reminder
	}

	private var copy: Reminder {
		var reminder = Reminder(
			id: UUID(uuidString: "22222222-1111-4111-8111-111111111111")!,
			title: repeating.title,
			listID: repeating.listID,
			parentID: nil,
			isCompleted: true,
			created: repeating.created
		)
		reminder.due = repeating.due
		return reminder
	}

	private var done: Reminder {
		var reminder = plain
		reminder.isCompleted = true
		return reminder
	}

	@Test func confirmsAReminderThatIsNowCompletedOrOpenAgain() {
		#expect(Completion(of: [plain], to: true, before: [plain], after: [done])?.reminders == [done])
		#expect(Completion(of: [done], to: false, before: [done], after: [plain])?.reminders == [plain])
		#expect(Completion(of: [done], to: true, before: [done], after: [done])?.copies == [])
	}

	@Test func confirmsNothingWhenTheStateDidNotChangeOrTheReminderIsGone() {
		#expect(Completion(of: [plain], to: true, before: [plain], after: [plain]) == nil)
		#expect(Completion(of: [plain], to: true, before: [plain], after: []) == nil)
		#expect(Completion(of: [done], to: false, before: [done], after: [done]) == nil)
	}

	@Test func confirmsARepeatingReminderByItsNewDueDateAndItsCompletedCopy() {
		let completion = Completion(of: [repeating], to: true, before: [repeating], after: [copy, advanced])

		#expect(completion?.reminders == [advanced, copy])
		#expect(completion?.copies == [copy.id])
	}

	@Test func confirmsNoRepeatingReminderWithNoCopyOrNoNewDueDate() {
		#expect(Completion(of: [repeating], to: true, before: [repeating], after: [advanced]) == nil)
		#expect(Completion(of: [repeating], to: true, before: [repeating], after: [repeating, copy]) == nil)
		#expect(Completion(of: [repeating], to: true, before: [repeating, copy], after: [advanced, copy]) == nil)
	}

	@Test func writesAnAdvancedReminderAndItsCopy() throws {
		let output = ReminderOutput(lists: [work], reminders: [advanced, copy])
		let change = ReminderChange.completion(
			true,
			of: [advanced, copy],
			changed: [advanced.id],
			copies: [copy.id],
			dryRun: false
		)

		let lines = try output.text(change).split(separator: "\n").map(String.init)
		#expect(lines.map { $0.split(separator: "\t").first.map(String.init) } == ["advanced", "completed"])
		#expect(try output.json(change).hasPrefix(#"{"change":"complete","changedReminderCount":1,"#))
	}
}

struct FieldOptionTests {
	private func parsed(_ arguments: [String]) throws -> ReminderEdit {
		try Edit.parse(["12345678"] + arguments).edit()
	}

	@Test func readsEachOptionOfEdit() throws {
		let arguments = [
			"--title", "Ship", "--notes", "- first", "--url", "https://example.com/a", "--priority", "medium", "--flagged",
			"--due", "2026-12-24T09:05", "--repeat", "weekly", "--repeat-every", "3", "--location", "-33.5,151", "--leaving",
		]
		let expected = edit {
			$0.title = "Ship"
			$0.notes = .set("- first")
			$0.link = .set("https://example.com/a")
			$0.priority = .medium
			$0.isFlagged = true
			$0.due = .set(christmasMorning)
			$0.repeatRule = .set(RepeatRule(frequency: .weekly, interval: 3))
			$0.location = .set(LocationAlert(latitude: -33.5, longitude: 151, proximity: .leaving))
		}

		#expect(try parsed(arguments) == expected)
	}

	@Test func readsEachClearFlag() throws {
		let arguments = [
			"--no-notes", "--no-url", "--no-priority", "--no-flagged", "--no-due", "--no-repeat", "--no-location",
		]
		let expected = edit {
			$0.notes = .clear
			$0.link = .clear
			$0.priority = Priority.none
			$0.isFlagged = false
			$0.due = .clear
			$0.repeatRule = .clear
			$0.location = .clear
		}

		#expect(try parsed(arguments) == expected)
	}

	@Test(arguments: [
		[], ["--title", " "], ["--notes", ""], ["--url", "example"], ["--url", "two words"], ["--priority", "urgent"],
		["--due", "next monday"], ["--repeat", "hourly"], ["--repeat-every", "2"], ["--repeat", "daily", "--repeat-every", "0"],
		["--location", "47,19"], ["--arriving"], ["--location", "47,19", "--arriving", "--leaving"],
		["--location", "95,19", "--arriving"], ["--notes", "a", "--no-notes"], ["--url", "https://a.example", "--no-url"],
		["--priority", "low", "--no-priority"], ["--flagged", "--no-flagged"], ["--due", "today", "--no-due"],
		["--repeat", "daily", "--no-repeat"], ["--location", "1,2", "--arriving", "--no-location"],
	])
	func refusesAnEditThatCannotBeMade(arguments: [String]) {
		#expect(throws: (any Error).self) {
			try Edit.parse(["12345678"] + arguments)
		}
	}

	@Test func takesAValueThatStartsWithADashAsAValueAndNotAsAnOption() {
		let line = CommandWords(["edit", "x", "--location", "-33.5,151", "--notes", "- a", "--title", "-b"])

		#expect(line.trailingOptions == ["--location", "--notes", "--title"])
		#expect(line.words == ["edit", "x"])
	}

	@Test func showsTheAcceptedDateFormsForAWrongDate() {
		do {
			_ = try Edit.parse(["12345678", "--due", "next monday"])
			Issue.record("the date was accepted")
		} catch {
			let message = Reminders.message(for: error)
			#expect(message.contains("YYYY-MM-DD, YYYY-MM-DDTHH:MM, today or tomorrow"), "\(message)")
		}
	}

	@Test(arguments: [["2"], ["AAAAAAAA", "BBBBBBBB"], []])
	func refusesToEditByNumberOrMoreOrLessThanOneReminder(arguments: [String]) {
		#expect(throws: (any Error).self) {
			try Edit.parse(arguments + ["--flagged"])
		}
	}

	@Test func readsTheFieldsOfANewReminder() throws {
		let add = try Add.parse(["Ship", "--due", "2026-12-24", "--repeat", "weekly", "--flagged", "--priority", "low"])
		let expected = edit {
			$0.due = .set(christmas)
			$0.repeatRule = .set(weekly)
			$0.isFlagged = true
			$0.priority = .low
		}

		#expect(try add.fields.edit() == expected)
		#expect(try Add.parse(["Ship"]).fields.edit() == ReminderEdit())
	}

	@Test(arguments: [["--repeat", "weekly"], ["--due", "soon"], ["--no-due"], ["--location", "47,19"]])
	func refusesFieldsThatANewReminderCannotHave(arguments: [String]) {
		#expect(throws: (any Error).self) {
			try Add.parse(["Ship"] + arguments)
		}
	}

	@Test(arguments: [["2"], ["AAAAAAAA", "0"], []])
	func refusesToCompleteByNumberOrWithNoReminder(arguments: [String]) {
		#expect(throws: (any Error).self) {
			try Complete.parse(arguments)
		}
		#expect(throws: (any Error).self) {
			try Uncomplete.parse(arguments)
		}
	}
}

struct FieldOutputTests {
	private let listJSON = #"{"id":"\#(work.id.uuidString)","name":"Work","url":"\#(work.url)"}"#

	private func json(_ reminder: Reminder, completed: Bool = false) -> String {
		#"{"attachments":[],"completed":\#(completed),"due":"2026-12-24T09:05","flagged":true,"id":"\#(reminder.id.uuidString)","#
			+ #""link":"https://example.com/a","list":\#(listJSON),"#
			+ #""location":{"latitude":47.5,"longitude":19,"proximity":"leaving","radius":250,"title":"Office"},"#
			+ #""notes":"one\ntwo","parentID":null,"priority":"high","repeat":{"custom":false,"frequency":"monthly","interval":2},"#
			+ #""section":null,"subtaskIDs":[],"tags":[],"title":"Plan","url":"\#(reminder.url)"}"#
	}

	@Test func writesEachFieldInJSON() throws {
		let output = ReminderOutput(lists: [work], reminders: [full])

		#expect(try output.json(full) == json(full))
	}

	@Test func writesNullForAnEmptyField() throws {
		let output = ReminderOutput(lists: [work], reminders: [plain])
		let json = try output.json(plain)

		for field in [
			#""due":null"#, #""flagged":false"#, #""link":null"#, #""location":null"#, #""notes":null"#,
			#""priority":"none""#, #""repeat":null"#,
		] {
			#expect(json.contains(field), "\(field)")
		}
	}

	@Test func writesEachFieldOfOneReminderAsALine() throws {
		let output = ReminderOutput(lists: [work], reminders: [full])

		#expect(
			try output.detail(full) == [
				"id\t\(full.id.uuidString)", "url\t\(full.url)", "title\tPlan", "status\topen", "list\tWork", "section\t-",
				"parent\t-", "subtasks\t-", "notes\tone two", "link\thttps://example.com/a", "tags\t-", "priority\thigh", "flagged\tyes",
				"due\t2026-12-24T09:05", "repeat\tmonthly, every 2", "location\tleaving 47.5,19.0", "attachment\t-",
			].joined(separator: "\n")
		)
	}

	@Test func writesAnEditAsAChangeOrAsNone() throws {
		let output = ReminderOutput(lists: [work], reminders: [full])

		#expect(
			try output.json(.edited(full, changed: true, dryRun: false))
				== #"{"change":"edit","dryRun":false,"reminder":\#(json(full))}"#
		)
		#expect(try output.json(.edited(full, changed: false, dryRun: true)).hasPrefix(#"{"change":"none","dryRun":true,"#))
		#expect(try output.text(.edited(full, changed: true, dryRun: false)).hasPrefix("edited\topen\tPlan\t"))
		#expect(try output.text(.edited(full, changed: true, dryRun: true)).hasPrefix("would edit\topen\tPlan\t"))
		#expect(try output.text(.edited(full, changed: false, dryRun: false)).hasPrefix("unchanged\topen\tPlan\t"))
	}

	@Test func writesEachCompletedReminderAndCountsTheChanges() throws {
		var done = plain
		done.isCompleted = true
		let output = ReminderOutput(lists: [work], reminders: [done])
		let change = ReminderChange.completion(true, of: [done, done], changed: [done.id], dryRun: false)

		#expect(
			try output.json(change)
				== #"{"change":"complete","changedReminderCount":1,"dryRun":false,"reminders":[\#(try output.json(done)),\#(try output.json(done))]}"#
		)
		#expect(try output.text(change).hasPrefix("completed\tdone\tPlan\t"))
		#expect(try output.json(.completion(true, of: [done], changed: [], dryRun: false)).contains(#""change":"none""#))
		#expect(try output.text(.completion(true, of: [done], changed: [], dryRun: false)).hasPrefix("unchanged\tdone\t"))
		#expect(try output.text(.completion(true, of: [done], changed: [done.id], dryRun: true)).hasPrefix("would complete\t"))
		#expect(try output.text(.completion(false, of: [plain], changed: [plain.id], dryRun: false)).hasPrefix("uncompleted\t"))
		#expect(try output.json(.completion(false, of: [plain], changed: [plain.id], dryRun: true)).contains(#""change":"uncomplete""#))
	}

	@Test func givesEachRefusedEditExitCodeOneWithTheCorrectCommand() {
		let failures = [ReminderEditError.repeatNeedsDueDate, .dueDateNeededByRepeat].map(CommandFailure.init)

		#expect(failures.map(\.exitCode) == [1, 1])
		#expect(failures.map(\.code) == ["usage", "usage"])
		#expect(failures[0].hint.contains("--due"))
		#expect(failures[1].hint.contains("--no-repeat"))
	}
}

struct FieldHelpTests {
	@Test(arguments: [
		("add", ["--notes", "--url", "--priority", "--flagged", "--due", "--repeat", "--repeat-every", "--location", "--arriving", "--leaving"]),
		("edit", ["--title", "--no-notes", "--no-url", "--no-priority", "--no-flagged", "--no-due", "--no-repeat", "--no-location", "--dry-run"]),
		("complete", ["--dry-run", "--json"]),
		("uncomplete", ["--dry-run", "--json"]),
	])
	func explainsEachCommandAndOption(command: String, options: [String]) throws {
		let run = try BuiltTool.run(["help", command])

		#expect(run.status == 0)
		#expect(run.output.contains("USAGE: reminders \(command)"), "\(run.output)")
		for option in options {
			#expect(run.output.contains(option), "\(option)")
		}
	}
}
