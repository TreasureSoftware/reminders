import ArgumentParser
import Foundation

struct Reminders: ParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "reminders",
		abstract: "Read and change Apple Reminders.",
		discussion: """
			Examples:
			  reminders lists
			  reminders lists --json
			  reminders lists create Groceries
			  reminders lists delete Groceries --dry-run
			  reminders show Groceries --completed
			  reminders add "Buy milk" --list Groceries
			  reminders delete 1A2B3C4D --dry-run
			""",
		subcommands: [Lists.self, Show.self, Add.self, DeleteReminders.self]
	)
}
