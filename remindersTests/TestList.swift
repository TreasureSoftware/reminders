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

func liveRun(
	_ arguments: [String],
	revalidating: (() throws -> Void)? = nil,
	attachment: (() throws -> AttachmentEvidence)? = nil,
	gate: WriteGate = .live
) throws -> ToolRun {
	try gate.authorize(arguments, revalidate: revalidating, attachment: attachment)
	return try BuiltTool.run(arguments, timeLimit: 90)
}

func readLists() throws -> [ListRow] {
	let run = try liveRun(["lists", "--json"])
	try #require(run.status == 0, "\(run.errorOutput)")
	return try JSONDecoder().decode([ListRow].self, from: Data(run.output.utf8))
}

func write(_ arguments: [String], revalidating: (() throws -> Void)? = nil) throws -> WriteResult {
	let run = try liveRun(arguments + ["--json"], revalidating: revalidating)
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

	struct Attachment: Decodable, Equatable {
		let id: String?
		let name: String
		let url: String?
	}

	struct Fields: Equatable {
		let attachments: [String]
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
		case attachments, completed, due, flagged, id, link, list, location, notes, parentID, priority, section, subtaskIDs
		case tags, title, url
		case repeatRule = "repeat"
	}

	var attachments: [Attachment]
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
			attachments: attachments.map(\.name).sorted(),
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

func liveResult<Result: Decodable>(
	_ arguments: [String],
	as type: Result.Type = Result.self,
	revalidating: (() throws -> Void)? = nil
) throws -> Result {
	let run = try liveRun(arguments + ["--json"], revalidating: revalidating)
	try #require(run.status == 0, "\(arguments): \(run.errorOutput)")
	return try JSONDecoder().decode(Result.self, from: Data(run.output.utf8))
}

func reminderWrite(_ arguments: [String], revalidating: (() throws -> Void)? = nil) throws -> ReminderResult {
	try liveResult(arguments, revalidating: revalidating)
}

extension ToolRun {
	func refuses(_ status: Int32, code: String?) -> Bool {
		guard self.status == status, output.isEmpty else { return false }
		guard let code else { return true }
		let failure = try? JSONSerialization.jsonObject(with: Data(errorOutput.utf8)) as? [String: String]
		return failure?["error"] == code
	}

	var reportsNoChange: Bool {
		let result = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
		return status == 0 && result?["change"] as? String == "none"
	}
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

	private let file: URL
	private let lock: Int32
	private(set) var entries: [Entry]

	init(folder: URL = Ledger.folder) throws {
		try FileManager.default.createDirectory(
			at: folder,
			withIntermediateDirectories: true,
			attributes: [.posixPermissions: 0o700]
		)
		file = folder.appending(path: "ledger.json")
		lock = open(folder.appending(path: "lock").path, O_CREAT | O_RDWR | O_EXLOCK | O_NONBLOCK, 0o600)
		try #require(lock >= 0, "another test run holds the ledger")
		entries = FileManager.default.fileExists(atPath: file.path)
			? try JSONDecoder().decode([Entry].self, from: Data(contentsOf: file))
			: []
	}

	func halt() throws {
		entries.append(Entry(intent: Date(), kind: "stopped"))
		try save()
	}

	deinit {
		close(lock)
	}

	func requireNoOpenEntry() throws {
		try #require(
			entries.allSatisfy { $0.outcome != nil },
			"an earlier write is not settled: make no write before a person compares Reminders with \(file.path)"
		)
	}

	func intend(reminderIn list: String? = nil, kind: String? = nil) throws {
		entries.append(Entry(intent: Date(), list: list, kind: kind))
		try save()
	}

	func requireSettledChanges() throws {
		try #require(
			entries.allSatisfy { $0.outcome != nil || $0.id != nil },
			"a write is not settled: make no write before a person compares Reminders with \(file.path)"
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
		try JSONEncoder().encode(entries).write(to: file, options: .atomic)
		try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
	}
}

final class TestList {
	static let name = "reminders test"

	let id: String
	private let ledger: Ledger
	private let otherLists: Set<String>
	private var added: [String: ShownReminder] = [:]
	private var isDeleted = false
	private var isFinished = false

	var url: String { "x-apple-reminderkit://REMCDList/\(id)/contents" }

	private init(id: String, ledger: Ledger, otherLists: Set<String>) {
		self.id = id
		self.ledger = ledger
		self.otherLists = otherLists
	}

	func add(_ title: String, subtaskOf parent: ShownReminder? = nil) throws -> ShownReminder {
		let parentID = parent?.id
		try #require(parentID.map { added[$0] != nil } ?? true, "stopped: the parent is not a reminder of this test")
		try ledger.requireSettledChanges()
		let before = added
		try ledger.intend(reminderIn: id)
		let target = parentID.map { ["--parent", $0] } ?? ["--list", id]
		let result = try reminderWrite(["add", title] + target, revalidating: requireExpectedState)
		let reminder = try #require(result.reminder)
		let reminderID = try #require(reminder.id)
		try #require(result.change == "create" && !result.dryRun && reminder.title == title)
		try #require(reminder.list.id == id && reminder.parentID == parentID)
		try #require(before[reminderID] == nil, "the add gave a reminder that existed before")
		try ledger.record(id: reminderID)
		let after = try members()
		try OwnedReminders.require(after, follows: before, changing: Set([parentID].compactMap(\.self)), adding: [reminderID])
		added = after
		try ledger.settle(id: reminderID, "created")
		return reminder
	}

	@discardableResult
	func delete(_ references: [String]) throws -> ReminderResult {
		let preview = try reminderWrite(["delete", "--dry-run"] + references)
		let removing = Set(preview.reminders?.compactMap(\.id) ?? [])
		try #require(
			!removing.isEmpty && removing.allSatisfy { added[$0] != nil },
			"stopped: the delete would remove a reminder that this test does not know"
		)
		try ledger.requireSettledChanges()
		let before = added
		try ledger.intend(kind: "delete reminders")
		let result = try reminderWrite(["delete"] + references, revalidating: requireExpectedState)
		try #require(Set(result.reminders?.compactMap(\.id) ?? []) == removing)
		let after = try members()
		let parents = Set(removing.compactMap { before[$0]?.parentID }).subtracting(removing)
		try OwnedReminders.require(after, follows: before, changing: parents, removing: removing)
		added = after
		try ledger.settle(id: nil, "done")
		return result
	}

	@discardableResult
	func deleteList() throws -> WriteResult {
		try ledger.requireSettledChanges()
		try ledger.intend(kind: "delete list")
		let result = try write(["lists", "delete", id, "--yes"], revalidating: requireExpectedState)
		try #require(result.change == "delete" && !result.dryRun && result.list.id == id)
		try acceptDeletion()
		return result
	}

	func startInterruptibleDelete() throws -> StuckTool {
		let arguments = ["lists", "delete", id, "--yes"]
		try ledger.requireSettledChanges()
		try ledger.intend(kind: "delete list")
		try WriteGate.live.authorize(arguments, revalidate: requireOwnedAndEmpty)
		return try StuckTool(arguments)
	}

	func acceptDeletion() throws {
		let rows = try readLists()
		try #require(rows.allSatisfy { $0.id != id && !Self.isTestName($0.name) }, "the test list is still there")
		added = [:]
		isDeleted = true
		try ledger.settle(id: nil, "done")
	}

	func runWithoutChange(_ arguments: [String], expecting isExpected: (ToolRun) -> Bool) throws -> ToolRun {
		try WriteGate.live.refuseRemoval(arguments)
		guard WriteGate.isMutation(arguments) else { return try liveRun(arguments) }
		try ledger.requireSettledChanges()
		try ledger.intend(kind: "no change")
		let run = try liveRun(arguments, revalidating: requireExpectedState)
		try ledger.accept("nothing changed", stopping: .live) {
			try requireExpectedState()
			guard isExpected(run) else { throw OwnershipRefusal.unexpectedOutcome }
		}
		return run
	}

	func stopUnlessFinished() throws {
		try WriteGate.live.finish(done: isFinished, ledger)
	}

	private func members() throws -> [String: ShownReminder] {
		Dictionary(try shown(id).map { ($0.id ?? "", $0) }, uniquingKeysWith: { first, _ in first })
	}

	private func requireExpectedState() throws {
		guard isDeleted else {
			try requireOwnedContents()
			return
		}
		let rows = try readLists()
		try #require(rows.allSatisfy { $0.id != id && !Self.isTestName($0.name) }, "stopped: a test list is back")
	}

	@discardableResult
	func requireOwnedContents() throws -> [ShownReminder] {
		let named = try readLists().filter { Self.isTestName($0.name) }
		try #require(named.map(\.id) == [id], "stopped: the lists with the test name changed")
		try #require(named[0].group == nil, "stopped: the test list changed")
		let ordered = try shown(id)
		let current = Dictionary(ordered.map { ($0.id ?? "", $0) }, uniquingKeysWith: { first, _ in first })
		try OwnedReminders.require(current, follows: added)
		try #require(current.count == ordered.count, "stopped: two reminders have one ID")
		try #require(named[0].incompleteCount == ordered.count, "stopped: the count of the test list differs")
		let preview = try write(["lists", "delete", id, "--dry-run"])
		try #require(preview.list.id == id && preview.removedReminderCount == ordered.count, "stopped: unknown contents")
		return ordered
	}

	static func create() throws -> TestList {
		let (ledger, others) = try prepare()
		try ledger.intend()
		let created = try write(["lists", "create", name], revalidating: {
			let rows = try readLists()
			try #require(identities(rows) == others, "stopped: the lists changed")
		})
		let id = try #require(created.list.id)
		try #require(created.change == "create" && !created.dryRun && created.list.name == name)
		try #require(!others.contains { $0.hasPrefix(id) }, "the create gave a list that existed before")
		try ledger.record(id: id)
		return TestList(id: id, ledger: ledger, otherLists: others)
	}

	static func planCreate() throws -> WriteResult {
		let (ledger, others) = try prepare()
		try ledger.intend()
		let planned = Result { try write(["lists", "create", name, "--dry-run"]) }
		let rows = try readLists()
		try #require(rows.allSatisfy { !isTestName($0.name) }, "the dry run made a list")
		let unchanged = identities(rows) == others
		try #require(unchanged, "the lists changed during a dry run")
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
		if !isDeleted {
			let members = try requireOwnedContents()
			if !members.isEmpty {
				let result = try delete(members.reversed().compactMap(\.id))
				try #require(result.removedReminderCount == members.count)
			}
			try requireOwnedAndEmpty()
			try deleteList()
		}
		let rows = try readLists()
		try #require(rows.allSatisfy { $0.id != id && !Self.isTestName($0.name) }, "the test list is still there")
		let unchanged = Self.identities(rows) == otherLists
		try #require(unchanged, "the lists that existed before the test changed")
		try ledger.settle(id: id, "deleted")
		isDeleted = true
		isFinished = true
	}

	static func prepare() throws -> (Ledger, Set<String>) {
		try WriteGate.live.requireOpen()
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
