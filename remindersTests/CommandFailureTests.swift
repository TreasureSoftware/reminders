import Foundation
import Testing

struct CommandFailureTests {
	@Test(arguments: [RemindersAccessError.denied, .unanswered])
	func aMissingPermissionNamesThePermissionAndItsSetting(error: RemindersAccessError) {
		let failure = CommandFailure(error)

		#expect(failure.exitCode == 3)
		#expect(failure.message.contains("Reminders permission"))
		#expect(failure.hint.contains("System Settings > Privacy & Security > Reminders"))
	}

	@Test func anUnansweredRequestSaysHowLongTheToolWaited() {
		#expect(CommandFailure(RemindersAccessError.unanswered).message.contains("60 seconds"))
	}

	@Test func aFailureOfRemindersHasExitCodeFour() {
		let failure = CommandFailure(ReminderStoreError(detail: "the connection closed"))

		#expect(failure.exitCode == 4)
		#expect(failure.message.contains("the connection closed"))
	}

	@Test func theJSONFormIsOneObjectWithFixedFields() throws {
		let text = try CommandFailure(RemindersAccessError.denied).json()
		let object = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: String])

		#expect(Set(object.keys) == ["error", "message", "hint"])
		#expect(object["error"] == "permission-denied")
	}
}
