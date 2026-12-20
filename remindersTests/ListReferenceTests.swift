import Foundation
import Testing

private let work = ReminderList(
	id: UUID(uuidString: "AAAAAAAA-1111-4111-8111-111111111111")!,
	name: "Work",
	group: nil,
	incompleteCount: 0
)
private let groupedWork = ReminderList(
	id: UUID(uuidString: "BBBBBBBB-2222-4222-8222-222222222222")!,
	name: "Work",
	group: ReminderGroup(id: UUID(uuidString: "99999999-9999-4999-8999-999999999999")!, name: "Office"),
	incompleteCount: 2
)
private let home = ReminderList(
	id: UUID(uuidString: "AAAAAAAA-3333-4333-8333-333333333333")!,
	name: "Home",
	group: nil,
	incompleteCount: 1
)
private let lists = [home, work, groupedWork]

struct ListReferenceTests {
	@Test(arguments: [
		"Home",
		"AAAAAAAA-3333-4333-8333-333333333333",
		"aaaaaaaa-3333-4333-8333-333333333333",
		"AAAAAAAA-3",
		"x-apple-reminderkit://REMCDList/AAAAAAAA-3333-4333-8333-333333333333/contents",
		"x-apple-reminderkit://REMCDList/aaaaaaaa-3333-4333-8333-333333333333",
	])
	func findsAListByNameIDPrefixAndURL(reference: String) throws {
		#expect(try ReminderList.resolve(reference, in: lists) == home)
	}

	@Test(arguments: [
		"home",
		"Nothing",
		"",
		"AAAAAAA",
		"x-apple-reminderkit://REMCDReminder/AAAAAAAA-3333-4333-8333-333333333333",
		"x-apple-reminderkit://REMCDList/99999999-9999-4999-8999-999999999999/contents",
		"x-apple-reminderkit://REMCDList/AAAAAAAA/contents",
		"99999999-9999-4999-8999-999999999999",
		"Office",
	])
	func findsNoListForAnUnknownReferenceOrAGroup(reference: String) {
		#expect(throws: ListReferenceError.notFound(reference)) {
			try ReminderList.resolve(reference, in: lists)
		}
	}

	@Test func namesEveryListThatANameMatches() {
		#expect(throws: ListReferenceError.ambiguous("Work", [work, groupedWork])) {
			try ReminderList.resolve("Work", in: lists)
		}
	}

	@Test func namesEveryListThatAPrefixMatches() {
		#expect(throws: ListReferenceError.ambiguous("aaaaaaaa", [home, work])) {
			try ReminderList.resolve("aaaaaaaa", in: lists)
		}
	}

	@Test func treatsANameThatIsAlsoAnIDPrefixAsAmbiguous() {
		let named = ReminderList(id: UUID(), name: "BBBBBBBB", group: nil, incompleteCount: 0)

		#expect(throws: ListReferenceError.ambiguous("BBBBBBBB", [named, groupedWork])) {
			try ReminderList.resolve("BBBBBBBB", in: [named, groupedWork])
		}
	}
}
