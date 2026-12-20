import Foundation

struct CommandFailure: Error {
	let code: String
	let exitCode: Int32
	let message: String
	let hint: String

	private static let settingHint = "Allow reminders in System Settings > Privacy & Security > Reminders, then run the command again."

	private init(code: String, exitCode: Int32, message: String, hint: String) {
		self.code = code
		self.exitCode = exitCode
		self.message = message
		self.hint = hint
	}

	static func usage(_ message: String, hint: String) -> CommandFailure {
		CommandFailure(code: "usage", exitCode: 1, message: message, hint: hint)
	}

	init(_ error: any Error) {
		switch error {
		case RemindersAccessError.denied:
			code = "permission-denied"
			exitCode = 3
			message = "reminders does not have the Reminders permission with full access."
			hint = Self.settingHint
		case RemindersAccessError.unanswered:
			code = "permission-unanswered"
			exitCode = 3
			message = "The request for the Reminders permission got no answer in \(Int(RemindersAccess.answerDeadline)) seconds."
			hint = Self.settingHint
		default:
			code = "reminders-error"
			exitCode = 4
			let detail = (error as? ReminderStoreError)?.detail ?? (error as? RestartError)?.detail ?? error.localizedDescription
			message = "Reminders failed: \(detail)"
			hint = "Run the command again. If it fails again, open the Reminders app and check that it shows your lists."
		}
	}

	func report(asJSON: Bool) {
		let line = (asJSON ? try? json() : nil) ?? text()
		FileHandle.standardError.write(Data("\(line)\n".utf8))
	}

	func text() -> String {
		"Error: \(message)\nHint: \(hint)"
	}

	func json() throws -> String {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
		let fields = ["error": code, "message": message, "hint": hint]
		return String(decoding: try encoder.encode(fields), as: UTF8.self)
	}
}
