import ArgumentParser
import Foundation

struct Reminders: ParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "reminders",
		abstract: "Read Apple Reminders.",
		discussion: """
			Examples:
			  reminders lists
			  reminders lists --json
			""",
		subcommands: [Lists.self]
	)
}

struct Lists: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print each list with its group and its count of incomplete reminders."
	)

	@Flag(help: "Print JSON.")
	var json = false

	func run() throws {
		do {
			try RemindersAccess.requireFullAccess()
			let lists = try ReminderStore().lists()
			try ReminderList.requireEveryList(RemindersAccess.listIdentifiers(), in: lists)
			let output = json ? try ListOutput.json(lists) : ListOutput.text(lists)
			if !output.isEmpty {
				print(output)
			}
		} catch {
			let failure = CommandFailure(error)
			printError(json ? try failure.json() : failure.text())
			throw ExitCode(failure.exitCode)
		}
	}
}

func printError(_ text: String) {
	FileHandle.standardError.write(Data("\(text)\n".utf8))
}
