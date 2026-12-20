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
	sectionName: String = "reminders test section",
	completed: Bool = false,
	notes: String? = nil,
	due: String? = nil,
	repeats: Bool = false
) -> ShownReminder {
	ShownReminder(
		attachments: [],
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
		section: section.map { ShownReminder.Section(id: $0, name: sectionName, url: "url") },
		subtaskIDs: subtasks,
		tags: [],
		title: title,
		url: nil
	)
}

private func section(_ id: String, _ name: String = "reminders test section") -> ShownReminder.Section {
	ShownReminder.Section(id: id, name: name, url: "url")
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

private func smartList(
	_ id: String,
	_ tags: [String]?,
	name: String = "reminders test",
	due: String? = nil,
	flagged: Bool = false,
	listIDs: [String] = ["l"],
	url: String = "url"
) -> ShownSmartList {
	let filter = tags.map { ShownSmartList.Filter(due: due, flagged: flagged, listIDs: listIDs, tags: $0) }
	return ShownSmartList(filter: filter, id: id, name: name, url: url)
}

private let old = "reminderstest-old"
private let new = "reminderstest-new"
private let kept = "reminderstest-kept"
private let renameTag = ["tags", "rename", old, new]
private let deleteTag = ["tags", "delete", old, "--yes"]

struct OwnedSmartListTests {
	private let expected = ["a": smartList("a", [old, kept]), "b": smartList("b", ["reminderstest-other"])]
	private let other = smartList("b", ["reminderstest-other"])

	private func assertAccepts(_ changed: ShownSmartList, after arguments: [String], from known: [String] = [old, kept]) throws {
		var baseline = ["a": smartList("a", known), "b": other]
		let gate = WriteGate()

		try OwnedSmartLists.update(&baseline, after: arguments, gate: gate) { [changed, other] }

		#expect(baseline == ["a": changed, "b": other])
		#expect(!gate.isStopped)
	}

	private func assertRefuses(_ rows: [ShownSmartList], after arguments: [String], from known: [String]? = [old, kept]) {
		let before = ["a": smartList("a", known), "b": other]
		var baseline = before
		let gate = WriteGate()

		#expect(throws: OwnershipRefusal.smartListChanged, "\(arguments) \(rows)") {
			try OwnedSmartLists.update(&baseline, after: arguments, gate: gate) { rows }
		}
		#expect(baseline == before)
		#expect(gate.isStopped)
	}

	@Test func acceptsAFilterThatARenameKeptOrFollowed() throws {
		for tags in [[old, kept], [new, kept], [kept, new], ["Reminderstest-New", kept]] {
			try assertAccepts(smartList("a", tags), after: renameTag)
		}
		try assertAccepts(smartList("a", [new]), after: renameTag, from: [old, new])
		try assertAccepts(smartList("a", ["Reminderstest-Old", kept]), after: ["tags", "rename", old, "Reminderstest-Old"])
	}

	@Test func acceptsAFilterThatADeleteKeptOrReducedByThatTag() throws {
		try assertAccepts(smartList("a", [old, kept]), after: deleteTag)
		try assertAccepts(smartList("a", [kept]), after: deleteTag)
		try assertAccepts(smartList("a", []), after: deleteTag, from: [old])
		try assertAccepts(smartList("a", [kept]), after: deleteTag, from: [kept])
	}

	@Test func refusesAnUnreadableFilter() {
		for arguments in [renameTag, deleteTag] {
			assertRefuses([smartList("a", nil), other], after: arguments)
		}
		assertRefuses([smartList("a", nil), other], after: renameTag, from: nil)
		#expect(throws: OwnershipRefusal.smartListChanged) {
			try OwnedSmartLists.accept([smartList("a", nil)], follows: ["a": smartList("a", nil)])
		}
	}

	@Test func refusesALostOrAddedOrRespelledUnrelatedTag() {
		for tags in [[new], [new, kept, "reminderstest-extra"], [new, "Reminderstest-Kept"], [old]] {
			assertRefuses([smartList("a", tags), other], after: renameTag)
		}
		assertRefuses([smartList("a", []), other], after: deleteTag)
	}

	@Test func refusesEachOtherSubstitution() {
		assertRefuses([smartList("a", ["reminderstest-third", kept]), other], after: renameTag)
		assertRefuses([smartList("a", [kept]), other], after: renameTag)
		assertRefuses([smartList("a", [old, new, kept]), other], after: renameTag)
		assertRefuses([smartList("a", [new, kept]), other], after: deleteTag)
		assertRefuses([smartList("a", [new, kept]), other], after: ["tags", "delete", "reminderstest-other", "--yes"])
		assertRefuses([smartList("a", [new, kept]), other], after: ["edit", "a", "--remove-tag", old])
		assertRefuses([smartList("a", [old, kept]), smartList("b", [new])], after: renameTag)
	}

	@Test func refusesAChangedPredicateOrIdentity() {
		let tags = [new, kept]
		let changed = [
			smartList("a", tags, due: "today"),
			smartList("a", tags, flagged: true),
			smartList("a", tags, listIDs: []),
			smartList("a", tags, name: "reminders test other"),
			smartList("a", tags, url: "other"),
			smartList("c", tags),
		]

		for row in changed {
			assertRefuses([row, other], after: renameTag)
		}
		let same = smartList("a", [old, kept])
		for rows in [[same], [same, other, smartList("c", [])], [same, same]] {
			assertRefuses(rows, after: renameTag)
		}
	}

	@Test(arguments: [smartList("a", nil), smartList("a", [new])])
	func aRefusedTagWriteStopsEveryLaterWriteAndStaysUnsettled(row: ShownSmartList) throws {
		let folder = emptyFolder()
		defer { try? FileManager.default.removeItem(at: folder) }
		let gate = WriteGate()
		var baseline = expected
		var later = 0
		do {
			let ledger = try Ledger(folder: folder)
			try ledger.intend(kind: "tags")

			#expect(throws: OwnershipRefusal.smartListChanged) {
				try OwnedSmartLists.update(&baseline, after: renameTag, gate: gate) { [row, other] }
			}
			for write in [["edit", "a"], ["smart-lists", "delete", "a", "--yes"], ["lists", "delete", "x", "--yes"], renameTag] {
				#expect(throws: OwnershipRefusal.stopped) { try gate.authorize(write) { later += 1 } }
			}
			try gate.finish(done: false, ledger)
		}

		#expect(later == 0)
		#expect(baseline == expected)
		#expect(throws: TagWriteRefusal.self) {
			try TagWriteGuard.guarded(renameTag, owned: baseline, smartLists: { [row, other] }) { later += 1 }
		}
		#expect(later == 0)
		#expect(try Ledger(folder: folder).entries.map(\.outcome) == [nil, nil])
	}

	@Test func aFailedReadStopsTheWrites() {
		var baseline = expected
		let gate = WriteGate()

		#expect(throws: OwnershipRefusal.unstableRead) {
			try OwnedSmartLists.update(&baseline, after: renameTag, gate: gate) { throw OwnershipRefusal.unstableRead }
		}
		#expect(baseline == expected)
		#expect(gate.isStopped)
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
		let shape = try TemplateShape(source)
		try CopyProof.require(made, again: again ?? made, listID: "new", matches: shape, existing: existing)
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
		let third = reminder("n3", "reminders test d")
		let edited = reminder("n2", "reminders test c", parent: "n1", notes: "reminders test other")

		#expect(throws: OwnershipRefusal.copyDiffers) { try prove([Self.parent, Self.child, third]) }
		#expect(throws: OwnershipRefusal.copyDiffers) { try prove([Self.parent, edited]) }
		#expect(throws: OwnershipRefusal.copyDiffers) {
			try prove([Self.parent, Self.child], sections: [section("ns"), section("extra", "reminders test other")])
		}
	}

	@Test func refusesACopyThatRepeatsATitleOfTheSource() {
		let third = reminder("n3", "reminders test c")

		#expect(throws: OwnershipRefusal.ambiguousFixture) { try prove([Self.parent, Self.child, third]) }
	}

	@Test func refusesACopyThatRepeatsASectionName() {
		#expect(throws: OwnershipRefusal.ambiguousFixture) {
			try prove([Self.parent, Self.child], sections: [section("ns"), section("extra")])
		}
	}

	@Test func refusesACopyThatListsASubtaskTwice() {
		let twice = reminder("n1", subtasks: ["n2", "n2"], section: "ns")

		#expect(throws: OwnershipRefusal.foreignContent) { try prove([twice, Self.child]) }
	}

	@Test func deletesNoTemplateBeforeACopyProvedItsContent() throws {
		var template = OwnedTemplate(name: "reminders test template", source: try TemplateShape(source))

		#expect(throws: OwnershipRefusal.unprovenTemplate) { try template.requireProven() }
		template.isProven = true
		try template.requireProven()
	}
}

struct CopyRelationshipTests {
	private func list(
		_ ids: [String],
		titles: [String] = ["reminders test a", "reminders test b"],
		names: [String] = ["reminders test one", "reminders test two"],
		parent: Int = 0,
		section index: Int = 0,
		listID: String
	) -> ShownList {
		let sections = [section(ids[3], names[0]), section(ids[4], names[1])]
		return ShownList(
			reminders: [
				reminder(
					ids[0],
					titles[0],
					list: listID,
					subtasks: parent == 0 ? [ids[2]] : [],
					section: ids[3 + index],
					sectionName: names[index]
				),
				reminder(ids[1], titles[1], list: listID, subtasks: parent == 1 ? [ids[2]] : []),
				reminder(ids[2], "reminders test c", list: listID, parent: ids[parent]),
			],
			sections: sections
		)
	}

	private func prove(_ made: ShownList, source: ShownList) throws {
		let shape = try TemplateShape(source)
		try CopyProof.require(made, again: made, listID: "new", matches: shape, existing: [])
	}

	private let copyIDs = ["n1", "n2", "n3", "n4", "n5"]
	private let sourceIDs = ["s1", "s2", "s3", "s4", "s5"]

	@Test func acceptsTheCopyThatKeepsEachDistinctLink() throws {
		try prove(list(copyIDs, listID: "new"), source: list(sourceIDs, listID: "source"))
	}

	@Test func refusesACopyThatMovesALinkToAnotherDistinctObject() {
		let source = list(sourceIDs, listID: "source")

		#expect(throws: OwnershipRefusal.copyDiffers) { try prove(list(copyIDs, parent: 1, listID: "new"), source: source) }
		#expect(throws: OwnershipRefusal.copyDiffers) { try prove(list(copyIDs, section: 1, listID: "new"), source: source) }
	}

	@Test func refusesAChildThatMovedToAParentWithTheSameTitle() {
		let titles = ["reminders test a", "reminders test a"]
		let source = list(sourceIDs, titles: titles, listID: "source")

		#expect(throws: OwnershipRefusal.ambiguousFixture) {
			try prove(list(copyIDs, titles: titles, parent: 1, listID: "new"), source: source)
		}
	}

	@Test func refusesAReminderThatMovedToASectionWithTheSameName() {
		let names = ["reminders test one", "reminders test one"]
		let source = list(sourceIDs, names: names, listID: "source")

		#expect(throws: OwnershipRefusal.ambiguousFixture) {
			try prove(list(copyIDs, names: names, section: 1, listID: "new"), source: source)
		}
	}

	@Test func refusesASourceWithABrokenLink() {
		let parent = reminder("p", subtasks: ["c"])
		let child = reminder("c", "reminders test c", parent: "p")
		let broken = [
			[reminder("p", subtasks: ["c", "c"]), child],
			[reminder("p", subtasks: ["c", "gone"]), child],
			[reminder("p"), child],
			[child],
			[reminder("p", section: "gone")],
		]

		for reminders in broken {
			#expect(throws: OwnershipRefusal.brokenRelationship) { try TemplateShape(ShownList(reminders: reminders, sections: [])) }
		}
		#expect(throws: OwnershipRefusal.ambiguousFixture) {
			try TemplateShape(ShownList(reminders: [parent, child, parent], sections: []))
		}
	}
}

struct TemplateSourceTests {
	private let parent = reminder("p", list: "source", subtasks: ["c"], section: "ss")
	private let child = reminder("c", "reminders test c", list: "source", parent: "p")
	private let elsewhere = reminder("x", "reminders test x", list: "other")

	private func shape(
		_ reminders: [ShownReminder],
		sections: [ShownReminder.Section] = [section("ss")]
	) throws -> TemplateShape {
		try TemplateSource.shape(
			of: ShownList(reminders: reminders, sections: sections),
			listID: "source",
			owned: members([parent, child, elsewhere]),
			sections: ["ss": "reminders test section"]
		)
	}

	@Test func takesTheShapeOfAReadThatMatchesTheOwnedList() throws {
		let read = ShownList(reminders: [parent, child], sections: [section("ss")])

		#expect(try shape([parent, child]) == TemplateShape(read))
	}

	@Test func refusesAReadThatDiffersFromTheOwnedList() {
		let edited = reminder("c", "reminders test c", list: "source", parent: "p", notes: "reminders test other")
		let extra = reminder("e", "reminders test e", list: "source")

		for reminders in [[parent, edited], [parent], [parent, child, extra], [parent, child, child]] {
			#expect(throws: OwnershipRefusal.sourceDiffers) { try shape(reminders) }
		}
		let others = [[], [section("ss", "reminders test other")], [section("ss"), section("extra", "reminders test other")]]
		for sections in others {
			#expect(throws: OwnershipRefusal.sourceDiffers) { try shape([parent, child], sections: sections) }
		}
	}
}
