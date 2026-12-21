import Foundation

extension ReminderStore {
	private static var noSectionCode: Int { -3009 }

	func groups() throws -> [ListGroup] {
		let lists = try lists()
		let groups = try storedLists().filter(\.isGroup).map { ReminderGroup(id: $0.id, name: $0.name) }
		return Dictionary(groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values
			.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
			.map { group in ListGroup(group: group, lists: lists.filter { $0.group?.id == group.id }) }
	}

	func createGroup(named name: String) throws -> UUID {
		let account = try Methods.defaultAccount.fetch(from: store)
		let request = try newSaveRequest()
		let accountChange = try Methods.accountChange.object(from: request, passing: account)
		let context = try storage(of: accountChange, by: Methods.groupContext)
		let added = try Methods.newGroup.object(from: request, passing: name as NSString, context)
		let id = try uuid(of: objectID(of: storage(of: added, by: Methods.changeStorage)))
		try Methods.save.confirm(on: request)
		return id
	}

	func renameContainer(withID id: UUID, from name: String, to newName: String) throws {
		let container = try storedList(withID: id)
		guard container.name == name else {
			throw ReminderStoreError(detail: "the name changed before the edit, so nothing was changed")
		}
		let request = try newSaveRequest()
		let change = try Methods.listChange.object(from: request, passing: container.object)
		try Methods.setListName.send(forwardedBy: change, passing: newName as NSString)
		try Methods.save.confirm(on: request)
	}

	func requireMove(ofListsWithIDs ids: [UUID], toGroupWithID groupID: UUID?) throws {
		_ = try plannedMove(ofListsWithIDs: ids, toGroupWithID: groupID)
	}

	private func plannedMove(
		ofListsWithIDs ids: [UUID],
		toGroupWithID groupID: UUID?
	) throws -> (lists: [StoredList], group: StoredList?) {
		let containers = try storedLists()
		let lists = ids.compactMap { id in containers.first { $0.id == id && !$0.isGroup } }
		let group = containers.first { $0.id == groupID && $0.isGroup }
		guard lists.count == ids.count, group?.id == groupID else {
			throw ReminderStoreError(detail: "the lists changed before the move, so the lists were not moved")
		}
		guard lists.allSatisfy({ group == nil || group?.account === $0.account }) else {
			throw ReminderStoreError(detail: "a list cannot go into a group of another account")
		}
		return (lists, group)
	}

	func moveLists(withIDs ids: [UUID], toGroupWithID groupID: UUID?) throws {
		let (lists, group) = try plannedMove(ofListsWithIDs: ids, toGroupWithID: groupID)
		let request = try newSaveRequest()
		for list in lists {
			let accountChange = try Methods.accountChange.object(from: request, passing: list.account)
			let listChange = try Methods.listChange.object(from: request, passing: list.object)
			let groupChange = try group.map { try Methods.listChange.object(from: request, passing: $0.object) }
			try Methods.placeList.send(to: accountChange, placing: listChange, atEnd: true, under: groupChange)
		}
		try Methods.save.confirm(on: request)
	}

	func deleteGroup(withID id: UUID, named name: String) throws {
		let containers = try storedLists()
		guard let group = containers.first(where: { $0.id == id }), group.isGroup, group.name == name,
			!containers.contains(where: { $0.parentID == id })
		else {
			throw ReminderStoreError(detail: "the group changed before the delete, so it was not deleted")
		}
		try requireNoSmartList(inGroupWithID: id)
		let request = try newSaveRequest()
		try Methods.removeList.send(to: Methods.listChange.object(from: request, passing: group.object))
		try Methods.save.confirm(on: request)
	}

	func requireNoSmartList(inGroupWithID id: UUID) throws {
		let group = try storedList(withID: id)
		let context = try storage(of: group.object, by: Methods.sublistContext)
		guard try objects(in: Methods.smartLists.fetch(from: context)).isEmpty else {
			throw ReminderStoreError(detail: "the group holds a smart list, so move the smart list out in Reminders first")
		}
	}

	func sections() throws -> [ReminderSection] {
		try storedLists().filter { !$0.isGroup }
			.flatMap(storedSections)
			.map(\.section)
	}

	func sectionIDs(of shown: [Reminder], in sections: [ReminderSection]) throws -> [UUID: UUID] {
		let listsWithSections = Set(sections.map(\.listID))
		let wanted = shown.filter { listsWithSections.contains($0.listID) }
		guard !wanted.isEmpty else { return [:] }
		let asked = Set(wanted.map { $0.parentID ?? $0.id })
		let stored = try storedReminders()
		let view = try Methods.sectionsView.newInstance(passing: store)
		var own: [UUID: UUID] = [:]
		for item in stored where asked.contains(item.reminder.id) {
			guard let section = try Methods.sectionOfReminder.optionalFetch(
				from: view,
				passing: item.objectID,
				absentCode: Self.noSectionCode
			) else {
				continue
			}
			own[item.reminder.id] = try uuid(of: sectionObjectID(in: storage(of: section, by: Methods.sectionStorage)))
		}
		let inherited = ListSectionLayout.sectionIDs(inheritedBy: stored.map(\.reminder), from: own)
		let ids = Set(wanted.map(\.id))
		return inherited.filter { ids.contains($0.key) }
	}

	func createSection(named name: String, inListWithID listID: UUID) throws -> UUID {
		let list = try storedList(withID: listID)
		guard !list.isGroup else { throw ReminderStoreError(detail: "a group cannot take a section") }
		let request = try newSaveRequest()
		let context = try sectionsContext(of: Methods.listChange.object(from: request, passing: list.object))
		let added = try Methods.newSection.object(from: request, passing: name as NSString, context)
		let id = try uuid(of: sectionObjectID(in: storage(of: added, by: Methods.sectionChangeStorage)))
		try Methods.save.confirm(on: request)
		return id
	}

	func renameSection(_ section: ReminderSection, to newName: String) throws {
		let request = try newSaveRequest()
		let change = try change(of: section, in: request)
		try Methods.setSectionName.send(forwardedBy: change, passing: newName as NSString)
		try Methods.save.confirm(on: request)
	}

	func deleteSection(_ section: ReminderSection) throws {
		let request = try newSaveRequest()
		try Methods.removeSection.send(to: change(of: section, in: request))
		try Methods.save.confirm(on: request)
	}

	func moveReminder(
		withID id: UUID,
		subtaskIDs: [UUID],
		toListWithID listID: UUID,
		parentID: UUID?,
		sectionID: UUID?
	) throws {
		let stored = try storedReminders()
		let subtasks = stored.filter { $0.reminder.parentID == id }
		guard let moved = stored.first(where: { $0.reminder.id == id }),
			Set(subtasks.map(\.reminder.id)) == Set(subtaskIDs)
		else {
			throw ReminderStoreError(detail: "the reminder changed before the move, so nothing was changed")
		}
		let containers = try storedLists()
		let changesList = moved.reminder.listID != listID
		guard let list = containers.first(where: { $0.id == listID }), !list.isGroup,
			let source = containers.first(where: { $0.id == moved.reminder.listID })
		else {
			throw ReminderStoreError(detail: "the list is gone, so nothing was changed")
		}
		guard source.account === list.account else {
			throw ReminderStoreError(detail: "a reminder cannot go to a list of another account")
		}
		let request = try newSaveRequest()
		let listChange = try Methods.listChange.object(from: request, passing: list.object)
		let reminderChange = try Methods.reminderChange.object(from: request, passing: moved.object)
		if changesList || moved.reminder.parentID != parentID {
			let parentChange = try parentID.map { parentID in
				guard let parent = stored.first(where: { $0.reminder.id == parentID && $0.reminder.listID == listID }) else {
					throw ReminderStoreError(detail: "the parent is gone, so nothing was changed")
				}
				return try Methods.reminderChange.object(from: request, passing: parent.object)
			}
			try Methods.placeReminder.send(to: listChange, placing: reminderChange, atEnd: parentID == nil, under: parentChange)
		}
		if changesList {
			for subtask in subtasks {
				let change = try Methods.reminderChange.object(from: request, passing: subtask.object)
				try Methods.placeReminder.send(to: listChange, placing: change, atEnd: false, under: reminderChange)
			}
		}
		if try sectionID != nil || parentID == nil && !storedSections(of: list).isEmpty {
			try assign(id, toSectionWithID: sectionID, of: list, on: listChange)
		}
		try Methods.save.confirm(on: request)
	}

	func assign(_ reminderID: UUID, toSectionWithID sectionID: UUID?, of list: StoredList, on listChange: NSObject) throws {
		if let sectionID, try !storedSections(of: list).contains(where: { $0.section.id == sectionID }) {
			throw ReminderStoreError(detail: "the section is gone, so nothing was changed")
		}
		let membership = try Methods.membership.newInstance(
			member: reminderID as NSUUID,
			group: sectionID.map { $0 as NSUUID },
			modified: Date() as NSDate
		)
		let memberships = try Methods.memberships.newInstance(passing: [reminderID as NSUUID: membership] as NSDictionary)
		try Methods.setMemberships.send(to: sectionsContext(of: listChange), passing: memberships)
	}

	private func sectionsContext(of listChange: NSObject) throws -> NSObject {
		try storage(of: listChange, by: Methods.sectionsContext)
	}

	private func sectionObjectID(in sectionStorage: NSObject) throws -> NSObject {
		guard let objectID = try Methods.sectionID.object(from: sectionStorage) else {
			throw ReminderStoreError(detail: "a section has no ID")
		}
		return objectID
	}

	private func storedSections(of list: StoredList) throws -> [(object: NSObject, section: ReminderSection)] {
		try objects(in: Methods.sections.fetch(from: store, passing: list.objectID)).map { object in
			let stored = try storage(of: object, by: Methods.sectionStorage)
			let section = ReminderSection(
				id: try uuid(of: sectionObjectID(in: stored)),
				name: try Methods.sectionName.object(from: stored) as? String ?? "",
				listID: list.id
			)
			return (object, section)
		}
	}

	private func change(of section: ReminderSection, in request: NSObject) throws -> NSObject {
		let list = try storedList(withID: section.listID)
		guard let stored = try storedSections(of: list).first(where: { $0.section == section }) else {
			throw ReminderStoreError(detail: "the section changed, so nothing was changed")
		}
		return try Methods.sectionChange.object(from: request, passing: stored.object)
	}
}
