import Foundation
import Testing

struct ListListingTests {
	private let groupID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A0")!
	private let firstID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
	private let secondID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
	private let thirdID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!

	private var containers: [ListContainer] {
		[
			ListContainer(id: thirdID, name: "Work", isGroup: false, parentID: groupID, incompleteCount: 4),
			ListContainer(id: groupID, name: "Projects", isGroup: true, parentID: nil, incompleteCount: 0),
			ListContainer(id: secondID, name: "Home", isGroup: false, parentID: nil, incompleteCount: 0),
			ListContainer(id: firstID, name: "Home", isGroup: false, parentID: nil, incompleteCount: 2),
		]
	}

	@Test func listsEveryListWithItsGroupInAFixedOrder() throws {
		let lists = try ReminderList.listing(of: containers)

		#expect(lists.map(\.id) == [firstID, secondID, thirdID])
		#expect(lists.map(\.group?.name) == [nil, nil, "Projects"])
		#expect(lists.map(\.incompleteCount) == [2, 0, 4])
		#expect(try ReminderList.listing(of: containers.reversed()) == lists)
	}

	@Test func givesTheURLThatOpensTheListInReminders() throws {
		#expect(try ReminderList.listing(of: containers)[0].url == "x-apple-reminderkit://REMCDList/00000000-0000-0000-0000-000000000001/contents")
	}

	@Test func writesFixedJSONFields() throws {
		let text = try ListOutput.json(try ReminderList.listing(of: containers))
		let rows = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]])
		let fields: Set = ["id", "name", "url", "group", "incompleteCount"]

		#expect(rows.map { Set($0.keys) } == [fields, fields, fields])
		#expect(rows[0]["group"] is NSNull)
		#expect(rows[0]["id"] as? String == firstID.uuidString)
		let group = try #require(rows[2]["group"] as? [String: String])
		#expect(group == [
			"id": groupID.uuidString,
			"name": "Projects",
			"url": "x-apple-reminderkit://REMCDList/\(groupID.uuidString)/contents",
		])
	}

	@Test func writesOneTextLineForEachList() throws {
		let lines = ListOutput.text(try ReminderList.listing(of: containers)).split(separator: "\n")

		#expect(lines.count == 3)
		#expect(lines[2] == "Work\tProjects\t4\t\(thirdID.uuidString)\tx-apple-reminderkit://REMCDList/\(thirdID.uuidString)/contents")
		#expect(lines[0].hasPrefix("Home\t-\t2\t"))
	}

	@Test func keepsAListNameWithLineBreaksAndTabsOnOneLine() throws {
		let odd = ListContainer(id: firstID, name: "Two\nlines\tname", isGroup: false, parentID: nil, incompleteCount: 1)

		let text = ListOutput.text(try ReminderList.listing(of: [odd]))

		#expect(text.hasPrefix("Two lines name\t-\t1\t"))
		#expect(!text.contains("\n"))
	}

	@Test func listsAListOnceWhenRemindersReturnsItTwice() throws {
		let lists = try ReminderList.listing(of: containers + containers)

		#expect(lists.map(\.id) == [firstID, secondID, thirdID])
	}

	@Test func failsWhenTheGroupOfAListIsUnknown() {
		let orphan = ListContainer(id: firstID, name: "Work", isGroup: false, parentID: groupID, incompleteCount: 1)

		#expect(throws: ReminderStoreError(detail: "a list is in a group that the result does not have")) {
			_ = try ReminderList.listing(of: [orphan])
		}
	}

	@Test func acceptsAResultWithEveryExpectedList() throws {
		let lists = try ReminderList.listing(of: containers)
		let identifiers = [thirdID, firstID, secondID].map { $0.uuidString.lowercased() }

		try ReminderList.requireEveryList(identifiers, in: lists)
	}

	@Test func failsWhenAnExpectedListIsMissingFromTheResult() throws {
		let lists = try ReminderList.listing(of: containers).filter { $0.group == nil }
		let identifiers = [firstID, secondID, thirdID].map(\.uuidString)

		#expect(throws: ReminderStoreError(detail: "the result would omit 1 of 3 lists")) {
			try ReminderList.requireEveryList(identifiers, in: lists)
		}
	}

	@Test func writesAnEmptyResultForNoLists() throws {
		#expect(ListOutput.text([]).isEmpty)
		#expect(try ListOutput.json([]) == "[]")
	}
}
