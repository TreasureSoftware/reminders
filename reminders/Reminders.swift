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

	@OptionGroup var output: OutputOptions

	func run() throws {
		do {
			try RemindersAccess.requireFullAccess()
			let lists = try ReminderStore().lists()
			try ReminderList.requireEveryList(RemindersAccess.listIdentifiers(), in: lists)
			let text = output.wantsJSON ? try ListOutput.json(lists) : ListOutput.text(lists)
			if !text.isEmpty {
				print(text)
			}
		} catch {
			let failure = CommandFailure(error)
			failure.report(asJSON: output.wantsJSON)
			throw ExitCode(failure.exitCode)
		}
	}
}
