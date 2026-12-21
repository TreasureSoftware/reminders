import Foundation

private func openingURL(ofListWith id: UUID) -> String {
	"x-apple-reminderkit://REMCDList/\(id.uuidString)/contents"
}

struct ReminderGroup: Equatable {
	let id: UUID
	let name: String

	var url: String { openingURL(ofListWith: id) }
}

struct ListContainer {
	let id: UUID
	let name: String
	let isGroup: Bool
	let parentID: UUID?
	let incompleteCount: Int
}

struct ReminderList: Equatable {
	let id: UUID
	let name: String
	let group: ReminderGroup?
	let incompleteCount: Int

	var url: String { openingURL(ofListWith: id) }

	static func requireEveryList(_ identifiers: [String], in lists: [ReminderList]) throws {
		let expected = Set(identifiers.map { $0.uppercased() })
		let missing = expected.subtracting(lists.map(\.id.uuidString))
		guard missing.isEmpty else {
			throw ReminderStoreError(detail: "the result would omit \(missing.count) of \(expected.count) lists")
		}
	}

	static func listing(of containers: [ListContainer]) throws -> [ReminderList] {
		let unique = Dictionary(containers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values
		let groups = Dictionary(
			uniqueKeysWithValues: unique.filter(\.isGroup).map { ($0.id, ReminderGroup(id: $0.id, name: $0.name)) }
		)
		return try unique
			.filter { !$0.isGroup }
			.map { container in
				let group = try container.parentID.map { parentID in
					guard let group = groups[parentID] else {
						throw ReminderStoreError(detail: "a list is in a group that the result does not have")
					}
					return group
				}
				return ReminderList(
					id: container.id,
					name: container.name,
					group: group,
					incompleteCount: container.incompleteCount
				)
			}
			.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
	}
}
