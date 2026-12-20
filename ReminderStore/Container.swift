import Foundation

struct ListGroup: Equatable {
	let group: ReminderGroup
	let lists: [ReminderList]
}

struct ReminderSection: Equatable {
	let id: UUID
	let name: String
	let listID: UUID

	var url: String { "x-apple-reminderkit://REMCDListSection/\(id.uuidString)" }
}

enum ContainerReferenceError: Error, Equatable {
	case groupNotFound(String)
	case ambiguousGroup(String, [ReminderGroup])
	case sectionNotFound(String)
	case ambiguousSection(String, [ReminderSection])
}

enum ListPlacementError: Error, Equatable {
	case inAnotherGroup(ReminderList, ReminderGroup)
}

extension ReminderGroup {
	static func matches(of reference: String, in groups: [ReminderGroup]) -> [ReminderGroup] {
		let parsed = ObjectReference(reference, urlKind: "REMCDList")
		if parsed.isURL {
			let id = parsed.id(inURLEndingWith: "/contents")
			return groups.filter { $0.id == id }
		}
		return groups.filter { $0.name == reference || parsed.isPrefix(of: $0.id) }
	}

	static func resolve(_ reference: String, in groups: [ReminderGroup]) throws -> ReminderGroup {
		let matches = matches(of: reference, in: groups)
		guard let match = matches.first else { throw ContainerReferenceError.groupNotFound(reference) }
		guard matches.count == 1 else { throw ContainerReferenceError.ambiguousGroup(reference, matches) }
		return match
	}
}

extension ReminderSection {
	static func matches(of reference: String, in sections: [ReminderSection]) -> [ReminderSection] {
		let parsed = ObjectReference(reference, urlKind: "REMCDListSection")
		if parsed.isURL {
			let id = parsed.id(inURLEndingWith: "/contents")
			return sections.filter { $0.id == id }
		}
		return sections.filter { $0.name == reference || parsed.isPrefix(of: $0.id) }
	}

	static func resolve(_ reference: String, in sections: [ReminderSection]) throws -> ReminderSection {
		let matches = matches(of: reference, in: sections)
		guard let match = matches.first else { throw ContainerReferenceError.sectionNotFound(reference) }
		guard matches.count == 1 else { throw ContainerReferenceError.ambiguousSection(reference, matches) }
		return match
	}

	static func resolve(
		_ reference: String,
		in list: ReminderList?,
		sections: [ReminderSection],
		lists: [ReminderList]
	) throws -> ReminderSection {
		guard let list else { return try resolve(reference, in: sections) }
		let scoped = sections.filter { $0.listID == list.id }
		if matches(of: reference, in: scoped).isEmpty {
			let elsewhere = matches(of: reference, in: sections)
			if let other = lists.first(where: { $0.id == elsewhere.first?.listID }) {
				throw ReminderPlacementError.sectionInAnotherList(other)
			}
		}
		return try resolve(reference, in: scoped)
	}
}
