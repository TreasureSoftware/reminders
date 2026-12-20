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

	init(_ list: ShownList) throws {
		let ids = list.reminders.compactMap(\.id)
		let open = list.reminders.filter { !$0.completed }
		let titles = Dictionary(open.map { ($0.id ?? "", $0.title) }, uniquingKeysWith: { first, _ in first })
		let names = Dictionary(list.sections.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
		guard Set(ids).count == ids.count, Set(open.map(\.title)).count == open.count,
			names.count == list.sections.count, Set(names.values).count == names.count
		else { throw OwnershipRefusal.ambiguousFixture }
		let resolves = open.allSatisfy { member in
			(member.parentID.map { titles[$0] != nil } ?? true) && (member.section.map { names[$0.id] != nil } ?? true)
		}
		guard ids.count == list.reminders.count, list.listsEachSubtaskOnce, resolves else {
			throw OwnershipRefusal.brokenRelationship
		}
		sections = names.values.sorted()
		items = open
			.map { member in
				Item(
					fields: member.fields,
					section: member.section.flatMap { names[$0.id] },
					parent: member.parentID.flatMap { titles[$0] }
				)
			}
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

	var contentIDs: Set<String> {
		Set(contents.values.flatMap { $0.reminders.compactMap(\.id) + $0.sections.map(\.id) })
			.union(sections.compactMap(\.id))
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
	private(set) var lists: [String: (name: String, groupID: String?)] = [:]
	private(set) var groups: [String: String] = [:]
	private(set) var sections: [String: (name: String, listID: String)] = [:]
	private(set) var smartLists: [String: ShownSmartList] = [:]
	private(set) var templates: [String: OwnedTemplate] = [:]
	private var contents: [String: ShownReminder] = [:]
	private var isDismantled = false

	var reminders: Set<String> { Set(contents.keys) }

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
		return try change(affected.sorted(), ["tags"] + arguments) { [self] in
			let now = try Set(names.flatMap { try carriers(of: $0) })
			try #require(now == affected, "stopped: the reminders that have the tag changed")
		}
	}

	func requireOwned() throws {
		try ledger.requireSettledChanges()
		try requireObjects()
	}

	private func requireObjects() throws {
		let made = try readTemplates().filter { TestList.isTestName($0.name) }
		try #require(Set(made.map(\.id)) == Set(templates.keys), "stopped: the templates with the test name changed")
		try #require(made.allSatisfy { templates[$0.id]?.name == $0.name }, "stopped: a test template changed")
		let smart = try readSmartLists().filter { TestList.isTestName($0.name) }
		_ = try OwnedSmartLists.accept(smart, follows: smartLists)
		let rows = try readLists().filter { TestList.isTestName($0.name) }
		try #require(Set(rows.map(\.id)) == Set(lists.keys), "stopped: the lists with the test name changed")
		try #require(
			rows.allSatisfy { lists[$0.id]?.name == $0.name && lists[$0.id]?.groupID == $0.group?.id },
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
		var current: [ShownReminder] = []
		for row in rows {
			let listed = try shown(row.id)
			try #require(listed.allSatisfy { $0.list.id == row.id }, "stopped: a test list shows another list")
			try #require(row.incompleteCount == listed.count { !$0.completed }, "stopped: the count of a test list differs")
			current += listed
		}
		let byID = Dictionary(current.map { ($0.id ?? "", $0) }, uniquingKeysWith: { first, _ in first })
		try #require(byID.count == current.count, "stopped: two reminders have one ID")
		try OwnedReminders.require(byID, follows: contents)
	}

	func requireOutsideUnchanged() throws {
		let owned = Set(lists.keys).union(groups.keys).union(sections.keys).union(smartLists.keys).union(templates.keys)
		let now = try Outside.read(without: owned)
		let identity = try now.identities() == outside.identities()
		print(#"{"postStrictEqual":\#(now == outside),"postIdentityEqual":\#(identity)}"#)
		let sameLists = now.lists == outside.lists
		try #require(sameLists, "the lists that existed before the test changed")
		let sameGroups = now.groups == outside.groups
		try #require(sameGroups, "the groups that existed before the test changed")
		let sameSections = now.sections == outside.sections
		try #require(sameSections, "the sections that existed before the test changed")
		let sameContents = now.contents == outside.contents
		try #require(sameContents, "the reminders of the other lists changed")
		let sameTags = now.tags == outside.tags
		try #require(sameTags, "the tags that existed before the test changed")
		let sameSmartLists = now.smartLists == outside.smartLists
		try #require(sameSmartLists, "the smart lists that existed before the test changed")
		let sameTemplates = now.templates == outside.templates
		try #require(sameTemplates, "the templates that existed before the test changed")
		try #require(identity, "an object that existed before the test changed")
	}

	func createTemplate(_ name: String, from listID: String) throws -> String {
		try #require(TestList.isTestName(name), "stopped: the name is not a test name")
		try #require(lists[listID] != nil, "stopped: the list is not a list of this test")
		try ledger.requireSettledChanges()
		let source = try templateSource(listID)
		try ledger.intend(kind: "template")
		let result = try liveResult(
			["templates", "create", name, "--from", listID],
			as: TemplateResult.self,
			revalidating: { [self] in
				try requireObjects()
				guard try templateSource(listID) == source else { throw OwnershipRefusal.sourceDiffers }
			}
		)
		let id = try #require(result.template.id)
		try #require(result.change == "create" && !result.dryRun && result.template.name == name && result.listID == listID)
		try #require(templates[id] == nil && !outside.templates.contains { $0.id == id }, "the create gave an old template")
		try record(id)
		templates[id] = OwnedTemplate(name: name, source: source)
		try requireObjects()
		return id
	}

	private func templateSource(_ listID: String) throws -> TemplateShape {
		try TemplateSource.shape(
			of: try shownList(listID),
			listID: listID,
			owned: contents,
			sections: sections.filter { $0.value.listID == listID }.mapValues(\.name)
		)
	}

	func deleteTemplate(_ id: String) throws -> TemplateResult {
		let template = try #require(templates[id], "stopped: the template is not a template of this test")
		try template.requireProven()
		let result = try mutate("delete template") {
			let result = try liveResult(
				["templates", "delete", id, "--yes"],
				as: TemplateResult.self,
				revalidating: requireObjects
			)
			try #require(result.change == "delete" && !result.dryRun && result.template.id == id)
			templates[id] = nil
			try ledger.settleCreation(of: id)
			return result
		}
		try requireOutsideUnchanged()
		return result
	}

	func createList(_ name: String, from templateID: String, in groupID: String? = nil) throws -> String {
		try #require(TestList.isTestName(name), "stopped: the name is not a test name")
		let template = try #require(templates[templateID], "stopped: the template is not a template of this test")
		try ledger.requireSettledChanges()
		try ledger.intend(kind: "list")
		let target = groupID.map { ["--group", $0] } ?? []
		let result = try write(["lists", "create", name, "--template", templateID] + target, revalidating: requireObjects)
		let id = try #require(result.list.id)
		try #require(result.change == "create" && !result.dryRun && result.list.name == name)
		try #require(result.list.group?.id == groupID)
		try #require(lists[id] == nil && !outside.lists.contains { $0.hasPrefix(id) }, "the create gave an old list")
		try record(id)
		lists[id] = (name, groupID)
		let made = try shownList(id)
		try CopyProof.require(
			made,
			again: try shownList(id),
			listID: id,
			matches: template.source,
			existing: outside.contentIDs.union(reminders).union(sections.keys)
		)
		for section in made.sections {
			try ledger.intend(kind: "copied section")
			try record(section.id)
			sections[section.id] = (section.name, id)
		}
		for reminder in made.reminders {
			let reminderID = try #require(reminder.id)
			try ledger.intend(kind: "copied reminder")
			try record(reminderID, "created")
			contents[reminderID] = reminder
		}
		templates[templateID]?.isProven = true
		try requireObjects()
		return id
	}

	func createSmartList(_ name: String, _ filters: [String]) throws -> String {
		try #require(TestList.isTestName(name), "stopped: the name is not a test name")
		try ledger.requireSettledChanges()
		try ledger.intend(kind: "smart list")
		let result = try liveResult(
			["smart-lists", "create", name] + filters,
			as: SmartListResult.self,
			revalidating: requireObjects
		)
		let id = try #require(result.smartList.id)
		try #require(result.change == "create" && !result.dryRun && result.smartList.name == name)
		try #require(
			smartLists[id] == nil && !outside.smartLists.contains { $0.id == id },
			"the create gave an old smart list"
		)
		try record(id)
		let url = try #require(result.smartList.url)
		let filter = try #require(result.smartList.filter, "stopped: the new smart list has no readable filter")
		smartLists[id] = ShownSmartList(filter: filter, id: id, name: name, url: url)
		try requireObjects()
		return id
	}

	func deleteSmartList(_ id: String) throws -> SmartListResult {
		try #require(smartLists[id] != nil, "stopped: the smart list is not a smart list of this test")
		let result = try mutate("delete smart list") {
			let result = try liveResult(
				["smart-lists", "delete", id, "--yes"],
				as: SmartListResult.self,
				revalidating: requireObjects
			)
			try #require(result.change == "delete" && !result.dryRun && result.smartList.id == id)
			smartLists[id] = nil
			try ledger.settleCreation(of: id)
			return result
		}
		try requireOutsideUnchanged()
		return result
	}

	private func mutate<Result>(_ kind: String, _ body: () throws -> Result) throws -> Result {
		try ledger.requireSettledChanges()
		try ledger.intend(kind: kind)
		let result = try body()
		try requireObjects()
		try ledger.settle(id: nil, "done")
		return result
	}

	private func record(_ id: String, _ outcome: String? = nil) throws {
		try ledger.record(id: id)
		if let outcome {
			try ledger.settle(id: id, outcome)
		}
	}

	func runWithoutChange(_ arguments: [String], expecting isExpected: (ToolRun) -> Bool) throws -> ToolRun {
		try WriteGate.live.refuseRemoval(arguments)
		guard WriteGate.isMutation(arguments) else { return try liveRun(arguments, attachment: attachmentEvidence) }
		try ledger.requireSettledChanges()
		try ledger.intend(kind: "no change")
		let run = try liveRun(arguments, revalidating: requireObjects, attachment: attachmentEvidence)
		try ledger.accept("nothing changed", stopping: .live) {
			try requireObjects()
			guard isExpected(run) else { throw OwnershipRefusal.unexpectedOutcome }
		}
		return run
	}

	func resultWithoutChange<Result: Decodable>(_ arguments: [String], as type: Result.Type = Result.self) throws -> Result {
		let run = try runWithoutChange(arguments + ["--json"]) { $0.reportsNoChange }
		try #require(run.status == 0, "\(arguments): \(run.errorOutput)")
		return try JSONDecoder().decode(Result.self, from: Data(run.output.utf8))
	}

	private var outsideAttachments: Set<String> {
		Set(outside.contents.values.flatMap { $0.reminders.flatMap { $0.attachments.compactMap(\.id) } })
	}

	private func attachmentEvidence() throws -> AttachmentEvidence {
		try requireObjects()
		return AttachmentEvidence(
			listed: try liveResult(["attachments"]),
			owned: contents,
			outside: outsideAttachments
		)
	}

	func attach(_ path: String, to reminderID: String) throws {
		try changeAttachments(of: reminderID, ["edit", reminderID, "--attach", path], .attaching(1))
	}

	func deleteAttachment(_ attachmentID: String, of reminderID: String) throws {
		try changeAttachments(of: reminderID, ["attachments", "delete", attachmentID], .removing(attachmentID))
	}

	private func changeAttachments(of reminderID: String, _ arguments: [String], _ edit: AttachmentEdit) throws {
		try #require(reminders.contains(reminderID), "stopped: the reminder is not a reminder of this test")
		try ledger.requireSettledChanges()
		try ledger.intend(kind: "attachment")
		let run = try liveRun(arguments + ["--json"], revalidating: requireObjects, attachment: attachmentEvidence)
		try ledger.accept("done", stopping: .live) {
			guard run.status == 0 else { throw OwnershipRefusal.unexpectedOutcome }
			let after = try members()
			try OwnedReminders.require(after, follows: contents, applying: edit, to: reminderID, outside: outsideAttachments)
			contents = after
			try requireObjects()
		}
	}

	func createGroup(_ name: String) throws -> String {
		try ledger.requireSettledChanges()
		try ledger.intend(kind: "group")
		let result = try liveResult(["groups", "create", name], as: GroupResult.self, revalidating: requireObjects)
		let id = try #require(result.group.id)
		try #require(result.change == "create" && !result.dryRun && result.group.name == name && result.group.lists.isEmpty)
		try #require(groups[id] == nil && !outside.groups.contains { $0.id == id }, "the create gave an old group")
		try record(id)
		groups[id] = name
		try requireObjects()
		return id
	}

	func createList(_ name: String, in groupID: String? = nil) throws -> String {
		try ledger.requireSettledChanges()
		try ledger.intend(kind: "list")
		let target = groupID.map { ["--group", $0] } ?? []
		let result = try write(["lists", "create", name] + target, revalidating: requireObjects)
		let id = try #require(result.list.id)
		try #require(result.change == "create" && !result.dryRun && result.list.name == name)
		try #require(result.list.group?.id == groupID)
		try #require(lists[id] == nil && !outside.lists.contains { $0.hasPrefix(id) }, "the create gave an old list")
		try record(id)
		lists[id] = (name, groupID)
		try requireObjects()
		return id
	}

	func createSection(_ name: String, in listID: String) throws -> String {
		try #require(lists[listID] != nil, "stopped: the list is not a list of this test")
		try ledger.requireSettledChanges()
		try ledger.intend(kind: "section")
		let result = try liveResult(
			["sections", "create", name, "--list", listID],
			as: SectionResult.self,
			revalidating: requireObjects
		)
		let id = try #require(result.section.id)
		try #require(result.change == "create" && !result.dryRun && result.section.name == name)
		try #require(result.section.list.id == listID)
		try #require(sections[id] == nil && !outside.sections.contains { $0.id == id }, "the create gave an old section")
		try record(id)
		sections[id] = (name, listID)
		try requireObjects()
		return id
	}

	func add(_ title: String, _ target: [String]) throws -> ShownReminder {
		try ledger.requireSettledChanges()
		let before = contents
		try ledger.intend(kind: "reminder")
		let result = try reminderWrite(["add", title] + target, revalidating: requireObjects)
		let reminder = try #require(result.reminder)
		let id = try #require(reminder.id)
		try #require(result.change == "create" && !result.dryRun && reminder.title == title)
		try #require(lists[reminder.list.id] != nil && before[id] == nil && !outside.holds(reminder: id))
		try record(id)
		try ledger.accept("created", id: id, stopping: .live) {
			let after = try members()
			let parents = Set([reminder.parentID].compactMap(\.self))
			try OwnedReminders.require(after, follows: before, changing: parents, adding: [id])
			if target.contains(where: { $0.hasPrefix("--attach") }) {
				let made = try #require(after[id])
				let known = Set(before.values.flatMap { $0.attachments.compactMap(\.id) }).union(outsideAttachments)
				try AddedReminder.require(made, matches: ["add", title] + target, known: known)
			}
			contents = after
			try requireObjects()
		}
		return reminder
	}

	private func members() throws -> [String: ShownReminder] {
		let all = try lists.keys.sorted().flatMap { try shown($0) }
		return Dictionary(all.map { ($0.id ?? "", $0) }, uniquingKeysWith: { first, _ in first })
	}

	private func touched(
		_ ids: Set<String>,
		_ before: [String: ShownReminder],
		_ after: [String: ShownReminder]
	) -> Set<String> {
		let family = OwnedReminders.family(of: ids, in: before).union(OwnedReminders.family(of: ids, in: after))
		let parents = family.flatMap { [before[$0]?.parentID, after[$0]?.parentID].compactMap(\.self) }
		return family.union(parents)
	}

	private func absorb(changing: Set<String>) throws {
		let after = try members()
		try OwnedReminders.require(after, follows: contents, changing: changing)
		contents = after
	}

	func change(
		_ reminderIDs: [String],
		_ arguments: [String],
		alsoRevalidating: (() throws -> Void)? = nil
	) throws -> ToolRun {
		try #require(reminderIDs.allSatisfy(reminders.contains), "stopped: a reminder is not a reminder of this test")
		try #require(
			arguments.first != "attachments" && !arguments.contains { $0.hasPrefix("--attach") },
			"stopped: an attachment change needs its own proof"
		)
		try ledger.requireSettledChanges()
		let before = contents
		let command = arguments + ["--json"]
		let run = try TagWriteGuard.guarded(arguments, owned: smartLists, smartLists: readSmartLists) {
			try ledger.intend(kind: arguments.first)
			return try liveRun(command, revalidating: { [self] in
				try requireObjects()
				try alsoRevalidating?()
			})
		}
		let after = try members()
		if WriteGate.isMutation(command) && run.status == 0 {
			let targets = Set(reminderIDs)
			let reported = try? JSONDecoder().decode(ReminderResult.self, from: Data(run.output.utf8))
			let copies = arguments.first == "complete"
				? try OwnedReminders.completedCopies(
					in: after,
					since: before,
					of: targets,
					reported: Set(reported?.reminders?.compactMap(\.id) ?? [])
				)
				: []
			try OwnedReminders.require(after, follows: before, changing: touched(targets, before, after), adding: copies)
			for id in copies.sorted() {
				try ledger.intend(kind: "generated reminder")
				try record(id, "created")
			}
			if arguments.first == "tags" {
				try OwnedSmartLists.update(&smartLists, after: arguments, gate: .live) {
					try readSmartLists().filter { TestList.isTestName($0.name) }
				}
			}
		} else {
			try #require(run.status == 0 || run.status == 1 || run.status == 2, "stopped: the write ended in an unknown state")
			try OwnedReminders.require(after, follows: before)
		}
		contents = after
		try requireObjects()
		try ledger.settle(id: nil, WriteGate.isMutation(command) && run.status == 0 ? "done" : "nothing changed")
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
		return try mutate("move") {
			let before = contents
			let result = try reminderWrite(["move", reminderID] + target, revalidating: requireObjects)
			try #require(result.reminder?.id == reminderID && !result.dryRun)
			try absorb(changing: touched([reminderID], before, try members()))
			return result
		}
	}

	func editList(_ id: String, _ arguments: [String], name: String? = nil) throws -> WriteResult {
		let list = try #require(lists[id], "stopped: the list is not a list of this test")
		return try mutate("edit list") {
			let run = try liveRun(["lists", "edit", id, "--json"] + arguments, revalidating: requireObjects)
			try #require(run.status == 0, "\(run.errorOutput)")
			let result = try JSONDecoder().decode(EditedList.self, from: Data(run.output.utf8))
			try #require(result.list.id == id && !result.dryRun)
			lists[id] = (name ?? list.name, result.list.group?.id)
			try absorb(changing: Set(contents.filter { $0.value.list.id == id }.keys))
			return WriteResult(change: result.change, dryRun: result.dryRun, list: result.list, removedReminderCount: 0)
		}
	}

	func renameGroup(_ id: String, to name: String) throws -> GroupResult {
		try #require(groups[id] != nil, "stopped: the group is not a group of this test")
		return try mutate("edit group") {
			let result = try liveResult(
				["groups", "edit", id, "--name", name],
				as: GroupResult.self,
				revalidating: requireObjects
			)
			try #require(result.group.id == id && result.group.name == name && !result.dryRun)
			groups[id] = name
			return result
		}
	}

	func renameSection(_ id: String, to name: String) throws -> SectionResult {
		let section = try #require(sections[id], "stopped: the section is not a section of this test")
		return try mutate("edit section") {
			let result = try liveResult(
				["sections", "edit", id, "--name", name],
				as: SectionResult.self,
				revalidating: requireObjects
			)
			try #require(result.section.id == id && result.section.name == name && !result.dryRun)
			sections[id] = (name, section.listID)
			try absorb(changing: Set(contents.filter { $0.value.section?.id == id }.keys))
			return result
		}
	}

	func deleteReminders(_ ids: [String]) throws {
		try #require(ids.allSatisfy(reminders.contains), "stopped: a reminder is not a reminder of this test")
		try mutate("delete reminders") {
			let preview = try reminderWrite(["delete", "--dry-run"] + ids)
			let removing = Set(preview.reminders?.compactMap(\.id) ?? [])
			try #require(
				!removing.isEmpty && removing.allSatisfy(reminders.contains),
				"stopped: the delete would remove a reminder that this test does not know"
			)
			let before = contents
			let result = try reminderWrite(["delete"] + ids, revalidating: requireObjects)
			try #require(Set(result.reminders?.compactMap(\.id) ?? []) == removing)
			let after = try members()
			let parents = Set(removing.compactMap { before[$0]?.parentID }).subtracting(removing)
			try OwnedReminders.require(after, follows: before, changing: parents, removing: removing)
			contents = after
		}
		try requireOutsideUnchanged()
	}

	func deleteSection(_ id: String) throws -> SectionResult {
		try #require(sections[id] != nil, "stopped: the section is not a section of this test")
		let result = try mutate("delete section") {
			let result = try liveResult(
				["sections", "delete", id, "--yes"],
				as: SectionResult.self,
				revalidating: requireObjects
			)
			try #require(result.change == "delete" && !result.dryRun && result.section.id == id)
			sections[id] = nil
			try absorb(changing: Set(contents.filter { $0.value.section?.id == id }.keys))
			try ledger.settleCreation(of: id)
			return result
		}
		try requireOutsideUnchanged()
		return result
	}

	func deleteGroup(_ id: String) throws -> GroupResult {
		try #require(groups[id] != nil, "stopped: the group is not a group of this test")
		let result = try mutate("delete group") {
			let result = try liveResult(
				["groups", "delete", id, "--yes"],
				as: GroupResult.self,
				revalidating: requireObjects
			)
			try #require(result.change == "delete" && !result.dryRun && result.group.id == id)
			groups[id] = nil
			for (listID, list) in lists where list.groupID == id {
				lists[listID] = (list.name, nil)
			}
			try ledger.settleCreation(of: id)
			return result
		}
		try requireOutsideUnchanged()
		return result
	}

	private func deleteList(_ id: String) throws {
		try mutate("delete list") {
			let preview = try write(["lists", "delete", id, "--dry-run"])
			try #require(preview.list.id == id && preview.removedReminderCount == 0, "stopped: unknown contents")
			let result = try write(["lists", "delete", id, "--yes"], revalidating: requireObjects)
			try #require(result.change == "delete" && !result.dryRun && result.list.id == id)
			lists[id] = nil
			for (sectionID, section) in sections where section.listID == id {
				sections[sectionID] = nil
				try ledger.settleCreation(of: sectionID)
			}
			try ledger.settleCreation(of: id)
		}
		try requireOutsideUnchanged()
	}

	func dismantle() throws {
		try requireOwned()
		for id in templates.keys.sorted() {
			_ = try deleteTemplate(id)
		}
		for id in smartLists.keys.sorted() {
			_ = try deleteSmartList(id)
		}
		let tagged = contents.sorted { $0.key < $1.key }.map { (id: $0.key, tags: $0.value.tags) }
		for cleanup in TagWriteGuard.cleanupWrites(of: tagged) {
			_ = try changed([cleanup.id], cleanup.arguments)
		}
		if !contents.isEmpty {
			try deleteReminders(contents.values.filter { $0.parentID == nil }.compactMap(\.id).sorted())
		}
		for id in sections.keys.sorted() {
			_ = try deleteSection(id)
		}
		for id in lists.keys.sorted() where lists[id]?.groupID != nil {
			_ = try editList(id, ["--no-group"])
		}
		for id in groups.keys.sorted() {
			_ = try deleteGroup(id)
		}
		for id in lists.keys.sorted() {
			try deleteList(id)
		}
		try requireOwned()
		try requireOutsideUnchanged()
		isDismantled = true
	}

	func stopUnlessDismantled() throws {
		try WriteGate.live.finish(done: isDismantled, ledger)
	}
}

private struct EditedList: Decodable {
	let change: String
	let dryRun: Bool
	let list: WriteResult.List
}

func stopUnfinished(_ space: TestSpace) {
	do {
		try space.stopUnlessDismantled()
	} catch {
		Issue.record(error, "the record of the stopped test failed")
	}
}
