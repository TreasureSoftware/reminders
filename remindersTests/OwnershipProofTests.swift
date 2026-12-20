import Foundation
import Testing

private let weekly = ShownReminder.Repeat(custom: false, frequency: "weekly", interval: 1)

private func reminder(
	_ id: String,
	_ title: String = "reminders test a",
	list: String = "new",
	parent: String? = nil,
	subtasks: [String] = [],
	section: String? = nil,
	completed: Bool = false,
	notes: String? = nil,
	due: String? = nil,
	repeats: Bool = false
) -> ShownReminder {
	ShownReminder(
		completed: completed,
		due: due,
		flagged: false,
		id: id,
		link: nil,
		list: ShownReminder.List(id: list, name: "reminders test", url: "url"),
		location: nil,
		notes: notes,
		parentID: parent,
		priority: "none",
		repeatRule: repeats ? weekly : nil,
		section: section.map { ShownReminder.Section(id: $0, name: "reminders test section", url: "url") },
		subtaskIDs: subtasks,
		tags: [],
		title: title,
		url: nil
	)
}

private func section(_ id: String) -> ShownReminder.Section {
	ShownReminder.Section(id: id, name: "reminders test section", url: "url")
}

private func members(_ reminders: [ShownReminder]) -> [String: ShownReminder] {
	Dictionary(uniqueKeysWithValues: reminders.map { ($0.id ?? "", $0) })
}

private func emptyFolder() -> URL {
	URL.temporaryDirectory.appending(path: "reminders-ledger-\(UUID().uuidString)")
}

struct WriteGateTests {
	@Test(arguments: [
		["add", "x"], ["edit", "a"], ["complete", "a"], ["uncomplete", "a"], ["move", "a"], ["delete", "a"],
		["lists", "create", "x"], ["lists", "delete", "x"], ["lists", "delete", "x", "--yes"], ["groups", "edit", "g"],
		["sections", "delete", "s"], ["tags", "rename", "a", "b"], ["smart-lists", "create", "x"],
		["templates", "create", "x"], ["templates", "delete", "x", "--yes"],
	])
	func countsEachCommandThatCanWrite(arguments: [String]) {
		#expect(WriteGate.isMutation(arguments))
	}

	@Test(arguments: [
		["lists"], ["lists", "--json"], ["show", "x"], ["sections", "--list", "x"], ["templates", "--json"],
		["help", "lists", "create"], ["lists", "create", "--help"], ["add", "x", "--dry-run"], ["selection"], [],
	])
	func countsNoReadAndNoDryRun(arguments: [String]) {
		#expect(!WriteGate.isMutation(arguments))
	}

	@Test func runsTheRevalidationOfAWriteOnceAndStaysOpen() throws {
		let gate = WriteGate()
		var runs = 0

		try gate.authorize(["add", "x"]) { runs += 1 }

		#expect(runs == 1)
		#expect(!gate.isStopped)
	}

	@Test func refusesAWriteThatHasNoRevalidationAndStops() {
		let gate = WriteGate()

		#expect(throws: OwnershipRefusal.notRevalidated) { try gate.authorize(["add", "x"], revalidate: nil) }
		#expect(gate.isStopped)
	}

	@Test func makesNoLaterWriteAfterARevalidationThatFails() {
		let gate = WriteGate()
		var later = 0

		#expect(throws: OwnershipRefusal.reminderSet) {
			try gate.authorize(["delete", "a"]) { throw OwnershipRefusal.reminderSet }
		}

		#expect(throws: OwnershipRefusal.stopped) { try gate.authorize(["delete", "a"]) { later += 1 } }
		#expect(later == 0)
	}

	@Test func letsAReadPassAfterAStop() throws {
		let gate = WriteGate()
		gate.stop()

		try gate.authorize(["lists", "--json"], revalidate: nil)
	}

	@Test func startsNoToolForAWriteAfterAStop() {
		let gate = WriteGate()
		gate.stop()

		#expect(throws: OwnershipRefusal.stopped) { try liveRun(["complete"], revalidating: {}, gate: gate) }
	}
}

struct StopLedgerTests {
	@Test func acceptsANewRunAfterASettledWrite() throws {
		let folder = emptyFolder()
		defer { try? FileManager.default.removeItem(at: folder) }
		do {
			let ledger = try Ledger(folder: folder)
			try ledger.intend(kind: "list")
			try ledger.settle(id: nil, "done")
		}

		try Ledger(folder: folder).requireNoOpenEntry()
	}

	@Test func anAbandonedRunStopsTheGateAndEveryLaterRun() throws {
		let folder = emptyFolder()
		defer { try? FileManager.default.removeItem(at: folder) }
		let gate = WriteGate()
		do {
			try gate.abandon(Ledger(folder: folder))
		}

		#expect(gate.isStopped)
		let later = try Ledger(folder: folder)
		#expect(later.entries.map(\.kind) == ["stopped"])
		#expect(later.entries.map(\.outcome) == [nil])
	}
}

struct CleanupTests {
	@Test(arguments: [true, false])
	func onlyAnUnfinishedTestStopsTheWritesAndKeepsAnOpenEntry(done: Bool) throws {
		let folder = emptyFolder()
		defer { try? FileManager.default.removeItem(at: folder) }
		let gate = WriteGate()
		var later = 0
		do {
			try gate.finish(done: done, Ledger(folder: folder))
		}

		_ = try? gate.authorize(["lists", "delete", "x", "--yes"]) { later += 1 }

		#expect(later == (done ? 1 : 0))
		#expect(gate.isStopped == !done)
		#expect(try Ledger(folder: folder).entries.map(\.outcome) == (done ? [] : [nil]))
	}

	@Test func aStoppedGateLetsNoNewRunStart() throws {
		let gate = WriteGate()

		try gate.requireOpen()
		gate.stop()

		#expect(throws: OwnershipRefusal.stopped) { try gate.requireOpen() }
	}
}

struct OwnedRemindersTests {
	private let parent = reminder("p", subtasks: ["c"])
	private let child = reminder("c", "reminders test c", parent: "p")

	@Test func acceptsAReadThatHasOnlyTheNamedChanges() throws {
		let before = members([parent, child])
		let added = reminder("n", "reminders test n")
		let edited = reminder("p", subtasks: ["c"], notes: "reminders test note")

		try OwnedReminders.require(before, follows: before)
		try OwnedReminders.require(members([edited, added]), follows: before, changing: ["p"], adding: ["n"], removing: ["c"])
	}

	@Test func refusesAChangeThatNoWriteNamed() {
		let edited = reminder("c", "reminders test c", parent: "p", notes: "reminders test other")

		#expect(throws: OwnershipRefusal.reminderContent) {
			try OwnedReminders.require(members([parent, edited]), follows: members([parent, child]), changing: ["p"])
		}
	}

	@Test func refusesAReminderThatIsNewOrGone() {
		let before = members([parent, child])

		#expect(throws: OwnershipRefusal.reminderSet) {
			try OwnedReminders.require(members([parent, child, reminder("x")]), follows: before)
		}
		#expect(throws: OwnershipRefusal.reminderSet) { try OwnedReminders.require(members([parent]), follows: before) }
		#expect(throws: OwnershipRefusal.reminderSet) {
			try OwnedReminders.require(before, follows: before, adding: ["c"])
		}
	}

	@Test func findsEverySubtaskOfAReminder() {
		let all = members([parent, child, reminder("s", "reminders test s")])

		#expect(OwnedReminders.family(of: ["p"], in: all) == ["p", "c"])
		#expect(OwnedReminders.family(of: ["s"], in: all) == ["s"])
	}
}

struct CompletedCopyTests {
	private let before = members([reminder("r", due: "2030-01-01", repeats: true)])
	private let moved = reminder("r", due: "2030-01-08", repeats: true)

	private func copies(_ new: [ShownReminder], reported: Set<String> = ["r", "copy"]) throws -> Set<String> {
		try OwnedReminders.completedCopies(in: members([moved] + new), since: before, of: ["r"], reported: reported)
	}

	@Test func acceptsTheCopyThatTheWriteReports() throws {
		#expect(try copies([reminder("copy", completed: true, due: "2030-01-01")]) == ["copy"])
		#expect(try copies([]) == [])
	}

	@Test func refusesACopyThatTheWriteDoesNotReport() {
		#expect(throws: OwnershipRefusal.unreportedCopy) {
			try copies([reminder("copy", completed: true, due: "2030-01-01")], reported: ["r"])
		}
	}

	@Test func refusesACopyWithOtherContent() {
		let others = [
			reminder("copy", "reminders test other", completed: true, due: "2030-01-01"),
			reminder("copy", list: "other", completed: true, due: "2030-01-01"),
			reminder("copy", completed: false, due: "2030-01-01"),
			reminder("copy", completed: true, due: "2030-01-08"),
		]

		for other in others {
			#expect(throws: OwnershipRefusal.copyDiffers) { try copies([other]) }
		}
	}

	@Test func refusesASecondCopyOfOneReminder() {
		let two = [
			reminder("copy", completed: true, due: "2030-01-01"), reminder("copy2", completed: true, due: "2030-01-01"),
		]

		#expect(throws: OwnershipRefusal.copyDiffers) { try copies(two, reported: ["copy", "copy2"]) }
	}
}

private func smartList(_ id: String, _ tags: [String]?, name: String = "reminders test", due: String? = nil) -> ShownSmartList {
	let filter = tags.map { ShownSmartList.Filter(due: due, flagged: false, listIDs: [], tags: $0) }
	return ShownSmartList(filter: filter, id: id, name: name, url: "url")
}

struct OwnedSmartListTests {
	private let expected = ["a": smartList("a", ["reminderstest-old"]), "b": smartList("b", ["reminderstest-other"])]
	private let other = smartList("b", ["reminderstest-other"])

	private func accept(_ rows: [ShownSmartList], rewriting: Set<String> = []) throws -> [String: ShownSmartList] {
		try OwnedSmartLists.accept(rows, follows: expected, rewriting: rewriting)
	}

	@Test func acceptsTheSameSmartLists() throws {
		#expect(try accept([other, smartList("a", ["reminderstest-old"])]) == expected)
	}

	@Test func acceptsANewTagOnlyOnTheSmartListThatNamesTheRewrittenTag() throws {
		for rewritten in [smartList("a", ["reminderstest-new"]), smartList("a", []), smartList("a", nil)] {
			#expect(try accept([rewritten, other], rewriting: ["Reminderstest-Old"])["a"] == rewritten)
		}
	}

	@Test func refusesEachOtherChange() {
		let rename = smartList("a", ["reminderstest-old"], name: "reminders test other")
		let filtered = smartList("a", ["reminderstest-new"], due: "today")
		let same = smartList("a", ["reminderstest-old"])
		let cases: [[ShownSmartList]] = [
			[smartList("a", ["reminderstest-new"]), other],
			[same, smartList("b", ["reminderstest-new"])],
			[same],
			[same, other, smartList("c", [])],
		]

		for rows in cases {
			#expect(throws: OwnershipRefusal.smartListChanged) { try accept(rows) }
		}
		for rows in [[rename, other], [filtered, other], [same, smartList("b", [])]] {
			#expect(throws: OwnershipRefusal.smartListChanged) { try accept(rows, rewriting: ["reminderstest-old"]) }
		}
	}
}

struct CopyProofTests {
	private let source = ShownList(
		reminders: [
			reminder("s1", list: "source", subtasks: ["s2"], section: "ss"),
			reminder("s2", "reminders test c", list: "source", parent: "s1"),
		],
		sections: [section("ss")]
	)

	private static let parent = reminder("n1", subtasks: ["n2"], section: "ns")
	private static let child = reminder("n2", "reminders test c", parent: "n1")

	private func prove(
		_ reminders: [ShownReminder],
		sections: [ShownReminder.Section] = [section("ns")],
		again: ShownList? = nil,
		existing: Set<String> = ["s1", "s2", "ss"]
	) throws {
		let made = ShownList(reminders: reminders, sections: sections)
		try CopyProof.require(made, again: again ?? made, listID: "new", matches: TemplateShape(source), existing: existing)
	}

	@Test func acceptsAnExactCopyWithNewIDs() throws {
		try prove([Self.parent, Self.child])
	}

	@Test func refusesTwoReadsThatDiffer() {
		#expect(throws: OwnershipRefusal.unstableRead) {
			try prove([Self.parent, Self.child], again: ShownList(reminders: [Self.parent], sections: [section("ns")]))
		}
	}

	@Test func refusesAnIDThatExistedBefore() {
		#expect(throws: OwnershipRefusal.existingObject) {
			try prove([Self.parent, Self.child], existing: ["n2"])
		}
		#expect(throws: OwnershipRefusal.existingObject) {
			try prove([Self.parent, Self.child], existing: ["ns"])
		}
	}

	@Test func refusesContentThatIsNotPartOfTheNewList() {
		let elsewhere = reminder("n2", "reminders test c", list: "other", parent: "n1")
		let completed = reminder("n2", "reminders test c", parent: "n1", completed: true)
		let orphan = reminder("n2", "reminders test c", parent: "gone")

		for child in [elsewhere, completed, orphan] {
			#expect(throws: OwnershipRefusal.foreignContent) { try prove([Self.parent, child]) }
		}
		#expect(throws: OwnershipRefusal.foreignContent) { try prove([Self.parent, Self.child], sections: []) }
		#expect(throws: OwnershipRefusal.foreignContent) { try prove([Self.parent]) }
	}

	@Test func refusesACopyThatDiffersFromTheSource() {
		let third = reminder("n3", "reminders test c")
		let edited = reminder("n2", "reminders test c", parent: "n1", notes: "reminders test other")

		#expect(throws: OwnershipRefusal.copyDiffers) { try prove([Self.parent, Self.child, third]) }
		#expect(throws: OwnershipRefusal.copyDiffers) { try prove([Self.parent, edited]) }
		#expect(throws: OwnershipRefusal.copyDiffers) {
			try prove([Self.parent, Self.child], sections: [section("ns"), section("extra")])
		}
	}

	@Test func deletesNoTemplateBeforeACopyProvedItsContent() throws {
		var template = OwnedTemplate(name: "reminders test template", source: TemplateShape(source))

		#expect(throws: OwnershipRefusal.unprovenTemplate) { try template.requireProven() }
		template.isProven = true
		try template.requireProven()
	}
}
