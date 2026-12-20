import Foundation
import Testing

struct ListRow: Decodable {
	struct Group: Decodable {
		let id: String
		let name: String
	}

	let id: String
	let name: String
	let url: String
	let group: Group?
	let incompleteCount: Int
}

struct WriteResult: Decodable {
	struct List: Decodable {
		let id: String?
		let name: String
		let url: String?
		let group: ListRow.Group?
	}

	let change: String
	let dryRun: Bool
	let list: List
	let removedReminderCount: Int
}

func liveRun(_ arguments: [String]) throws -> ToolRun {
	try BuiltTool.run(arguments, timeLimit: 90)
}

func readLists() throws -> [ListRow] {
	let run = try liveRun(["lists", "--json"])
	try #require(run.status == 0, "\(run.errorOutput)")
	return try JSONDecoder().decode([ListRow].self, from: Data(run.output.utf8))
}

func write(_ arguments: [String]) throws -> WriteResult {
	let run = try liveRun(arguments + ["--json"])
	try #require(run.status == 0, "\(run.errorOutput)")
	return try JSONDecoder().decode(WriteResult.self, from: Data(run.output.utf8))
}

struct ShownReminder: Decodable, Equatable {
	struct List: Decodable, Equatable {
		let id: String
		let name: String
		let url: String
	}

	struct Section: Decodable, Equatable {
		let id: String
		let name: String
		let url: String
	}

	struct Location: Decodable, Equatable {
		let latitude: Double
		let longitude: Double
		let proximity: String
		let radius: Double
		let title: String
	}

	struct Repeat: Decodable, Equatable {
		let custom: Bool
		let frequency: String
		let interval: Int
	}

	struct Fields: Equatable {
		let due: String?
		let flagged: Bool
		let link: String?
		let location: Location?
		let notes: String?
		let priority: String
		let repeatRule: Repeat?
		let tags: [String]
		let title: String
	}

	private enum CodingKeys: String, CodingKey {
		case completed, due, flagged, id, link, list, location, notes, parentID, priority, section, subtaskIDs, tags, title, url
		case repeatRule = "repeat"
	}

	let completed: Bool
	let due: String?
	let flagged: Bool
	let id: String?
	let link: String?
	let list: List
	let location: Location?
	let notes: String?
	let parentID: String?
	let priority: String
	let repeatRule: Repeat?
	let section: Section?
	let subtaskIDs: [String]
	let tags: [String]
	let title: String
	let url: String?

	var fields: Fields {
		Fields(
			due: due,
			flagged: flagged,
			link: link,
			location: location,
			notes: notes,
			priority: priority,
			repeatRule: repeatRule,
			tags: tags,
			title: title
		)
	}
}

struct ReminderResult: Decodable {
	let change: String
	let dryRun: Bool
	let reminder: ShownReminder?
	let reminders: [ShownReminder]?
	let removedReminderCount: Int?
	let changedReminderCount: Int?
}

struct ShownList: Decodable, Equatable {
	let reminders: [ShownReminder]
	let sections: [ShownReminder.Section]
}

func shownList(_ reference: String, completed: Bool = true) throws -> ShownList {
	let run = try liveRun(["show", reference, "--json"] + (completed ? ["--completed"] : []))
	try #require(run.status == 0, "show stopped with status \(run.status)")
	return try JSONDecoder().decode(ShownList.self, from: Data(run.output.utf8))
}

func shown(_ reference: String) throws -> [ShownReminder] {
	try shownList(reference).reminders
}

func liveResult<Result: Decodable>(_ arguments: [String], as type: Result.Type = Result.self) throws -> Result {
	let run = try liveRun(arguments + ["--json"])
	try #require(run.status == 0, "\(arguments): \(run.errorOutput)")
	return try JSONDecoder().decode(Result.self, from: Data(run.output.utf8))
}

func reminderWrite(_ arguments: [String]) throws -> ReminderResult {
	try liveResult(arguments)
}

final class Ledger {
	struct Entry: Codable {
		let intent: Date
		var list: String?
		var id: String?
		var outcome: String?
		var kind: String?
	}

	static let folder = URL.applicationSupportDirectory.appending(path: "io.decoding.reminders-tests")
	private static let file = folder.appending(path: "ledger.json")

	private let lock: Int32
	private(set) var entries: [Entry]

	init() throws {
		try FileManager.default.createDirectory(
			at: Self.folder,
			withIntermediateDirectories: true,
			attributes: [.posixPermissions: 0o700]
		)
		lock = open(Self.folder.appending(path: "lock").path, O_CREAT | O_RDWR | O_EXLOCK | O_NONBLOCK, 0o600)
		try #require(lock >= 0, "another test run holds the ledger")
		entries = FileManager.default.fileExists(atPath: Self.file.path)
			? try JSONDecoder().decode([Entry].self, from: Data(contentsOf: Self.file))
			: []
	}

	deinit {
		close(lock)
	}

	func requireNoOpenEntry() throws {
		try #require(
			entries.allSatisfy { $0.outcome != nil },
			"an earlier write is not settled: make no write before a person compares Reminders with \(Self.file.path)"
		)
	}

	func intend(reminderIn list: String? = nil, kind: String? = nil) throws {
		entries.append(Entry(intent: Date(), list: list, kind: kind))
		try save()
	}

	func requireSettledChanges() throws {
		try #require(
			entries.allSatisfy { $0.outcome != nil || $0.id != nil },
			"a write is not settled: make no write before a person compares Reminders with \(Self.file.path)"
		)
	}

	func record(id: String) throws {
		entries[entries.count - 1].id = id
		try save()
	}

	func settleCreation(of id: String) throws {
		try settle(id: id, "deleted")
	}

	func settle(id: String?, _ outcome: String) throws {
		guard let index = entries.lastIndex(where: { $0.id == id && $0.outcome == nil }) else { return }
		entries[index].outcome = outcome
		try save()
	}

	private func save() throws {
		try JSONEncoder().encode(entries).write(to: Self.file, options: .atomic)
		try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.file.path)
	}
}

final class TestList {
	static let name = "reminders test"

	let id: String
	private let ledger: AnyObject
	private let otherLists: Set<String>
	private var added: Set<String> = []

	var url: String { "x-apple-reminderkit://REMCDList/\(id)/contents" }

	private init(id: String, ledger: AnyObject, otherLists: Set<String>) {
		self.id = id
		self.ledger = ledger
		self.otherLists = otherLists
	}

	func add(_ title: String, subtaskOf parent: ShownReminder? = nil) throws -> ShownReminder {
		let ledger = ledger as! Ledger
		let before = try requireOwnedContents()
		let parentID = parent?.id
		try #require(parentID.map(added.contains) ?? true, "stopped: the parent is not a reminder of this test")
		try ledger.intend(reminderIn: id)
		do {
			let target = parentID.map { ["--parent", $0] } ?? ["--list", id]
			let result = try reminderWrite(["add", title] + target)
			let reminder = try #require(result.reminder)
			let reminderID = try #require(reminder.id)
			try #require(result.change == "create" && !result.dryRun && reminder.title == title)
			try #require(reminder.list.id == id && reminder.parentID == parentID)
			try #require(before.allSatisfy { $0.id != reminderID }, "the add gave a reminder that existed before")
			try ledger.record(id: reminderID)
			try ledger.settle(id: reminderID, "created")
			added.insert(reminderID)
			return reminder
		} catch {
			if let now = try? shown(id), now.allSatisfy({ added.contains($0.id ?? "") }), now.count == before.count {
				try ledger.settle(id: nil, "nothing was created")
			}
			throw error
		}
	}

	@discardableResult
	func requireOwnedContents() throws -> [ShownReminder] {
		let named = try readLists().filter { Self.isTestName($0.name) }
		try #require(named.map(\.id) == [id], "stopped: the lists with the test name changed")
		try #require(named[0].group == nil, "stopped: the test list changed")
		let members = try shown(id)
		let unknown = members.count { member in
			!added.contains(member.id ?? "") || member.list.id != id || member.completed
				|| !member.subtaskIDs.allSatisfy(added.contains)
		}
		try #require(unknown == 0, "stopped: the test list has \(unknown) reminders that this test does not know")
		try #require(named[0].incompleteCount == members.count, "stopped: the count of the test list differs")
		let preview = try write(["lists", "delete", id, "--dry-run"])
		try #require(preview.list.id == id && preview.removedReminderCount == members.count, "stopped: unknown contents")
		return members
	}

	static func create() throws -> TestList {
		let (ledger, others) = try prepare()
		try ledger.intend()
		do {
			let created = try write(["lists", "create", name])
			let id = try #require(created.list.id)
			try #require(created.change == "create" && !created.dryRun && created.list.name == name)
			try #require(!others.contains { $0.hasPrefix(id) }, "the create gave a list that existed before")
			try ledger.record(id: id)
			return TestList(id: id, ledger: ledger, otherLists: others)
		} catch {
			if try readLists().allSatisfy({ !isTestName($0.name) }) {
				try ledger.settle(id: nil, "nothing was created")
			}
			throw error
		}
	}

	static func planCreate() throws -> WriteResult {
		let (ledger, others) = try prepare()
		try ledger.intend()
		let planned = Result { try write(["lists", "create", name, "--dry-run"]) }
		let rows = try readLists()
		try #require(rows.allSatisfy { !isTestName($0.name) }, "the dry run made a list")
		let unchanged = identities(rows) == others
		#expect(unchanged, "the lists changed during a dry run")
		try ledger.settle(id: nil, "nothing was created")
		return try planned.get()
	}

	func requireOwnedAndEmpty() throws {
		let named = try readLists().filter { Self.isTestName($0.name) }
		try #require(named.map(\.id) == [id], "stopped: the lists with the test name changed")
		try #require(named[0].group == nil && named[0].incompleteCount == 0, "stopped: the test list changed")
		let preview = try write(["lists", "delete", id, "--dry-run"])
		try #require(preview.change == "delete" && preview.dryRun && preview.list.id == id)
		try #require(preview.list.name == Self.name && preview.removedReminderCount == 0, "stopped: unknown contents")
	}

	func delete() throws {
		if try readLists().contains(where: { $0.id == id || Self.isTestName($0.name) }) {
			if try readLists().contains(where: { $0.id == id && $0.incompleteCount > 0 }) {
				let members = try requireOwnedContents()
				let result = try reminderWrite(["delete"] + members.reversed().compactMap(\.id))
				try #require(result.removedReminderCount == members.count)
				try #require(try requireOwnedContents().isEmpty, "the test reminders are still there")
			}
			try requireOwnedAndEmpty()
			let deleted = try write(["lists", "delete", id, "--yes"])
			try #require(deleted.change == "delete" && !deleted.dryRun && deleted.list.id == id)
		}
		let rows = try readLists()
		try #require(rows.allSatisfy { $0.id != id && !Self.isTestName($0.name) }, "the test list is still there")
		let unchanged = Self.identities(rows) == otherLists
		#expect(unchanged, "the lists that existed before the test changed")
		try (ledger as! Ledger).settle(id: id, "deleted")
	}

	static func prepare() throws -> (Ledger, Set<String>) {
		let ledger = try Ledger()
		try ledger.requireNoOpenEntry()
		let rows = try readLists()
		let groups = try liveResult(["groups"], as: [ShownGroup].self)
		let sections = try liveResult(["sections"], as: [ShownSection].self)
		let names = rows.map(\.name) + rows.compactMap(\.group?.name) + groups.map(\.name) + sections.map(\.name)
			+ (try readSmartLists().map(\.name)) + (try readTemplates().map(\.name))
		try #require(
			!names.contains(where: isTestName),
			"Reminders already has a list, group, section, smart list or template with the test name: it is not touched"
		)
		return (ledger, identities(rows))
	}

	static func isTestName(_ other: String) -> Bool {
		other.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix(name)
	}

	static func identities(_ rows: [ListRow]) -> Set<String> {
		Set(rows.map { "\($0.id) \($0.group?.id ?? "-") \($0.name)" })
	}
}
