import EventKit
import Foundation
import Testing

@Suite(.serialized)
struct RemindersAccessTests {
	@Test func fullAccessGoesOnWithoutAsking() throws {
		var asked = false

		try RemindersAccess.require(status: .fullAccess, deadline: 1) { _ in asked = true }

		#expect(!asked)
	}

	@Test(arguments: [EKAuthorizationStatus.denied, .restricted, .writeOnly])
	func aStoredRefusalFailsAtOnceWithoutAsking(status: EKAuthorizationStatus) {
		var asked = false

		#expect(throws: RemindersAccessError.denied) {
			try RemindersAccess.require(status: status, deadline: 60) { _ in asked = true }
		}
		#expect(!asked)
	}

	@Test func anAllowedRequestGoesOn() throws {
		try RemindersAccess.require(status: .notDetermined, deadline: 1) { answer in
			DispatchQueue.global().async { answer(true) }
		}
	}

	@Test func aRefusedRequestIsDenied() {
		#expect(throws: RemindersAccessError.denied) {
			try RemindersAccess.require(status: .notDetermined, deadline: 1) { answer in
				DispatchQueue.global().async { answer(false) }
			}
		}
	}

	@Test func aRequestWithNoAnswerEndsAtTheDeadline() {
		let started = Date()

		#expect(throws: RemindersAccessError.unanswered) {
			try RemindersAccess.require(status: .notDetermined, deadline: 0.3) { _ in }
		}
		let waited = Date().timeIntervalSince(started)
		#expect(waited >= 0.3)
		#expect(waited < 2)
	}

	@Test func theOwnerHasSixtySecondsToAnswer() {
		#expect(RemindersAccess.answerDeadline == 60)
	}
}
