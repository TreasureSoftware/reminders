import Foundation

enum ListReferenceError: Error, Equatable {
	case notFound(String)
	case ambiguous(String, [ReminderList])
}

struct UnconfirmedChange: Error, Equatable {
	let detail: String
}

extension ReminderList {
	private static let urlStart = "x-apple-reminderkit://remcdlist/"
	private static let shortestPrefix = 8

	static func resolve(_ reference: String, in lists: [ReminderList]) throws -> ReminderList {
		let matches = matches(of: reference, in: lists)
		guard let match = matches.first else { throw ListReferenceError.notFound(reference) }
		guard matches.count == 1 else { throw ListReferenceError.ambiguous(reference, matches) }
		return match
	}

	private static func matches(of reference: String, in lists: [ReminderList]) -> [ReminderList] {
		if reference.lowercased().hasPrefix(urlStart) {
			var path = reference.dropFirst(urlStart.count)
			if path.lowercased().hasSuffix("/contents") {
				path = path.dropLast("/contents".count)
			}
			let id = UUID(uuidString: String(path))
			return lists.filter { $0.id == id }
		}
		let prefix = reference.uppercased()
		return lists.filter { list in
			list.name == reference || (prefix.count >= shortestPrefix && list.id.uuidString.hasPrefix(prefix))
		}
	}
}
