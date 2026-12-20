import EventKit
import Foundation

enum RemindersAccessError: Error, Equatable {
	case denied
	case unanswered
}

enum RemindersAccess {
	static let answerDeadline: TimeInterval = 60

	private final class Answer: @unchecked Sendable {
		let arrived = DispatchSemaphore(value: 0)
		var granted = false
	}

	static func requireFullAccess() throws {
		let store = EKEventStore()
		try require(status: EKEventStore.authorizationStatus(for: .reminder), deadline: answerDeadline) { answer in
			store.requestFullAccessToReminders { granted, _ in answer(granted) }
		}
	}

	static func listIdentifiers() -> [String] {
		EKEventStore().calendars(for: .reminder).map(\.calendarIdentifier)
	}

	static func defaultListIdentifier() -> String? {
		EKEventStore().defaultCalendarForNewReminders()?.calendarIdentifier
	}

	static func require(
		status: EKAuthorizationStatus,
		deadline: TimeInterval,
		request: (@escaping @Sendable (Bool) -> Void) -> Void
	) throws(RemindersAccessError) {
		switch status {
		case .fullAccess:
			return
		case .notDetermined:
			let answer = Answer()
			request { granted in
				answer.granted = granted
				answer.arrived.signal()
			}
			guard answer.arrived.wait(timeout: .now() + deadline) == .success else { throw .unanswered }
			guard answer.granted else { throw .denied }
		default:
			throw .denied
		}
	}
}
