import ArgumentParser
import Foundation
import Testing

private let trip = Template(id: UUID(uuidString: "EEEEEEEE-1111-4111-8111-111111111111")!, name: "Trip")
private let chores = Template(id: UUID(uuidString: "EEEEEEEE-2222-4111-8111-111111111111")!, name: "Chores")
private let secondTrip = Template(id: UUID(uuidString: "FFFFFFFF-3333-4111-8111-111111111111")!, name: "Trip")
private let source = UUID(uuidString: "AAAAAAAA-1111-4111-8111-111111111111")!

private func parsed(_ output: String) throws -> NSObject {
	try #require(try JSONSerialization.jsonObject(with: Data(output.utf8)) as? NSObject)
}

struct TemplateReferenceTests {
	@Test(arguments: [
		"Trip", "EEEEEEEE-1111-4111-8111-111111111111", "eeeeeeee-1111",
	])
	func findsATemplateByEachReference(reference: String) throws {
		#expect(try Template.resolve(reference, in: [chores, trip]) == trip)
	}

	@Test(arguments: ["trip", "EEEEEEE", "Missing", "x-apple-reminderkit://REMCDTemplate/EEEEEEEE-1111-4111-8111-111111111111"])
	func saysThatNoTemplateMatches(reference: String) {
		#expect(throws: TemplateReferenceError.notFound(reference)) {
			try Template.resolve(reference, in: [chores, trip])
		}
	}

	@Test func namesEachMatchOfANameThatTwoTemplatesHave() {
		let error = TemplateReferenceError.ambiguous("Trip", [trip, secondTrip])

		#expect(throws: error) { try Template.resolve("Trip", in: [trip, chores, secondTrip]) }
		let failure = CommandFailure(error)
		#expect(failure.code == "ambiguous" && failure.exitCode == 1)
		#expect(failure.message.contains(trip.id.uuidString) && failure.message.contains(secondTrip.id.uuidString))
		#expect(failure.hint.contains("reminders templates"))
	}

	@Test func saysHowToSeeTheTemplatesWhenNoneMatches() {
		let failure = CommandFailure(TemplateReferenceError.notFound("Missing"))

		#expect(failure.code == "not-found" && failure.exitCode == 1)
		#expect(failure.message == "No template matches 'Missing'.")
		#expect(failure.hint.contains("reminders templates"))
	}

	@Test func ordersTemplatesByNameThenIDWithEachOnce() {
		#expect(Template.listing(of: [secondTrip, trip, chores, trip]) == [chores, trip, secondTrip])
	}
}

struct TemplateOutputTests {
	@Test func printsEachTemplateWithItsID() throws {
		#expect(TemplateOutput.text([chores, trip]) == "Chores\t\(chores.id.uuidString)\nTrip\t\(trip.id.uuidString)")
		#expect(try parsed(TemplateOutput.json([trip])) == [["id": trip.id.uuidString, "name": "Trip"]] as NSArray)
		#expect(try TemplateOutput.json([]) == "[]")
	}

	@Test func printsAPlannedCreateWithNoIDAndItsSourceList() throws {
		let change = TemplateChange(kind: .create, dryRun: true, id: nil, name: "Trip", listID: source)

		#expect(TemplateOutput.text(change) == "would create\tTrip\t-\t\(source.uuidString)")
		#expect(
			try parsed(TemplateOutput.json(change)) == [
				"change": "create", "dryRun": true, "listID": source.uuidString,
				"template": ["id": NSNull(), "name": "Trip"] as NSDictionary,
			] as NSDictionary
		)
	}

	@Test func printsADeletedTemplate() throws {
		let change = TemplateChange(kind: .delete, dryRun: false, id: trip.id, name: "Trip")

		#expect(TemplateOutput.text(change) == "deleted\tTrip\t\(trip.id.uuidString)\t-")
		#expect(
			try parsed(TemplateOutput.json(change)) == [
				"change": "delete", "dryRun": false, "listID": NSNull(),
				"template": ["id": trip.id.uuidString, "name": "Trip"] as NSDictionary,
			] as NSDictionary
		)
	}

	@Test func namesTheTemplateOfAPlannedList() throws {
		let change = ListChange(
			kind: .create, dryRun: true, name: "Paris", list: nil, removedReminderCount: 0, template: trip
		)

		#expect(ListOutput.text(change) == "would create\tParis\t-\t0\t-\t-\t\(trip.id.uuidString)")
		let row = try #require(try parsed(ListOutput.json(change)) as? NSDictionary)
		#expect(row["template"] as? NSDictionary == ["id": trip.id.uuidString, "name": "Trip"])
	}

	@Test func leavesTheTemplateOutOfAListChangeThatUsesNone() throws {
		let change = ListChange(kind: .create, dryRun: true, name: "Paris", list: nil, removedReminderCount: 0)

		let row = try #require(try parsed(ListOutput.json(change)) as? NSDictionary)
		#expect(row["template"] == nil)
	}

	@Test func asksForYesBeforeItDeletesATemplate() {
		let failure = CommandFailure.confirmationRequired(deleting: trip, asJSON: true)

		#expect(failure.exitCode == 2 && failure.code == "confirmation-required")
		#expect(failure.message.contains("'Trip'") && failure.message.contains("stay"))
		#expect(failure.hint.contains("reminders templates delete \(trip.id.uuidString) --yes --json"))
		#expect(failure.hint.contains("--dry-run --json"))
	}
}

struct TemplateCommandTests {
	@Test(arguments: [
		["templates"], ["templates", "--json"], ["templates", "create", "Trip", "--from", "Packing"],
		["templates", "create", "Trip", "--from", "Packing", "--dry-run", "--format", "json"],
		["templates", "delete", "Trip"], ["templates", "delete", "Trip", "--yes"], ["templates", "delete", "Trip", "--dry-run"],
		["lists", "create", "Paris", "--template", "Trip"],
		["lists", "create", "Paris", "--template", "Trip", "--group", "Home", "--dry-run"],
	])
	func takesEachTemplateCommand(arguments: [String]) throws {
		_ = try Reminders.parseAsRoot(arguments)
	}

	@Test(arguments: [
		["templates", "create", "Trip"], ["templates", "create", "--from", "Packing"],
		["templates", "create", " ", "--from", "Packing"], ["templates", "create", "Trip", "--from", " "],
		["templates", "delete"], ["lists", "create", "Paris", "--template", " "], ["lists", "create", "Paris", "--template"],
	])
	func refusesATemplateCommandThatLacksAValue(arguments: [String]) {
		#expect(throws: (any Error).self) { try Reminders.parseAsRoot(arguments) }
	}

	@Test(arguments: [
		(["help", "templates"], ["create", "delete"]), (["help", "templates", "create"], ["--from", "--dry-run", "--json"]),
		(["help", "templates", "delete"], ["--yes", "--dry-run"]), (["help", "lists", "create"], ["--template", "--group"]),
	])
	func explainsEachTemplateCommand(arguments: [String], words: [String]) {
		let help = Reminders.helpMessage(for: arguments.dropFirst().first == "lists" ? Lists.Create.self : templateHelp(arguments))

		for word in words {
			#expect(help.contains(word), "\(word)")
		}
	}

	@Test func showsTheTemplateCommandsInTheShortHelp() {
		let help = Reminders.helpMessage()

		#expect(help.contains("reminders templates create"))
		#expect(help.contains("reminders lists create Paris --template Trip"))
	}

	@Test(arguments: [
		(["template"], "reminders templates"), (["templates", "creat", "x"], "reminders templates create"),
		(["templates", "delet", "x"], "reminders templates delete"),
	])
	func namesTheNearestTemplateCommand(arguments: [String], nearest: String) {
		let failure = UsageFailure.failure(for: ValidationError("unknown"), in: CommandWords(arguments))

		#expect(failure.hint.contains(nearest))
	}

	private func templateHelp(_ arguments: [String]) -> ParsableCommand.Type {
		switch arguments.last {
		case "create": Templates.Create.self
		case "delete": Templates.Delete.self
		default: Templates.self
		}
	}
}
