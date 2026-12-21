import AppKit
import ArgumentParser

struct Open: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Open an object, a built-in list or a search in Reminders.",
		discussion: """
			Use the ID or URL of a reminder. Use the name, ID or URL of a list, group, section, smart list or tag. \
			#NAME is always a tag. The built-in lists are today, scheduled, flagged, all, completed and assigned. \
			For a section, Reminders opens the list of the section. Other x-apple-reminderkit URLs open as given.
			"""
	)

	@Argument(help: "The object, the built-in list or the URL to open.") var reference: String?
	@Flag(help: "Open the details of the reminder.") var details = false
	@Option(parsing: .unconditional, help: "Open the search results for this text.") var search: String?
	@Flag(name: .customLong("print"), help: "Print the URL and open nothing.") var printOnly = false
	@OptionGroup var output: OutputOptions

	func validate() throws {
		guard (reference == nil) != (search == nil) else {
			throw ValidationError("open needs one object, built-in list or URL, or --search TEXT.")
		}
		guard search?.isEmpty != true else {
			throw ValidationError("--search needs some text.")
		}
		guard !details || search == nil else {
			throw ValidationError("--details needs a reminder, not --search.")
		}
	}

	func run() throws {
		try output.reporting {
			let url = try search.map(OpenTarget.searchURL) ?? url(of: reference ?? "")
			if !printOnly {
				guard let address = URL(string: url), NSWorkspace.shared.open(address) else {
					throw CommandFailure(
						code: "reminders-error",
						exitCode: 4,
						message: "macOS could not open the URL '\(ListOutput.singleLine(url))'.",
						hint: "Make sure that the URL is correct and that the Reminders app is on this Mac."
					)
				}
			}
			print(output.wantsJSON ? try ListOutput.encoded(["url": url]) : url)
		}
	}

	private func url(of reference: String) throws -> String {
		if details {
			return try Reminder.resolve(reference, in: connect().reminders()).url + "/details"
		}
		if OpenTarget.opensAsGiven(reference) {
			return reference
		}
		let store = try connect()
		let reminders = try store.reminders()
		return try OpenTarget.url(
			of: reference,
			lists: Lists.read(from: store),
			groups: store.groups().map(\.group),
			sections: store.sections(),
			smartLists: store.smartLists(),
			tags: Tag.known(store.tags(), on: reminders),
			reminders: reminders
		)
	}
}
