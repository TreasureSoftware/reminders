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
			  reminders add "Pay rent" --due 2026-12-24 --repeat monthly
			  reminders edit 1A2B3C4D --priority high --no-due
			  reminders complete 1A2B3C4D
			  reminders move 1A2B3C4D --section Dairy
			  reminders delete 1A2B3C4D --dry-run
			  reminders lists edit Groceries --group Home
			  reminders groups
			  reminders sections create Dairy --list Groceries
			  reminders show --tag errand
			  reminders edit 1A2B3C4D --add-tag errand
			  reminders tags rename errand chores --dry-run
			  reminders show today
			  reminders show --flagged --due tomorrow
			  reminders smart-lists create Errands --tag errand
			  reminders smart-lists delete Errands --dry-run
			  reminders templates create Trip --from Packing
			  reminders lists create Paris --template Trip
			  reminders templates delete Trip --dry-run
			  reminders edit 1A2B3C4D --attach receipt.png
			  reminders attachments save 5E6F7A8B --to Receipts
			  reminders attachments delete 5E6F7A8B --dry-run
			  reminders selection
			  reminders open Groceries
			  reminders open 1A2B3C4D --details
			  reminders open --search milk --print
			  reminders export --list Groceries
			  reminders skill show

			'reminders skill show' prints the guide: each command, option, JSON field, exit code and URL form.
			""",
		version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
		subcommands: [
			Lists.self, Show.self, Add.self, Edit.self, Complete.self, Uncomplete.self, Move.self, DeleteReminders.self,
			Groups.self, Sections.self, Tags.self, SmartLists.self, Templates.self, Attachments.self, Selection.self,
			Open.self, Export.self, Skill.self,
		]
	)
}
