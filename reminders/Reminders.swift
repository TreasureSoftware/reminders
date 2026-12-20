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
			""",
		subcommands: [Lists.self]
	)
}
