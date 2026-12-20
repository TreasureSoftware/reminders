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
			  reminders move 1A2B3C4D --section Dairy
			  reminders delete 1A2B3C4D --dry-run
			  reminders lists edit Groceries --group Home
			  reminders groups
			  reminders sections create Dairy --list Groceries
			  reminders selection
			""",
		subcommands: [
			Lists.self, Show.self, Add.self, Move.self, DeleteReminders.self, Groups.self, Sections.self, Selection.self,
		]
	)
}
