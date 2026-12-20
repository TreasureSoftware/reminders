import ArgumentParser
import Foundation
import Testing

private let work = ReminderList(
	id: UUID(uuidString: "AAAAAAAA-1111-4111-8111-111111111111")!,
	name: "Work",
	group: nil,
	incompleteCount: 1
)

private let camel = Tag(id: UUID(uuidString: "BBBBBBBB-1111-4111-8111-111111111111")!, name: "ProbeCamel")
private let errand = Tag(id: UUID(uuidString: "CCCCCCCC-1111-4111-8111-111111111111")!, name: "errand")
private let labels = [camel, errand]

private func reminder(tags: [String], number: Int = 1, created: TimeInterval = 10) -> Reminder {
	var reminder = Reminder(
		id: UUID(uuidString: "1111111\(number)-1111-4111-8111-111111111111")!,
		title: "Plan",
		listID: work.id,
		parentID: nil,
		isCompleted: false,
		created: Date(timeIntervalSince1970: created)
	)
	reminder.tags = tags
	return reminder
}

private func edit(adding: [String] = [], removing: [String] = []) -> ReminderEdit {
	var edit = ReminderEdit()
	edit.addedTags = adding
	edit.removedTags = removing
	return edit
}

struct TagTests {
	@Test func matchesNamesWithNoRegardToCapitalLetters() {
		#expect(Tag.canonical("ProbeCamel") == Tag.canonical("PROBECAMEL"))
		#expect(Tag.canonical("Árvíz") == Tag.canonical("ÁRVÍZ"))
		#expect(Tag.canonical("errand") != Tag.canonical("errands"))
	}

	@Test(arguments: [
		("work", "work"), ("#Work", "Work"), ("Árvíz-2026_a", "Árvíz-2026_a"),
		("x-apple-reminderkit://tagged/contents?labels=%C3%81rv%C3%ADz", "Árvíz"),
	])
	func readsATagNameFromAWordOrItsURL(input: String, name: String) {
		#expect(Tag.name(in: input) == name)
	}

	@Test(arguments: [
		"", "#", "two words", "a,b", "a#b", "##a", "x-apple-reminderkit://tagged/contents?labels=a,b",
		"x-apple-reminderkit://tagged/contents?labels=", "https://example.com/a",
	])
	func refusesATextThatIsNotOneTagName(input: String) {
		#expect(Tag.name(in: input) == nil)
	}

	@Test func givesTheURLThatOpensTheTag() {
		#expect(errand.url == "x-apple-reminderkit://tagged/contents?labels=errand")
		#expect(Tag(id: nil, name: "Árvíz&co").url == "x-apple-reminderkit://tagged/contents?labels=%C3%81rv%C3%ADz%26co")
		#expect(Tag.name(in: Tag(id: nil, name: "Árvíz&co").url) == "Árvíz&co")
	}

	@Test func ordersTagsWithNoRegardToCapitalLetters() {
		let tags = ["b", "A", "c"].map { Tag(id: nil, name: $0) }

		#expect(Tag.listing(of: tags).map(\.name) == ["A", "b", "c"])
	}

	@Test(arguments: [
		"ProbeCamel", "probecamel", "#PROBECAMEL", "BBBBBBBB", "bbbbbbbb-1111-4111-8111-111111111111",
		"x-apple-reminderkit://tagged/contents?labels=probeCAMEL",
	])
	func findsATagByItsNameIDOrURL(reference: String) throws {
		#expect(try Tag.resolve(reference, in: labels) == camel)
	}

	@Test func saysThatNoTagMatches() {
		#expect(throws: TagReferenceError.notFound("nothing")) {
			try Tag.resolve("nothing", in: labels)
		}
	}

	@Test func writesTheSpellingThatExists() {
		#expect(Tag.spelling(of: "PROBECAMEL", in: labels) == "ProbeCamel")
		#expect(Tag.spelling(of: "#Errand", in: labels) == "errand")
		#expect(Tag.spelling(of: "NewOne", in: labels) == "NewOne")
		#expect(edit(adding: ["probecamel", "NewOne", "newone"], removing: ["#ERRAND"]).spellingTags(as: labels, on: [])
			== edit(adding: ["ProbeCamel", "NewOne"], removing: ["errand"]))
	}

	@Test func reusesASpellingBeforeTheTagNamesShowIt() throws {
		let carrier = reminder(tags: ["ProbeCamel"])
		let requested = edit(adding: ["PROBECAMEL"]).spellingTags(as: [], on: [carrier])

		#expect(requested == edit(adding: ["ProbeCamel"]))
		#expect(try reminder(tags: [], number: 2).applying(requested).tags == ["ProbeCamel"])
		#expect(Tag.known([], on: [carrier]) == [Tag(id: nil, name: "ProbeCamel")])
	}

	@Test func takesTheSpellingOfTheRemindersWhileTheTagNameIsOld() {
		let old = Tag(id: camel.id, name: "probecamel")
		let carriers = [reminder(tags: ["PROBECAMEL"]), reminder(tags: ["PROBECAMEL"], number: 2)]

		#expect(Tag.known([old], on: carriers) == [Tag(id: camel.id, name: "PROBECAMEL")])
		#expect(edit(adding: ["ProbeCamel"]).spellingTags(as: [old], on: carriers) == edit(adding: ["PROBECAMEL"]))
	}

	@Test func choosesOneSpellingWhenRemindersDiffer() {
		let older = reminder(tags: ["ProbeCamel"], number: 2, created: 10)
		let newer = reminder(tags: ["probecamel"], number: 1, created: 20)

		#expect(Tag.known([], on: [newer, older]).map(\.name) == ["ProbeCamel"])
		#expect(Tag.known([Tag(id: nil, name: "probecamel")], on: [newer, older]).map(\.name) == ["probecamel"])
	}

	@Test func keepsATagNameThatNoReminderHas() {
		#expect(Tag.known(labels, on: [reminder(tags: [])]) == Tag.listing(of: labels))
	}

	@Test func takesTheNewSpellingWhenARenameChangesOnlyCapitalLetters() {
		#expect(Tag.spelling(renaming: camel, to: "probecamel", in: labels) == "probecamel")
		#expect(Tag.spelling(renaming: camel, to: "ERRAND", in: labels) == "errand")
		#expect(Tag.spelling(renaming: camel, to: "Fresh", in: labels) == "Fresh")
	}

	@Test func addsAndRemovesTagsWithOneSpellingForEach() throws {
		let tagged = reminder(tags: ["errand", "ProbeCamel"])

		#expect(try tagged.applying(edit(adding: ["ERRAND"])).tags == ["errand", "ProbeCamel"])
		#expect(try tagged.applying(edit(adding: ["Alpha"])).tags == ["Alpha", "errand", "ProbeCamel"])
		#expect(try tagged.applying(edit(removing: ["probecamel", "absent"])).tags == ["errand"])
		#expect(try reminder(tags: []).applying(edit(adding: ["b", "a", "B"])).tags == ["a", "b"])
		#expect(try tagged.applying(ReminderEdit()) == tagged)
	}

	@Test func countsTheTagsAsFields() {
		#expect(!reminder(tags: ["a"]).hasTheFields(of: reminder(tags: ["A"])))
		#expect(reminder(tags: ["a"]).hasTheFields(of: reminder(tags: ["a"])))
	}

	@Test func matchesAReminderThatHasEachNamedTag() {
		let tagged = reminder(tags: ["errand", "ProbeCamel"])

		#expect(tagged.carries(["ERRAND"]))
		#expect(tagged.carries(["errand", "probecamel"]))
		#expect(!tagged.carries(["errand", "other"]))
		#expect(tagged.carries([]))
	}

	@Test func renamesAndRemovesOneTagAndKeepsTheOthers() {
		let tagged = reminder(tags: ["errand", "ProbeCamel"])

		#expect(tagged.replacingTag("PROBECAMEL", with: "Alpha").tags == ["Alpha", "errand"])
		#expect(tagged.replacingTag("probecamel", with: "probecamel").tags == ["errand", "probecamel"])
		#expect(tagged.replacingTag("probecamel", with: "Errand").tags == ["errand"])
		#expect(tagged.replacingTag("errand", with: nil).tags == ["ProbeCamel"])
		#expect(tagged.replacingTag("absent", with: "Alpha") == tagged)
	}
}

struct TagCommandTests {
	@Test func readsTheTagOptionsOfAddEditAndShow() throws {
		#expect(try Add.parse(["Ship", "--tag", "#a", "--tag", "B"]).tagEdit() == edit(adding: ["a", "B"]))
		#expect(
			try Edit.parse(["12345678", "--add-tag", "a", "--remove-tag", "#b"]).edit() == edit(adding: ["a"], removing: ["b"])
		)
		#expect(try Show.parse(["--tag", "a", "--tag", "b"]).tags == ["a", "b"])
		#expect(try Show.parse(["Work", "--tag", "a", "--completed"]).reference == "Work")
	}

	@Test(arguments: [
		["add", "Ship", "--tag", "two words"], ["add", "Ship", "--tag", ""], ["edit", "12345678", "--add-tag", "a,b"],
		["edit", "12345678", "--add-tag", "a", "--remove-tag", "A"], ["edit", "12345678", "--tag", "a"],
		["show"], ["show", "--completed"], ["show", "--tag", "a b"], ["tags", "rename", "a"], ["tags", "rename", "a", "b c"],
		["tags", "delete"],
	])
	func refusesATagCommandThatCannotBeMade(arguments: [String]) {
		#expect(throws: (any Error).self) {
			try Reminders.parseAsRoot(arguments)
		}
	}

	@Test(arguments: [
		["tags"], ["tags", "--json"], ["tags", "rename", "a", "b", "--dry-run"], ["tags", "delete", "a", "--yes"],
	])
	func readsEachTagCommand(arguments: [String]) throws {
		#expect(throws: Never.self) {
			_ = try Reminders.parseAsRoot(arguments)
		}
	}

	@Test func asksForYesBeforeATagDelete() {
		let failure = CommandFailure.confirmationRequired(deleting: errand, reminderCount: 2, asJSON: true)

		#expect(failure.exitCode == 2)
		#expect(failure.message.contains("2 reminders"))
		#expect(failure.hint.contains("reminders tags delete errand --yes --json"), "\(failure.hint)")
		#expect(failure.hint.contains("reminders tags delete errand --dry-run --json"), "\(failure.hint)")
	}

	@Test func saysHowToSeeEachTagWhenNoneMatches() {
		let failure = CommandFailure(TagReferenceError.notFound("nothing"))

		#expect(failure.exitCode == 1)
		#expect(failure.code == "not-found")
		#expect(failure.hint.contains("reminders tags"))
	}
}

struct TagOutputTests {
	@Test func writesEachTagWithItsIDAndURL() throws {
		#expect(TagOutput.text([errand]) == "errand\t\(errand.id!.uuidString)\t\(errand.url)")
		#expect(
			try TagOutput.json([errand, Tag(id: nil, name: "x")])
				== #"[{"id":"\#(errand.id!.uuidString)","name":"errand","url":"\#(errand.url)"},"#
				+ #"{"id":null,"name":"x","url":"x-apple-reminderkit://tagged/contents?labels=x"}]"#
		)
		#expect(try TagOutput.json([]) == "[]")
	}

	@Test func writesARenameAndADelete() throws {
		let renamed = TagChange(kind: .rename, dryRun: false, tag: errand, oldName: "chore", changedReminderCount: 2)
		let deleted = TagChange(kind: .delete, dryRun: true, tag: errand, changedReminderCount: 1)

		#expect(TagOutput.text(renamed) == "renamed\tchore\terrand\t2\t\(errand.url)")
		#expect(TagOutput.text(deleted) == "would delete\terrand\t1\t\(errand.url)")
		#expect(TagOutput.text(TagChange(kind: .none, dryRun: false, tag: errand, changedReminderCount: 0)).hasPrefix("unchanged\t"))
		#expect(
			try TagOutput.json(renamed)
				== #"{"change":"rename","changedReminderCount":2,"dryRun":false,"oldName":"chore","#
				+ #""tag":{"id":"\#(errand.id!.uuidString)","name":"errand","url":"\#(errand.url)"}}"#
		)
		#expect(try TagOutput.json(deleted).contains(#""oldName":null"#))
	}

	@Test func writesTheTagsOfAReminder() throws {
		let tagged = reminder(tags: ["errand", "ProbeCamel"])
		let output = ReminderOutput(lists: [work], reminders: [tagged])

		#expect(try output.json(tagged).contains(#""tags":["errand","ProbeCamel"]"#))
		#expect(try output.detail(tagged).contains("\ntags\terrand, ProbeCamel\n"))
		#expect(try output.detail(reminder(tags: [])).contains("\ntags\t-\n"))
	}

	@Test(arguments: [
		("add", ["--tag"]), ("edit", ["--add-tag", "--remove-tag"]), ("show", ["--tag", "--completed"]),
		("tags", ["rename", "delete"]),
	])
	func explainsEachTagCommandAndOption(command: String, words: [String]) throws {
		let run = try BuiltTool.run(["help", command])

		#expect(run.status == 0)
		for word in words {
			#expect(run.output.contains(word), "\(word)")
		}
	}
}
