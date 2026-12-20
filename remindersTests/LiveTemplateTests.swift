import Foundation
import Testing

private let sourceName = "reminders test"
private let copyName = "reminders test second"
private let groupName = "reminders test group"
private let sectionName = "reminders test section"
private let templateName = "reminders test template"

private func refusal(_ arguments: [String], in space: TestSpace, exit: Int32 = 1, code: String) throws {
	let run = try space.runWithoutChange(arguments + ["--json"]) { $0.refuses(exit, code: code) }
	#expect(run.status == exit)
	#expect(run.output.isEmpty)
	#expect(try errorObject(of: run)["error"] == code)
}

private func added(_ space: TestSpace, _ title: String, _ arguments: [String]) throws -> String {
	try #require(try space.add("reminders test \(title)", arguments).id)
}

private func ids(of list: ShownList) -> Set<String> {
	Set(list.reminders.compactMap(\.id) + list.sections.map(\.id))
}

extension LiveListsTests {
	@Test func aTemplateKeepsSectionsRemindersAndSubtasksAndItsDeleteKeepsTheListAndTheCopy() throws {
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let source = try space.createList(sourceName)
		let section = try space.createSection(sectionName, in: source)
		let parent = try added(space, "parent", ["--list", source, "--section", section, "--priority", "high"])
		_ = try added(space, "child", ["--parent", parent, "--notes", "reminders test note"])
		let loose = try added(space, "loose", ["--list", source, "--flagged", "--due", "2030-01-02"])
		let done = try added(space, "done", ["--list", source])
		_ = try space.changed([done], ["complete", done])
		let snapshot = try shownList(source)

		let planned = try liveResult(
			["templates", "create", templateName, "--from", source, "--dry-run"],
			as: TemplateResult.self
		)
		#expect(planned.change == "create" && planned.dryRun && planned.template.id == nil && planned.listID == source)
		#expect(try readTemplates().allSatisfy { $0.name != templateName })

		let template = try space.createTemplate(templateName, from: source)
		let again = try space.resultWithoutChange(
			["templates", "create", templateName, "--from", source],
			as: TemplateResult.self
		)
		#expect(again.change == "none" && again.template.id == template)
		#expect(try readTemplates().filter { $0.name == templateName }.map(\.id) == [template])
		#expect(try shownList(source) == snapshot)

		_ = try space.changed([loose], ["edit", loose, "--notes", "reminders test later edit"])
		let edited = try shownList(source)

		for reference in [templateName, template, String(template.prefix(8))] {
			let preview = try liveResult(["lists", "create", copyName, "--template", reference, "--dry-run"], as: WriteResult.self)
			#expect(preview.change == "create" && preview.dryRun && preview.list.id == nil)
		}
		#expect(try readLists().allSatisfy { $0.name != copyName })

		let copy = try space.createList(copyName, from: template)
		let made = try shownList(copy)
		#expect(try TemplateShape(made) == TemplateShape(snapshot))
		#expect(made.reminders.count == 3)
		#expect(ids(of: made).isDisjoint(with: ids(of: snapshot)))
		#expect(try shownList(source) == edited)

		let copiedLoose = try #require(made.reminders.first { $0.title == "reminders test loose" }?.id)
		_ = try space.changed([copiedLoose], ["edit", copiedLoose, "--notes", "reminders test copy edit"])
		#expect(try shownList(source) == edited)
		let changedCopy = try shownList(copy)

		try refusal(["templates", "delete", template], in: space, exit: 2, code: "confirmation-required")
		let preview = try liveResult(["templates", "delete", templateName, "--dry-run"], as: TemplateResult.self)
		#expect(preview.change == "delete" && preview.dryRun && preview.template.id == template)
		#expect(try readTemplates().contains(ShownTemplate(id: template, name: templateName)))

		_ = try space.deleteTemplate(template)
		#expect(try readTemplates().allSatisfy { $0.id != template })
		#expect(try shownList(source) == edited)
		#expect(try shownList(copy) == changedCopy)
		try refusal(["templates", "delete", template, "--yes", "--dry-run"], in: space, code: "not-found")
		try refusal(
			["lists", "create", "reminders test missing", "--template", template, "--dry-run"],
			in: space,
			code: "not-found"
		)
		#expect(try readLists().allSatisfy { $0.name != "reminders test missing" })

		try space.dismantle()
	}

	@Test func aListFromATemplateGoesIntoTheNamedGroup() throws {
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let source = try space.createList(sourceName)
		let section = try space.createSection(sectionName, in: source)
		_ = try added(space, "member", ["--list", source, "--section", section])
		let snapshot = try shownList(source)
		let group = try space.createGroup(groupName)
		let template = try space.createTemplate(templateName, from: source)

		let copy = try space.createList(copyName, from: template, in: group)
		#expect(try TemplateShape(shownList(copy)) == TemplateShape(snapshot))
		#expect(try readLists().first { $0.id == copy }?.group?.id == group)
		let again = try space.resultWithoutChange(["lists", "create", copyName, "--template", template], as: WriteResult.self)
		#expect(again.change == "none" && again.list.id == copy)

		try space.dismantle()
	}
}
