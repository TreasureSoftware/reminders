import Foundation

enum ListReferenceError: Error, Equatable {
	case notFound(String)
	case ambiguous(String, [ReminderList])
}

struct UnconfirmedChange: Error, Equatable {
	let detail: String
}

extension ReminderList {
	static func resolve(_ reference: String, in lists: [ReminderList]) throws -> ReminderList {
		let matches = matches(of: reference, in: lists)
		guard let match = matches.first else { throw ListReferenceError.notFound(reference) }
		guard matches.count == 1 else { throw ListReferenceError.ambiguous(reference, matches) }
		return match
	}

	static func matches(of reference: String, in lists: [ReminderList]) -> [ReminderList] {
		let parsed = ObjectReference(reference, urlKind: "REMCDList")
		if parsed.isURL {
			let id = parsed.id(inURLEndingWith: "/contents")
			return lists.filter { $0.id == id }
		}
		return lists.filter { $0.name == reference || parsed.isPrefix(of: $0.id) }
	}
}
