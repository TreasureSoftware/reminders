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

	static func listing(of containers: [ListContainer]) -> [ReminderList] {
		let groups = Dictionary(
			containers.filter(\.isGroup).map { ($0.id, ReminderGroup(id: $0.id, name: $0.name)) },
			uniquingKeysWith: { first, _ in first }
		)
		return containers
			.filter { !$0.isGroup }
			.map { container in
				ReminderList(
					id: container.id,
					name: container.name,
					group: container.parentID.flatMap { groups[$0] },
					incompleteCount: container.incompleteCount
				)
			}
			.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
	}
}
