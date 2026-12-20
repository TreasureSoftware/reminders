import Foundation
import Testing

struct ShownGroup: Decodable, Equatable {
	struct List: Decodable, Equatable {
		let id: String
		let name: String
		let url: String
	}

	let id: String?
	let lists: [List]
	let name: String
	let url: String?
}

struct ShownSection: Decodable, Equatable {
	let id: String?
	let list: ShownGroup.List
	let name: String
	let url: String?
}

struct GroupResult: Decodable {
	let change: String
	let dryRun: Bool
	let group: ShownGroup
}

struct SectionResult: Decodable {
	let change: String
	let dryRun: Bool
	let section: ShownSection
}

struct ShownTag: Decodable, Equatable {
	let id: String?
	let name: String
	let url: String
}

enum TestTag {
	static let prefix = "reminderstest-"
	private static let run = String(UUID().uuidString.prefix(8)).lowercased()

	static func name(_ suffix: String) -> String {
		"\(prefix)\(run)-\(suffix)"
	}

	static func isTestName(_ name: String) -> Bool {
		name.lowercased().hasPrefix(prefix)
	}
}

func readTags() throws -> [ShownTag] {
	try liveResult(["tags"])
}

func tagsSettle(within seconds: Int = 60, _ condition: ([ShownTag]) -> Bool) throws -> Bool {
	let end = Date(timeIntervalSinceNow: TimeInterval(seconds))
	while !condition(try readTags()) {
		guard Date() < end else { return false }
		Thread.sleep(forTimeInterval: 2)
	}
	return true
}

func requireNoTestTags(within seconds: Int = 0) throws {
	let clear = try tagsSettle(within: seconds) { tags in !tags.contains { TestTag.isTestName($0.name) } }
	try #require(clear, "Reminders has a tag with the test prefix")
}

func readGroups() throws -> [ShownGroup] {
	try liveResult(["groups"])
}

func readSections() throws -> [ShownSection] {
	try liveResult(["sections"])
}

struct ShownSmartList: Decodable, Equatable {
	struct Filter: Decodable, Equatable {
		let due: String?
		let flagged: Bool
		let listIDs: [String]
		let tags: [String]
	}

	let filter: Filter?
	let id: String
	let name: String
	let url: String
}

struct SmartListResult: Decodable {
	struct Row: Decodable {
		let filter: ShownSmartList.Filter?
		let id: String?
		let name: String
		let url: String?
	}

	let change: String
	let dryRun: Bool
	let smartList: Row
}

func readSmartLists() throws -> [ShownSmartList] {
	try liveResult(["smart-lists"])
}

struct ShownTemplate: Decodable, Equatable {
	let id: String
	let name: String
}

struct TemplateResult: Decodable {
	struct Row: Decodable {
		let id: String?
		let name: String
	}

	let change: String
	let dryRun: Bool
	let listID: String?
	let template: Row
}

func readTemplates() throws -> [ShownTemplate] {
	try liveResult(["templates"])
}

struct TemplateShape: Equatable {
	struct Item: Equatable {
		let fields: ShownReminder.Fields
		let section: String?
		let parent: String?
	}

	let sections: [String]
	let items: [Item]

	init(_ list: ShownList) {
		let open = list.reminders.filter { !$0.completed }
		let titles = Dictionary(open.map { ($0.id ?? "", $0.title) }, uniquingKeysWith: { first, _ in first })
		sections = list.sections.map(\.name).sorted()
		items = open
			.map { Item(fields: $0.fields, section: $0.section?.name, parent: $0.parentID.map { titles[$0] ?? "" }) }
			.sorted { $0.fields.title < $1.fields.title }
	}
}

private struct Outside: Equatable {
	struct Identities: Equatable {
		let lists: Set<String>
		let groups: [String: [String]]
		let sections: [String: ShownSection]
		let reminders: [String: ShownReminder]
		let listSections: [String: Set<String>]
		let tags: [String: ShownTag]
		let smartLists: [String: ShownSmartList]
		let templates: [String: String]
	}

	let lists: Set<String>
	let groups: [ShownGroup]
	let sections: [ShownSection]
	let contents: [String: ShownList]
	let tags: [ShownTag]
	let smartLists: [ShownSmartList]
	let templates: [ShownTemplate]

	static func read(without owned: Set<String> = []) throws -> Outside {
		let rows = try readLists().filter { !owned.contains($0.id) }
		return Outside(
			lists: TestList.identities(rows),
			groups: try readGroups().filter { !owned.contains($0.id ?? "") },
			sections: try readSections().filter { !owned.contains($0.id ?? "") },
			contents: try Dictionary(uniqueKeysWithValues: rows.map { ($0.id, try shownList($0.id)) }),
			tags: try readTags().filter { !TestTag.isTestName($0.name) },
			smartLists: try readSmartLists().filter { !owned.contains($0.id) },
			templates: try readTemplates().filter { !owned.contains($0.id) }
		)
	}

	func holds(reminder id: String) -> Bool {
		contents.values.contains { list in list.reminders.contains { $0.id == id } }
	}

	func identities() throws -> Identities {
		let members = contents.values.flatMap(\.reminders)
		return Identities(
			lists: lists,
			groups: Dictionary(uniqueKeysWithValues: groups.map { group in
				(group.id ?? "", [group.name, group.url ?? ""] + group.lists.map { "\($0.id) \($0.name)" }.sorted())
			}),
			sections: Dictionary(uniqueKeysWithValues: sections.map { ($0.id ?? "", $0) }),
			reminders: Dictionary(uniqueKeysWithValues: members.map { ($0.id ?? "", $0) }),
			listSections: contents.mapValues { Set($0.sections.map { "\($0.id) \($0.name)" }) },
			tags: Dictionary(uniqueKeysWithValues: tags.map { ($0.name, $0) }),
			smartLists: Dictionary(uniqueKeysWithValues: smartLists.map { ($0.id, $0) }),
			templates: Dictionary(uniqueKeysWithValues: templates.map { ($0.id, $0.name) })
		)
	}
}

final class TestSpace {
	private let ledger: Ledger
	private let outside: Outside
	private(set) var lists: [String: String] = [:]
	private(set) var groups: [String: String] = [:]
	private(set) var sections: [String: (name: String, listID: String)] = [:]
	private(set) var smartLists: [String: ShownSmartList] = [:]
	private(set) var reminders: Set<String> = []
	private(set) var completed: Set<String> = []
	private(set) var templates: [String: String] = [:]
	private var comparesAfterEachDelete = false

	init() throws {
		ledger = try TestList.prepare().0
		outside = try Outside.read()
		let again = try Outside.read()
		let strict = again == outside
		let identity = try again.identities() == outside.identities()
		print(#"{"twoReadsStrictEqual":\#(strict),"twoReadsIdentityEqual":\#(identity)}"#)
		try #require(strict && identity, "stopped: two reads of the other objects differ")
	}

	private func carriers(of tag: String) throws -> [String] {
		try #require(TestTag.isTestName(tag), "stopped: the tag is not a tag of this test")
		let ids = try readLists().flatMap { try shown($0.id) }
			.filter { member in member.tags.contains { $0.lowercased() == tag.lowercased() } }
			.compactMap(\.id)
		try #require(ids.allSatisfy(reminders.contains), "stopped: a reminder that this test does not know has the tag")
		return ids
	}

	func changeTag(_ arguments: [String], of names: [String]) throws -> ToolRun {
		let affected = try Set(names.flatMap { try carriers(of: $0) })
		return try change(affected.sorted(), ["tags"] + arguments)
	}

	func requireOwned() throws {
		try ledger.requireSettledChanges()
		let made = try readTemplates().filter { TestList.isTestName($0.name) }
		try #require(Set(made.map(\.id)) == Set(templates.keys), "stopped: the templates with the test name changed")
		try #require(made.allSatisfy { templates[$0.id] == $0.name }, "stopped: a test template changed")
		let smart = try readSmartLists().filter { TestList.isTestName($0.name) }
		try #require(Set(smart.map(\.id)) == Set(smartLists.keys), "stopped: the smart lists with the test name changed")
		try #require(smart.allSatisfy { smartLists[$0.id]?.name == $0.name }, "stopped: a test smart list changed")
		let rows = try readLists().filter { TestList.isTestName($0.name) }
		try #require(Set(rows.map(\.id)) == Set(lists.keys), "stopped: the lists with the test name changed")
		try #require(
			rows.allSatisfy { lists[$0.id] == $0.name && ($0.group.map { groups[$0.id] != nil } ?? true) },
			"stopped: a test list changed"
		)
		let named = try readGroups().filter { TestList.isTestName($0.name) }
		try #require(Set(named.compactMap(\.id)) == Set(groups.keys), "stopped: the groups with the test name changed")
		try #require(
			named.allSatisfy { group in
				groups[group.id ?? ""] == group.name && group.lists.allSatisfy { lists[$0.id] != nil }
			},
			"stopped: a test group has contents that this test does not know"
		)
		let found = try readSections().filter { lists[$0.list.id] != nil || TestList.isTestName($0.name) }
		try #require(Set(found.compactMap(\.id)) == Set(sections.keys), "stopped: the test sections changed")
		try #require(
			found.allSatisfy { section in
				sections[section.id ?? ""].map { $0 == (section.name, section.list.id) } ?? false
			},
			"stopped: a test section changed"
		)
		var seen: Set<String> = []
		for row in rows {
			let members = try shown(row.id)
			let unknown = members.count { member in
				!reminders.contains(member.id ?? "") || member.list.id != row.id
					|| member.completed != completed.contains(member.id ?? "")
					|| !member.subtaskIDs.allSatisfy(reminders.contains)
			}
			try #require(unknown == 0, "stopped: a test list has \(unknown) reminders that this test does not know")
			try #require(row.incompleteCount == members.count { !$0.completed }, "stopped: the count of a test list differs")
			seen.formUnion(members.compactMap(\.id))
		}
		try #require(seen == reminders, "stopped: a reminder of this test is not in a test list")
	}

	func requireOutsideUnchanged() throws {
		let owned = Set(lists.keys).union(groups.keys).union(sections.keys).union(smartLists.keys).union(templates.keys)
		let now = try Outside.read(without: owned)
		let sameLists = now.lists == outside.lists
		#expect(sameLists, "the lists that existed before the test changed")
		let sameGroups = now.groups == outside.groups
		#expect(sameGroups, "the groups that existed before the test changed")
		let sameSections = now.sections == outside.sections
		#expect(sameSections, "the sections that existed before the test changed")
		let sameContents = now.contents == outside.contents
		#expect(sameContents, "the reminders of the other lists changed")
		let sameTags = now.tags == outside.tags
		#expect(sameTags, "the tags that existed before the test changed")
		let sameSmartLists = now.smartLists == outside.smartLists
		#expect(sameSmartLists, "the smart lists that existed before the test changed")
		let sameTemplates = now.templates == outside.templates
		#expect(sameTemplates, "the templates that existed before the test changed")
		let identity = try now.identities() == outside.identities()
		print(#"{"postStrictEqual":\#(now == outside),"postIdentityEqual":\#(identity)}"#)
		#expect(identity, "an object that existed before the test changed")
	}

	private func compareAfterDelete() throws {
		if comparesAfterEachDelete {
			try requireOutsideUnchanged()
		}
	}

	func createTemplate(_ name: String, from listID: String) throws -> String {
		try #require(TestList.isTestName(name), "stopped: the name is not a test name")
		try #require(lists[listID] != nil, "stopped: the list is not a list of this test")
		try requireOwned()
		comparesAfterEachDelete = true
		try ledger.intend(kind: "template")
		let run = try liveRun(["templates", "create", name, "--from", listID, "--json"])
		if run.status != 0 {
			let found = try readTemplates().filter { $0.name == name && templates[$0.id] == nil }
			if found.isEmpty {
				try ledger.settle(id: nil, "nothing was created")
			} else if found.count == 1 {
				try record(found[0].id, "created by a failed create")
				templates[found[0].id] = name
			}
		}
		try #require(run.status == 0, "\(run.errorOutput)")
		let result = try JSONDecoder().decode(TemplateResult.self, from: Data(run.output.utf8))
		let id = try #require(result.template.id)
		try #require(result.change == "create" && !result.dryRun && result.template.name == name && result.listID == listID)
		try #require(!outside.templates.contains { $0.id == id }, "the create gave a template that existed before")
		try record(id)
		templates[id] = name
		try #require(try readTemplates().contains(ShownTemplate(id: id, name: name)), "the new template reads back differently")
		return id
	}

	func deleteTemplate(_ id: String) throws -> TemplateResult {
		try #require(templates[id] != nil, "stopped: the template is not a template of this test")
		let result = try change("delete template") {
			let result = try liveResult(["templates", "delete", id, "--yes"], as: TemplateResult.self)
			try #require(result.change == "delete" && !result.dryRun && result.template.id == id)
			templates[id] = nil
			try ledger.settleCreation(of: id)
			return result
		}
		try compareAfterDelete()
		return result
	}

	func createList(_ name: String, from templateID: String, of source: ShownList, in groupID: String? = nil) throws -> String {
		try #require(TestList.isTestName(name), "stopped: the name is not a test name")
		try #require(templates[templateID] != nil, "stopped: the template is not a template of this test")
		try requireOwned()
		try ledger.intend(kind: "list")
		let target = groupID.map { ["--group", $0] } ?? []
		let run = try liveRun(["lists", "create", name, "--template", templateID, "--json"] + target)
		if run.status != 0 {
			let found = try readLists().filter { $0.name == name && lists[$0.id] == nil }
			if found.isEmpty {
				try ledger.settle(id: nil, "nothing was created")
			} else if found.count == 1 {
				try record(found[0].id, "created by a failed create")
				lists[found[0].id] = name
				try adoptContents(of: found[0].id, copiedFrom: source)
			}
		}
		try #require(run.status == 0, "\(run.errorOutput)")
		let result = try JSONDecoder().decode(WriteResult.self, from: Data(run.output.utf8))
		let id = try #require(result.list.id)
		try #require(result.change == "create" && !result.dryRun && result.list.name == name)
		try #require(result.list.group?.id == groupID)
		try #require(!outside.lists.contains { $0.hasPrefix(id) }, "the create gave a list that existed before")
		try record(id)
		lists[id] = name
		try adoptContents(of: id, copiedFrom: source)
		return id
	}

	private func adoptContents(of listID: String, copiedFrom source: ShownList) throws {
		let made = try shownList(listID)
		let titles = Set(source.reminders.map(\.title))
		let names = Set(source.sections.map(\.name))
		try #require(
			made.reminders.allSatisfy { member in
				titles.contains(member.title) && member.list.id == listID
					&& member.id.map { !reminders.contains($0) && !outside.holds(reminder: $0) } ?? false
			},
			"stopped: the new list has a reminder that is not a copy of a test reminder"
		)
		try #require(
			made.sections.allSatisfy { section in
				names.contains(section.name) && sections[section.id] == nil && !outside.sections.contains { $0.id == section.id }
			},
			"stopped: the new list has a section that is not a copy of a test section"
		)
		for section in made.sections {
			try ledger.intend(kind: "copied section")
			try record(section.id)
			sections[section.id] = (section.name, listID)
		}
		for id in made.reminders.compactMap(\.id) {
			try ledger.intend(kind: "copied reminder")
			try record(id, "created")
			reminders.insert(id)
		}
		completed.formUnion(made.reminders.filter(\.completed).compactMap(\.id))
	}

	func createSmartList(_ name: String, _ filters: [String]) throws -> String {
		try #require(TestList.isTestName(name), "stopped: the name is not a test name")
		try requireOwned()
		try ledger.intend(kind: "smart list")
		let run = try liveRun(["smart-lists", "create", name, "--json"] + filters)
		if run.status != 0 {
			let found = try readSmartLists().filter { $0.name == name && smartLists[$0.id] == nil }
			if found.isEmpty {
				try ledger.settle(id: nil, "nothing was created")
			} else if found.count == 1 {
				try record(found[0].id, "created by a failed create")
				smartLists[found[0].id] = found[0]
			}
		}
		try #require(run.status == 0, "\(run.errorOutput)")
		let result = try JSONDecoder().decode(SmartListResult.self, from: Data(run.output.utf8))
		let id = try #require(result.smartList.id)
		try #require(result.change == "create" && !result.dryRun && result.smartList.name == name)
		try #require(!outside.smartLists.contains { $0.id == id }, "the create gave a smart list that existed before")
		try record(id)
		let url = try #require(result.smartList.url)
		let created = ShownSmartList(filter: result.smartList.filter, id: id, name: name, url: url)
		smartLists[id] = created
		try #require(try readSmartLists().contains(created), "the new smart list reads back differently")
		return id
	}

	func deleteSmartList(_ id: String) throws -> SmartListResult {
		try #require(smartLists[id] != nil, "stopped: the smart list is not a smart list of this test")
		return try change("delete smart list") {
			let result = try liveResult(["smart-lists", "delete", id, "--yes"], as: SmartListResult.self)
			try #require(result.change == "delete" && !result.dryRun && result.smartList.id == id)
			smartLists[id] = nil
			try ledger.settleCreation(of: id)
			return result
		}
	}

	private func change<Result>(_ kind: String, _ body: () throws -> Result) throws -> Result {
		try requireOwned()
		try ledger.intend(kind: kind)
		let result = try body()
		try ledger.settle(id: nil, "done")
		return result
	}

	private func record(_ id: String, _ outcome: String? = nil) throws {
		try ledger.record(id: id)
		if let outcome {
			try ledger.settle(id: id, outcome)
		}
	}

	func createGroup(_ name: String) throws -> String {
		try requireOwned()
		try ledger.intend(kind: "group")
		let result = try liveResult(["groups", "create", name], as: GroupResult.self)
		let id = try #require(result.group.id)
		try #require(result.change == "create" && !result.dryRun && result.group.name == name && result.group.lists.isEmpty)
		try #require(!outside.groups.contains { $0.id == id }, "the create gave a group that existed before")
		try record(id)
		groups[id] = name
		return id
	}

	func createList(_ name: String, in groupID: String? = nil) throws -> String {
		try requireOwned()
		try ledger.intend(kind: "list")
		let target = groupID.map { ["--group", $0] } ?? []
		let result = try write(["lists", "create", name] + target)
		let id = try #require(result.list.id)
		try #require(result.change == "create" && !result.dryRun && result.list.name == name)
		try #require(result.list.group?.id == groupID)
		try #require(!outside.lists.contains { $0.hasPrefix(id) }, "the create gave a list that existed before")
		try record(id)
		lists[id] = name
		return id
	}

	func createSection(_ name: String, in listID: String) throws -> String {
		try #require(lists[listID] != nil, "stopped: the list is not a list of this test")
		try requireOwned()
		try ledger.intend(kind: "section")
		let result = try liveResult(["sections", "create", name, "--list", listID], as: SectionResult.self)
		let id = try #require(result.section.id)
		try #require(result.change == "create" && !result.dryRun && result.section.name == name)
		try #require(result.section.list.id == listID)
		try #require(!outside.sections.contains { $0.id == id }, "the create gave a section that existed before")
		try record(id)
		sections[id] = (name, listID)
		return id
	}

	func add(_ title: String, _ target: [String]) throws -> ShownReminder {
		try requireOwned()
		try ledger.intend(kind: "reminder")
		let run = try liveRun(["add", title, "--json"] + target)
		if run.status != 0 {
			try accountForFailedAdd(of: title)
		}
		try #require(run.status == 0, "\(run.errorOutput)")
		let result = try JSONDecoder().decode(ReminderResult.self, from: Data(run.output.utf8))
		let reminder = try #require(result.reminder)
		let id = try #require(reminder.id)
		try #require(result.change == "create" && !result.dryRun && reminder.title == title)
		try #require(lists[reminder.list.id] != nil && !reminders.contains(id))
		try record(id, "created")
		reminders.insert(id)
		return reminder
	}

	private func members() throws -> [ShownReminder] {
		try lists.keys.sorted().flatMap { try shown($0) }
	}

	private func accountForFailedAdd(of title: String) throws {
		let found = try members().filter { $0.title == title && !reminders.contains($0.id ?? "") }
		if found.isEmpty {
			try ledger.settle(id: nil, "nothing was created")
		} else if found.count == 1, let id = found[0].id {
			try record(id, "created by a failed add")
			reminders.insert(id)
		}
	}

	func change(_ reminderIDs: [String], _ arguments: [String]) throws -> ToolRun {
		try #require(reminderIDs.allSatisfy(reminders.contains), "stopped: a reminder is not a reminder of this test")
		try requireOwned()
		let targets = try members().filter { reminderIDs.contains($0.id ?? "") }
		let run = try TagWriteGuard.guarded(arguments, owned: smartLists, smartLists: readSmartLists) {
			try ledger.intend(kind: arguments.first)
			return try liveRun(arguments + ["--json"])
		}
		let after = try members()
		let generated = after.filter { !reminders.contains($0.id ?? "") }
		try #require(
			generated.allSatisfy { new in new.completed && targets.contains { $0.title == new.title && $0.repeatRule != nil } },
			"stopped: a test list has a reminder that this write cannot have made"
		)
		for id in generated.compactMap(\.id) {
			try ledger.intend(kind: "generated reminder")
			try record(id, "created")
			reminders.insert(id)
		}
		completed = Set(after.filter(\.completed).compactMap(\.id))
		try ledger.settle(id: nil, run.status == 0 ? "done" : "failed, then read back")
		try requireOwned()
		return run
	}

	func changed(_ reminderIDs: [String], _ arguments: [String]) throws -> ReminderResult {
		let run = try change(reminderIDs, arguments)
		try #require(run.status == 0, "\(run.errorOutput)")
		let result = try JSONDecoder().decode(ReminderResult.self, from: Data(run.output.utf8))
		try #require(!result.dryRun)
		return result
	}

	func move(_ reminderID: String, _ target: [String]) throws -> ReminderResult {
		try #require(reminders.contains(reminderID), "stopped: the reminder is not a reminder of this test")
		return try change("move") {
			let result = try reminderWrite(["move", reminderID] + target)
			try #require(result.reminder?.id == reminderID && !result.dryRun)
			return result
		}
	}

	func editList(_ id: String, _ arguments: [String], name: String? = nil) throws -> WriteResult {
		try #require(lists[id] != nil, "stopped: the list is not a list of this test")
		return try change("edit list") {
			let run = try liveRun(["lists", "edit", id, "--json"] + arguments)
			try #require(run.status == 0, "\(run.errorOutput)")
			let result = try JSONDecoder().decode(EditedList.self, from: Data(run.output.utf8))
			try #require(result.list.id == id && !result.dryRun)
			if let name {
				lists[id] = name
			}
			return WriteResult(change: result.change, dryRun: result.dryRun, list: result.list, removedReminderCount: 0)
		}
	}

	func renameGroup(_ id: String, to name: String) throws -> GroupResult {
		try #require(groups[id] != nil, "stopped: the group is not a group of this test")
		return try change("edit group") {
			let result = try liveResult(["groups", "edit", id, "--name", name], as: GroupResult.self)
			try #require(result.group.id == id && result.group.name == name && !result.dryRun)
			groups[id] = name
			return result
		}
	}

	func renameSection(_ id: String, to name: String) throws -> SectionResult {
		let section = try #require(sections[id], "stopped: the section is not a section of this test")
		return try change("edit section") {
			let result = try liveResult(["sections", "edit", id, "--name", name], as: SectionResult.self)
			try #require(result.section.id == id && result.section.name == name && !result.dryRun)
			sections[id] = (name, section.listID)
			return result
		}
	}

	func deleteReminders(_ ids: [String]) throws {
		try #require(ids.allSatisfy(reminders.contains), "stopped: a reminder is not a reminder of this test")
		try change("delete reminders") {
			let preview = try reminderWrite(["delete", "--dry-run"] + ids)
			try #require(
				preview.reminders?.compactMap(\.id).allSatisfy(reminders.contains) == true,
				"stopped: the delete would remove a reminder that this test does not know"
			)
			let result = try reminderWrite(["delete"] + ids)
			try #require(result.reminders?.compactMap(\.id).allSatisfy(reminders.contains) == true)
			reminders.subtract(result.reminders?.compactMap(\.id) ?? [])
			completed.formIntersection(reminders)
		}
		try compareAfterDelete()
	}

	func deleteSection(_ id: String) throws -> SectionResult {
		try #require(sections[id] != nil, "stopped: the section is not a section of this test")
		let result = try change("delete section") {
			let result = try liveResult(["sections", "delete", id, "--yes"], as: SectionResult.self)
			try #require(result.change == "delete" && !result.dryRun && result.section.id == id)
			sections[id] = nil
			try ledger.settleCreation(of: id)
			return result
		}
		try compareAfterDelete()
		return result
	}

	func deleteGroup(_ id: String) throws -> GroupResult {
		try #require(groups[id] != nil, "stopped: the group is not a group of this test")
		let result = try change("delete group") {
			let result = try liveResult(["groups", "delete", id, "--yes"], as: GroupResult.self)
			try #require(result.change == "delete" && !result.dryRun && result.group.id == id)
			groups[id] = nil
			try ledger.settleCreation(of: id)
			return result
		}
		try compareAfterDelete()
		return result
	}

	private func deleteList(_ id: String) throws {
		try requireOwned()
		let preview = try write(["lists", "delete", id, "--dry-run"])
		try #require(preview.list.id == id && preview.removedReminderCount == 0, "stopped: unknown contents")
		try change("delete list") {
			let result = try write(["lists", "delete", id, "--yes"])
			try #require(result.change == "delete" && !result.dryRun && result.list.id == id)
			lists[id] = nil
			for (sectionID, section) in sections where section.listID == id {
				sections[sectionID] = nil
				try ledger.settleCreation(of: sectionID)
			}
			try ledger.settleCreation(of: id)
		}
		try compareAfterDelete()
	}

	func dismantle() throws {
		try requireOwned()
		for id in templates.keys.sorted() {
			_ = try deleteTemplate(id)
		}
		for id in smartLists.keys.sorted() {
			_ = try deleteSmartList(id)
		}
		let tagged = try members().compactMap { reminder in reminder.id.map { (id: $0, tags: reminder.tags) } }
		for cleanup in TagWriteGuard.cleanupWrites(of: tagged) {
			_ = try changed([cleanup.id], cleanup.arguments)
		}
		if !reminders.isEmpty {
			let tops = try lists.keys.sorted().flatMap { try shown($0) }.filter { $0.parentID == nil }.compactMap(\.id)
			try deleteReminders(tops)
		}
		for id in sections.keys.sorted() {
			_ = try deleteSection(id)
		}
		for row in try readLists() where lists[row.id] != nil && row.group != nil {
			_ = try editList(row.id, ["--no-group"])
		}
		for id in groups.keys.sorted() {
			_ = try deleteGroup(id)
		}
		for id in lists.keys.sorted() {
			try deleteList(id)
		}
		try requireOwned()
		try requireOutsideUnchanged()
	}
}

private struct EditedList: Decodable {
	let change: String
	let dryRun: Bool
	let list: WriteResult.List
}

func remove(_ space: TestSpace) {
	do {
		try space.dismantle()
	} catch {
		Issue.record(error, "the cleanup of the test objects stopped")
	}
}
