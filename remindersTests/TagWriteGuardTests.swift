import Foundation
import Testing

private func outsideAsShown(_ filterData: String) throws -> ShownSmartList {
	let row = SmartList(
		id: UUID(uuidString: "DDDDDDDD-3333-4111-8111-111111111111")!,
		name: "Synthetic outside",
		filter: ReminderFilter(smartListData: Data(filterData.utf8))
	)
	let rows = try JSONDecoder().decode([ShownSmartList].self, from: Data(SmartListOutput.json([row]).utf8))
	return try #require(rows.first)
}

private let old = "reminderstest-synthetic-old"
private let new = "reminderstest-synthetic-new"

private func smartList(
	_ id: String,
	_ name: String,
	tags: [String]?,
	flagged: Bool = false,
	listIDs: [String] = []
) -> ShownSmartList {
	let filter = tags.map { ShownSmartList.Filter(due: nil, flagged: flagged, listIDs: listIDs, tags: $0) }
	return ShownSmartList(filter: filter, id: id, name: name, url: "synthetic:\(id)")
}

private let mine = smartList("A", "reminders test smart", tags: [old])
private let other = smartList("B", "Synthetic other", tags: ["synthetic"])
private let owned = ["A": mine]
private let rename = ["tags", "rename", old, new]
private let delete = ["tags", "delete", old, "--yes"]

private struct SyntheticReadFailure: Error {}

private func writes(_ arguments: [String], with rows: [ShownSmartList]) throws -> Int {
	var count = 0
	try TagWriteGuard.guarded(arguments, owned: owned, smartLists: { rows }) { count += 1 }
	return count
}

private func expectRefusal(
	_ refusal: TagWriteRefusal,
	of arguments: [String],
	smartLists: @escaping () throws -> [ShownSmartList],
	sourceLocation: SourceLocation = #_sourceLocation
) {
	var count = 0
	#expect(throws: refusal, sourceLocation: sourceLocation) {
		try TagWriteGuard.guarded(arguments, owned: owned, smartLists: smartLists) { count += 1 }
	}
	#expect(count == 0, "the write ran", sourceLocation: sourceLocation)
}

struct TagWriteGuardTests {
	@Test(arguments: [
		(delete, old), (delete, old.uppercased()), (rename, old), (rename, new), (rename, new.uppercased()),
		(["tags", "rename", old, "#" + new.uppercased()], new), (["tags", "rename", old.uppercased(), old], old),
		(["tags", "delete", old, "--dry-run"], old),
	])
	func refusesWhenAnOutsideFilterNamesAnAffectedTag(arguments: [String], reference: String) {
		let outside = smartList("C", "Synthetic outside", tags: ["synthetic", reference])

		expectRefusal(.outsideReference, of: arguments) { [mine, other, outside] }
	}

	@Test func refusesWhenAnOutsideFilterCannotBeRead() {
		let unreadable = smartList("C", "Synthetic unreadable", tags: nil)

		expectRefusal(.unreadableFilter, of: delete) { [mine, unreadable] }
		expectRefusal(.unreadableFilter, of: rename) { [mine, unreadable] }
	}

	@Test(arguments: [
		(
			#"{"hashtags":{"hashtags":{"include":["synthetic"],"exclude":[],"operation":"and"}}}"#,
			#"{"hashtags":{"hashtags":{"include":["synthetic"],"exclude":[],"operation":"and","extra":["\#(old)"]}}}"#
		),
		(
			#"{"lists":{"include":["AAAAAAAA-1111-4111-8111-111111111111"],"exclude":[]}}"#,
			#"{"lists":{"include":["AAAAAAAA-1111-4111-8111-111111111111"],"exclude":[],"extra":["\#(old)"]}}"#
		),
		(
			#"{"hashtags":{"hashtags":["synthetic"]}}"#,
			#"{"hashtags":{"hashtags":["synthetic"],"hashtags":["\#(old)"]}}"#
		),
	])
	func refusesWhenTheDecoderCannotReadEachPartOfAnOutsideFilter(control: String, withHiddenPart: String) throws {
		let readable = try outsideAsShown(control)
		let unreadable = try outsideAsShown(withHiddenPart)

		#expect(try writes(delete, with: [mine, readable]) == 1)
		#expect(try writes(rename, with: [mine, readable]) == 1)
		expectRefusal(.unreadableFilter, of: delete) { [mine, unreadable] }
		expectRefusal(.unreadableFilter, of: rename) { [mine, unreadable] }
	}

	@Test func refusesWhenTheSmartListsCannotBeRead() {
		expectRefusal(.smartListsNotRead, of: delete) { throw SyntheticReadFailure() }
	}

	@Test(arguments: [
		[smartList("A", "reminders test smart", tags: [old, "synthetic"])],
		[smartList("A", "reminders test smart", tags: [])],
		[smartList("A", "reminders test smart", tags: [old], flagged: true)],
		[smartList("A", "reminders test smart", tags: [old], listIDs: ["synthetic-list"])],
		[smartList("A", "reminders test smart", tags: [old.uppercased()])],
		[smartList("A", "reminders test renamed", tags: [old])],
		[mine, mine],
		[],
	])
	func refusesWhenAnOwnedSmartListIsNotAsExpected(rows: [ShownSmartList]) {
		expectRefusal(.ownedSmartListChanged, of: delete) { rows + [other] }
	}

	@Test func refusesWhenAnOwnedFilterCannotBeRead() {
		expectRefusal(.unreadableFilter, of: delete) { [smartList("A", "reminders test smart", tags: nil)] }
	}

	@Test func refusesWhenATestNameIsOnASmartListThatIsNotOwned() {
		let stray = smartList("C", "reminders test stray", tags: ["synthetic"])

		expectRefusal(.ownedSmartListChanged, of: delete) { [mine, stray] }
	}

	@Test func readsTheSmartListsAgainBeforeEachWrite() throws {
		var reads = [[mine, other], [mine, other, smartList("C", "Synthetic late", tags: [new])]]
		var count = 0
		func guarded() throws {
			try TagWriteGuard.guarded(rename, owned: owned, smartLists: { reads.removeFirst() }) { count += 1 }
		}

		try guarded()
		#expect(throws: TagWriteRefusal.outsideReference) { try guarded() }
		#expect(count == 1)
		#expect(reads.isEmpty)
	}

	@Test func writesWhenOnlyOwnedFiltersNameTheTags() throws {
		#expect(try writes(delete, with: [mine, other]) == 1)
		#expect(try writes(rename, with: [mine, other]) == 1)
	}

	@Test func readsNoSmartListsForAWriteThatIsNotGlobal() throws {
		var count = 0
		try TagWriteGuard.guarded(["edit", "12345678", "--remove-tag", old], owned: owned, smartLists: {
			throw SyntheticReadFailure()
		}) { count += 1 }

		#expect(count == 1)
	}

	@Test(arguments: [
		["tags", "delete", "synthetic"], ["tags", "rename", old, "synthetic"], ["tags", "rename", "synthetic", new],
		["tags", "delete"],
	])
	func refusesATagWriteThatNamesNoTestTag(arguments: [String]) {
		expectRefusal(.notATestTag, of: arguments) { [mine] }
	}

	@Test func cleansUpTagsOneOwnedReminderAtATime() {
		let cleanup = TagWriteGuard.cleanupWrites(of: [
			("first", [old, "synthetic", new]), ("second", []), ("third", ["synthetic"]), ("fourth", [new]),
		])

		#expect(cleanup.map(\.id) == ["first", "fourth"])
		#expect(cleanup.map(\.arguments) == [
			["edit", "first", "--remove-tag", old, "--remove-tag", new],
			["edit", "fourth", "--remove-tag", new],
		])
	}
}
