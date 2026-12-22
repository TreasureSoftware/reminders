import Foundation
import Testing

private func errorObject(_ run: ToolRun) throws -> [String: String] {
	try #require(try JSONSerialization.jsonObject(with: Data(run.errorOutput.utf8)) as? [String: String], "\(run.errorOutput)")
}

private func refused(_ arguments: [String]) throws -> ToolRun {
	let run = try BuiltTool.run(arguments)
	#expect(run.status == 1, "\(arguments)")
	#expect(run.output.isEmpty, "\(arguments)")
	#expect(run.errorOutput.hasPrefix("Error: "), "\(run.errorOutput)")
	#expect(run.errorOutput.contains("\nHint: "), "\(run.errorOutput)")
	return run
}

@Suite(.serialized)
struct CommandLineTests {
	@Test(arguments: [[], ["--help"], ["-h"], ["help"], ["lists", "--help"], ["help", "lists"], ["help", "help"]])
	func printsHelpOnStandardOutput(arguments: [String]) throws {
		let run = try BuiltTool.run(arguments)

		#expect(run.status == 0)
		#expect(run.output.contains("USAGE: reminders"))
		#expect(run.errorOutput.isEmpty)
	}

	@Test func theShortHelpHasExamples() throws {
		let run = try BuiltTool.run([])

		#expect(run.output.contains("reminders lists --json"))
	}

	@Test(arguments: [[], ["--help"], ["nope"], ["add", "Groceries", "Milk"]])
	func neverWaitsForInput(arguments: [String]) throws {
		let input = Pipe()
		defer { try? input.fileHandleForWriting.close() }

		let run = try BuiltTool.run(arguments, input: input, timeLimit: 5)

		#expect(run.reason == .exit)
	}

	@Test(arguments: [["list"], ["show-lists"], ["lsits"], ["help", "lsits"], ["list", "--json-please"]])
	func namesTheNearestCommand(arguments: [String]) throws {
		let run = try refused(arguments)

		#expect(run.errorOutput.contains("reminders lists"), "\(run.errorOutput)")
	}

	@Test func printsTheVersionOfTheProject() throws {
		let version = try #require(BuiltTool.projectVersion)

		let run = try BuiltTool.run(["--version"])

		#expect(run.status == 0, "\(run.errorOutput)")
		#expect(run.output == "\(version)\n")
		#expect(run.errorOutput.isEmpty)
	}

	@Test(arguments: [
		(["lists", "--jsn"], "--json"),
		(["lists", "--fromat", "json"], "--format"),
		(["--hepl"], "--help"),
		(["lists", "--hlep"], "--help"),
		(["--versoin"], "--version"),
	])
	func namesTheNearestOption(arguments: [String], option: String) throws {
		let run = try refused(arguments)

		#expect(run.errorOutput.contains("nearest option is \(option)"), "\(run.errorOutput)")
	}

	@Test(arguments: [["--json", "lists"], ["--format", "json", "lists"], ["--json"]])
	func saysThatAnOptionComesAfterTheCommand(arguments: [String]) throws {
		let run = try BuiltTool.run(arguments)

		#expect(run.status == 1)
		#expect(run.output.isEmpty)
		#expect(try #require(errorObject(run)["hint"]).contains("reminders lists \(arguments[0])"))
	}

	@Test func namesTheCommandThatHasTheNearestOptionWhenNoCommandIsGiven() throws {
		let run = try refused(["--jsn"])

		#expect(run.errorOutput.contains("nearest option is --json"), "\(run.errorOutput)")
		#expect(run.errorOutput.contains("Hint: reminders lists --json"), "\(run.errorOutput)")
	}

	@Test(arguments: [["help", "lists", "create"], ["lists", "create", "--help"]])
	func explainsHowToCreateAList(arguments: [String]) throws {
		let run = try BuiltTool.run(arguments)

		#expect(run.status == 0)
		#expect(run.output.contains("USAGE: reminders lists create"), "\(run.output)")
		#expect(run.output.contains("--dry-run"))
	}

	@Test(arguments: [["help", "lists", "delete"], ["lists", "delete", "--help"]])
	func explainsHowToDeleteAList(arguments: [String]) throws {
		let run = try BuiltTool.run(arguments)

		#expect(run.status == 0)
		#expect(run.output.contains("USAGE: reminders lists delete"), "\(run.output)")
		#expect(run.output.contains("--yes"))
		#expect(run.output.contains("--dry-run"))
	}

	@Test(arguments: [
		(["lists", "creat", "Groceries"], "reminders lists create"),
		(["lists", "delet", "Groceries", "--yes"], "reminders lists delete"),
		(["help", "lists", "creat"], "reminders lists create"),
	])
	func namesTheNearestListCommand(arguments: [String], nearest: String) throws {
		let run = try refused(arguments)

		#expect(run.errorOutput.contains("The nearest command is '\(nearest)'"), "\(run.errorOutput)")
	}

	@Test(arguments: [["lists", "create"], ["lists", "delete"], ["lists", "create", "one", "two"]])
	func refusesAListCommandWithTheWrongCountOfArguments(arguments: [String]) throws {
		let run = try refused(arguments)

		#expect(run.errorOutput.contains("reminders \(arguments[0]) \(arguments[1]) --help"), "\(run.errorOutput)")
	}

	@Test func showsHowToAddWhenAddHasTwoArguments() throws {
		let run = try refused(["add", "Groceries", "Buy milk"])

		#expect(run.errorOutput.contains("reminders add TITLE --list LIST"))
	}

	@Test func doesNotTreatAListOptionAsASecondArgumentOfAdd() throws {
		let run = try refused(["add", "Buy milk", "--list", "Groceries", "--nope"])

		#expect(run.errorOutput.contains("no option --nope"), "\(run.errorOutput)")
	}

	@Test(arguments: [
		(["help", "add"], ["--list", "--parent", "--dry-run"]),
		(["help", "show"], ["--completed", "--json"]),
		(["help", "delete"], ["--dry-run", "--json"]),
		(["help", "move"], ["--list", "--section", "--parent", "--dry-run"]),
		(["help", "add"], ["--section"]),
	])
	func explainsHowToUseAReminderCommand(arguments: [String], options: [String]) throws {
		let run = try BuiltTool.run(arguments)

		#expect(run.status == 0)
		#expect(run.output.contains("USAGE: reminders \(arguments[1])"), "\(run.output)")
		for option in options {
			#expect(run.output.contains(option), "\(option)")
		}
	}

	@Test(arguments: [
		(["help", "groups"], ["create", "edit", "delete"]),
		(["help", "sections"], ["--list", "create", "edit", "delete"]),
		(["help", "lists", "edit"], ["--name", "--group", "--no-group", "--dry-run"]),
		(["help", "lists", "create"], ["--group", "--dry-run"]),
		(["help", "groups", "delete"], ["--yes", "--dry-run"]),
		(["help", "sections", "delete"], ["--yes", "--dry-run"]),
	])
	func explainsHowToUseAGroupOrSectionCommand(arguments: [String], words: [String]) throws {
		let run = try BuiltTool.run(arguments)

		#expect(run.status == 0, "\(run.errorOutput)")
		#expect(run.output.contains("USAGE: reminders \(arguments.dropFirst().joined(separator: " "))"), "\(run.output)")
		for word in words {
			#expect(run.output.contains(word), "\(word)")
		}
	}

	@Test(arguments: [["add"], ["show"], ["delete"]])
	func refusesAReminderCommandWithNoArgument(arguments: [String]) throws {
		let run = try refused(arguments)

		#expect(run.errorOutput.contains("reminders \(arguments[0]) --help"), "\(run.errorOutput)")
	}

	@Test(arguments: [
		["complete", "Groceries", "0"],
		["complete", "123"],
		["uncomplete", "1"],
		["delete", "Groceries", "2"],
		["edit", "Groceries", "0", "--due", "today"],
		["move", "3", "--list", "Work"],
		["open", "Groceries", "4"],
		["show", "Groceries", "0"],
	])
	func saysThatAReminderNeedsItsIDNotItsNumber(arguments: [String]) throws {
		let run = try refused(arguments)

		#expect(run.errorOutput.contains("needs the ID of the reminder"), "\(run.errorOutput)")
		#expect(run.errorOutput.contains("reminders show LIST"), "\(run.errorOutput)")
	}

	@Test(arguments: [["complete", "12345678", "--nope"], ["edit", "1A2B3C4D", "--repeat-every", "2", "--nope"]])
	func doesNotTakeAnIDOrAnOptionValueForANumberInAList(arguments: [String]) throws {
		let run = try refused(arguments)

		#expect(!run.errorOutput.contains("needs the ID"), "\(run.errorOutput)")
	}

	@Test(arguments: [["lists", "--nope"], ["nope"], ["add", "Groceries", "Milk"], ["complete", "Groceries", "0"], ["lists", "extra"]])
	func writesAParseFailureAsTheSameJSONForEveryFlagForm(arguments: [String]) throws {
		let runs = try [["--json"], ["--format", "json"], ["--format=json"]].map { try BuiltTool.run(arguments + $0) }

		for run in runs {
			#expect(run.status == 1)
			#expect(run.output.isEmpty)
			#expect(try Set(errorObject(run).keys) == ["error", "message", "hint"])
			#expect(try errorObject(run)["error"] == "usage")
		}
		#expect(Set(runs.map(\.errorOutput)).count == 1, "\(runs.map(\.errorOutput))")
	}

	@Test(arguments: [["lists", "--format", "xml"], ["lists", "--format"]])
	func showsTheAcceptedFormatForAWrongOne(arguments: [String]) throws {
		let run = try refused(arguments)

		#expect(run.errorOutput.contains("--format json"), "\(run.errorOutput)")
	}

	@Test(arguments: [[], ["help", "lists"], ["list"], ["lists", "--jsn"], ["nope", "--json"]])
	func printsTheSameBytesOnEachRunWithNoColorCodes(arguments: [String]) throws {
		let first = try BuiltTool.run(arguments)
		let second = try BuiltTool.run(arguments)

		#expect(first.status == second.status)
		#expect(first.output == second.output)
		#expect(first.errorOutput == second.errorOutput)
		#expect(!(first.output + first.errorOutput).contains("\u{1B}"))
	}
}
