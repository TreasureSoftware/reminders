import Foundation

struct ReminderStore {
	enum Methods {
		static let accounts = PrivateMethod(className: "REMStore", name: "fetchAccountsWithError:", result: .object)
		static let defaultAccount = PrivateMethod(className: "REMStore", name: "fetchDefaultAccountWithError:", result: .object)
		static let lists = PrivateMethod(className: "REMStore", name: "fetchListsIncludingSpecialContainersInAccount:error:", result: .object)
		static let reminders = PrivateMethod(className: "REMStore", name: "fetchRemindersForEventKitBridgingWithListIDs:error:", result: .object)
		static let listStorage = PrivateMethod(className: "REMList", name: "storage", result: .object)
		static let listID = PrivateMethod(className: "REMListStorage", name: "objectID", result: .object)
		static let listName = PrivateMethod(className: "REMListStorage", name: "name", result: .object)
		static let listIsGroup = PrivateMethod(className: "REMListStorage", name: "isGroup", result: .boolean)
		static let listParentID = PrivateMethod(className: "REMListStorage", name: "parentListID", result: .object)
		static let sublistContext = PrivateMethod(className: "REMList", name: "sublistContext", result: .object)
		static let sublists = PrivateMethod(className: "REMListSublistContext", name: "fetchListsWithError:", result: .object)
		static let reminderStorage = PrivateMethod(className: "REMReminder", name: "storage", result: .object)
		static let reminderIsCompleted = PrivateMethod(className: "REMReminderStorage", name: "isCompleted", result: .boolean)
		static let uuid = PrivateMethod(className: "REMObjectID", name: "uuid", result: .object)
		static let saveRequest = PrivateMethod(className: "REMSaveRequest", name: "initWithStore:", result: .object)
		static let author = PrivateMethod(className: "REMSaveRequest", name: "setAuthor:", result: .nothing)
		static let accountChange = PrivateMethod(className: "REMSaveRequest", name: "updateAccount:", result: .object)
		static let listChange = PrivateMethod(className: "REMSaveRequest", name: "updateList:", result: .object)
		static let newList = PrivateMethod(className: "REMSaveRequest", name: "addListWithName:toAccountChangeItem:", result: .object)
		static let changeStorage = PrivateMethod(className: "REMListChangeItem", name: "storage", result: .object)
		static let removeList = PrivateMethod(className: "REMListChangeItem", name: "removeFromParent", result: .nothing)
		static let save = PrivateMethod(className: "REMSaveRequest", name: "saveSynchronouslyWithError:", result: .boolean)
		static let reminderID = PrivateMethod(className: "REMReminderStorage", name: "objectID", result: .object)
		static let reminderTitle = PrivateMethod(className: "REMReminderStorage", name: "titleAsString", result: .object)
		static let reminderListID = PrivateMethod(className: "REMReminderStorage", name: "listID", result: .object)
		static let reminderParentID = PrivateMethod(className: "REMReminderStorage", name: "parentReminderID", result: .object)
		static let reminderCreation = PrivateMethod(className: "REMReminderStorage", name: "creationDate", result: .object)
		static let reminderChange = PrivateMethod(className: "REMSaveRequest", name: "updateReminder:", result: .object)
		static let newReminder = PrivateMethod(className: "REMSaveRequest", name: "addReminderWithTitle:toListChangeItem:", result: .object)
		static let subtaskContext = PrivateMethod(className: "REMReminderChangeItem", name: "subtaskContext", result: .object)
		static let newSubtask = PrivateMethod(className: "REMSaveRequest", name: "addReminderWithTitle:toReminderSubtaskContextChangeItem:", result: .object)
		static let reminderChangeStorage = PrivateMethod(className: "REMReminderChangeItem", name: "storage", result: .object)
		static let removeReminder = PrivateMethod(className: "REMReminderChangeItem", name: "removeFromList", result: .nothing)
		static let groupContext = PrivateMethod(className: "REMAccountChangeItem", name: "groupContext", result: .object)
		static let newGroup = PrivateMethod(className: "REMSaveRequest", name: "addGroupWithName:toAccountGroupContextChangeItem:", result: .object)
		static let placeList = PrivateMethod(
			className: "REMAccountChangeItem",
			name: "insertMergeableOrderingNode:adjacentToMergeableOrderingNode:isAfter:withParentMergeableOrderingNode:",
			result: .nothing
		)
		static let setListName = PrivateMethod(className: "REMListStorage", name: "setName:", result: .nothing)
		static let smartLists = PrivateMethod(className: "REMListSublistContext", name: "fetchCustomSmartListsWithError:", result: .object)
		static let sections = PrivateMethod(className: "REMStore", name: "fetchListSectionsWithListObjectID:error:", result: .object)
		static let sectionStorage = PrivateMethod(className: "REMBaseSection", name: "storage", result: .object)
		static let sectionID = PrivateMethod(className: "REMBaseSectionStorage", name: "objectID", result: .object)
		static let sectionName = PrivateMethod(className: "REMBaseSectionStorage", name: "displayName", result: .object)
		static let sectionsView = PrivateMethod(className: "REMListSectionsDataView", name: "initWithStore:", result: .object)
		static let sectionOfReminder = PrivateMethod(
			className: "REMListSectionsDataView",
			name: "fetchListSectionWithReminderID:error:",
			result: .object
		)
		static let sectionsContext = PrivateMethod(className: "REMListChangeItem", name: "sectionsContextChangeItem", result: .object)
		static let newSection = PrivateMethod(
			className: "REMSaveRequest",
			name: "addListSectionWithDisplayName:toListSectionContextChangeItem:",
			result: .object
		)
		static let sectionChange = PrivateMethod(className: "REMSaveRequest", name: "updateListSection:", result: .object)
		static let sectionChangeStorage = PrivateMethod(className: "REMBaseSectionChangeItem", name: "storage", result: .object)
		static let setSectionName = PrivateMethod(className: "REMBaseSectionStorage", name: "setDisplayName:", result: .nothing)
		static let removeSection = PrivateMethod(className: "REMListSectionChangeItem", name: "removeFromList", result: .nothing)
		static let membership = PrivateMethod(
			className: "REMMembership",
			name: "initWithMemberIdentifier:groupIdentifier:isObsolete:modifiedOn:",
			result: .object
		)
		static let memberships = PrivateMethod(className: "REMMemberships", name: "initWithMembershipByMemberIdentifier:", result: .object)
		static let setMemberships = PrivateMethod(
			className: "REMListSectionContextChangeItem",
			name: "setUnsavedMembershipsOfRemindersInSections:",
			result: .nothing
		)
		static let placeReminder = PrivateMethod(
			className: "REMListChangeItem",
			name: "insertReminderChangeItem:adjacentToReminderChangeItem:isAfter:withParentReminderChangeItem:",
			result: .nothing
		)

		static let all = [
			accounts, defaultAccount, lists, reminders, listStorage, listID, listName, listIsGroup, listParentID, sublistContext,
			sublists, reminderStorage, reminderIsCompleted, uuid, saveRequest, author, accountChange, listChange, newList,
			changeStorage, removeList, save, reminderID, reminderTitle, reminderListID, reminderParentID, reminderCreation,
			reminderChange, newReminder, subtaskContext, newSubtask, reminderChangeStorage, removeReminder, groupContext,
			newGroup, placeList, setListName, smartLists, sections, sectionStorage, sectionID, sectionName, sectionsView,
			sectionOfReminder, sectionsContext, newSection, sectionChange, sectionChangeStorage, setSectionName,
			removeSection, membership, memberships, setMemberships, placeReminder,
		]
	}

	struct StoredList {
		let object: NSObject
		let account: NSObject
		let objectID: NSObject
		let id: UUID
		let name: String
		let isGroup: Bool
		let parentID: UUID?
	}

	struct StoredReminder {
		let object: NSObject
		let objectID: NSObject
		let reminder: Reminder
	}

	private static let frameworkPath = "/System/Library/PrivateFrameworks/ReminderKit.framework/ReminderKit"
	private static let internalFrameworkPath =
		"/System/Library/PrivateFrameworks/ReminderKitInternal.framework/ReminderKitInternal"
	private static let author = "io.decoding.reminders"

	let store: NSObject

	init() throws {
		guard Self.loadFramework(), let type = NSClassFromString("REMStore") as? NSObject.Type else {
			throw ReminderStoreError(detail: "this version of macOS does not have ReminderKit")
		}
		store = type.init()
	}

	static func unavailableCalls() -> [String] {
		_ = loadFramework()
		let calls = Methods.all + FieldMethods.all + AttachmentMethods.all + TagMethods.all + SmartListMethods.every
			+ TemplateMethods.every
		return calls.filter { !$0.isAvailable }.map(\.description)
	}

	func lists() throws -> [ReminderList] {
		let containers = try storedLists().map { list in
			ListContainer(
				id: list.id,
				name: list.name,
				isGroup: list.isGroup,
				parentID: list.parentID,
				incompleteCount: list.isGroup ? 0 : try incompleteCount(of: list)
			)
		}
		return try ReminderList.listing(of: containers)
	}

	func reminderCount(inListWithID id: UUID) throws -> Int {
		try reminders(in: storedList(withID: id)).count
	}

	func createList(named name: String, inGroupWithID groupID: UUID? = nil, from template: Template? = nil) throws -> UUID {
		let group = try groupID.map(storedList)
		guard group?.isGroup ?? true else {
			throw ReminderStoreError(detail: "the group is gone, so nothing was changed")
		}
		let source = try template.map(storedTemplate)
		let account = try group?.account ?? source?.account ?? Methods.defaultAccount.fetch(from: store)
		let request = try newSaveRequest()
		let accountChange = try Methods.accountChange.object(from: request, passing: account)
		let listChange: NSObject
		if let source {
			let object = try TemplateMethods.fetch.fetch(from: store, passing: source.objectID)
			listChange = try TemplateMethods.newList.object(from: request, passing: object, accountChange)
			try Methods.setListName.send(forwardedBy: listChange, passing: name as NSString)
		} else {
			listChange = try Methods.newList.object(from: request, passing: name as NSString, accountChange)
		}
		let changed = try storage(of: listChange, by: Methods.changeStorage)
		let id = try uuid(of: objectID(of: changed))
		if let group {
			let groupChange = try Methods.listChange.object(from: request, passing: group.object)
			try Methods.placeList.send(to: accountChange, placing: listChange, atEnd: true, under: groupChange)
		}
		try Methods.save.confirm(on: request)
		return id
	}

	func deleteList(withID id: UUID, named name: String) throws {
		let list = try storedList(withID: id)
		guard !list.isGroup, list.name == name else {
			throw ReminderStoreError(detail: "the list changed before the delete, so nothing was deleted")
		}
		let request = try newSaveRequest()
		try Methods.removeList.send(to: Methods.listChange.object(from: request, passing: list.object))
		try Methods.save.confirm(on: request)
	}

	func reminders() throws -> [Reminder] {
		try storedReminders().map(\.reminder)
	}

	func addReminder(
		titled title: String,
		fields: ReminderEdit = ReminderEdit(),
		toListWithID listID: UUID,
		sectionID: UUID? = nil
	) throws -> UUID {
		let list = try storedList(withID: listID)
		guard !list.isGroup else { throw ReminderStoreError(detail: "a group cannot take a reminder") }
		let request = try newSaveRequest()
		let listChange = try Methods.listChange.object(from: request, passing: list.object)
		let added = try Methods.newReminder.object(from: request, passing: title as NSString, listChange)
		let id = try newReminderID(of: added)
		try writeNew(fields, titled: title, on: added)
		if let sectionID {
			try assign(id, toSectionWithID: sectionID, of: list, on: listChange)
		}
		try Methods.save.confirm(on: request)
		return id
	}

	func addSubtask(titled title: String, fields: ReminderEdit = ReminderEdit(), toReminderWithID parentID: UUID) throws -> UUID {
		guard let parent = try storedReminders().first(where: { $0.reminder.id == parentID }) else {
			throw ReminderStoreError(detail: "the parent is gone, so nothing was changed")
		}
		let request = try newSaveRequest()
		let parentChange = try Methods.reminderChange.object(from: request, passing: parent.object)
		guard let context = try Methods.subtaskContext.object(from: parentChange) else {
			throw ReminderStoreError(detail: "\(Methods.subtaskContext.description) gave no result")
		}
		let added = try Methods.newSubtask.object(from: request, passing: title as NSString, context)
		let id = try newReminderID(of: added)
		try writeNew(fields, titled: title, on: added)
		try Methods.save.confirm(on: request)
		return id
	}

	func editReminder(_ current: Reminder, to wanted: Reminder) throws {
		try editReminders([(current, wanted)])
	}

	func editReminders(_ edits: [(current: Reminder, wanted: Reminder)]) throws {
		let all = try storedReminders()
		let request = try newSaveRequest()
		for (current, wanted) in edits {
			guard let stored = all.first(where: { $0.reminder.id == current.id }), stored.reminder == current else {
				throw ReminderStoreError(detail: "a reminder changed before the edit, so nothing was changed")
			}
			try write(
				wanted,
				replacing: current,
				object: stored.object,
				stored: storage(of: stored.object, by: Methods.reminderStorage),
				on: Methods.reminderChange.object(from: request, passing: stored.object)
			)
		}
		try Methods.save.confirm(on: request)
	}

	func setCompleted(_ completed: Bool, withIDs ids: [UUID]) throws {
		let stored = try storedReminders()
		let targets = ids.compactMap { id in stored.first { $0.reminder.id == id && $0.reminder.isCompleted != completed } }
		guard targets.count == ids.count else {
			throw ReminderStoreError(detail: "the reminders changed before the write, so nothing was changed")
		}
		let request = try newSaveRequest()
		for target in targets {
			let change = try Methods.reminderChange.object(from: request, passing: target.object)
			try FieldMethods.setCompleted.send(to: change, flag: completed)
		}
		try Methods.save.confirm(on: request)
	}

	private func writeNew(_ fields: ReminderEdit, titled title: String, on change: NSObject) throws {
		let blank = Reminder.draft(titled: title, in: UUID(), under: nil)
		try write(blank.applying(fields), replacing: blank, object: nil, stored: nil, on: change)
	}

	func deleteReminders(withIDs ids: [UUID]) throws {
		let stored = try storedReminders()
		let targets = ids.compactMap { id in stored.first { $0.reminder.id == id } }
		let chosen = Set(ids)
		let allFound = targets.count == ids.count
		let allSubtasksChosen = stored.allSatisfy { other in
			chosen.contains(other.reminder.id) || !(other.reminder.parentID.map(chosen.contains) ?? false)
		}
		guard allFound, allSubtasksChosen else {
			throw ReminderStoreError(detail: "the reminders changed before the delete, so nothing was deleted")
		}
		let request = try newSaveRequest()
		for target in targets.reversed() {
			try Methods.removeReminder.send(to: Methods.reminderChange.object(from: request, passing: target.object))
		}
		try Methods.save.confirm(on: request)
	}

	func storedReminders() throws -> [StoredReminder] {
		let listIDs = try storedLists().filter { !$0.isGroup }.map(\.objectID)
		return try objects(in: Methods.reminders.fetch(from: store, passing: listIDs as NSArray)).map(storedReminder)
	}

	private func storedReminder(from object: NSObject) throws -> StoredReminder {
		let stored = try storage(of: object, by: Methods.reminderStorage)
		guard let objectID = try Methods.reminderID.object(from: stored),
			let listID = try Methods.reminderListID.object(from: stored)
		else {
			throw ReminderStoreError(detail: "a reminder has no ID or no list")
		}
		var reminder = Reminder(
			id: try uuid(of: objectID),
			title: try Methods.reminderTitle.object(from: stored) as? String ?? "",
			listID: try uuid(of: listID),
			parentID: try Methods.reminderParentID.object(from: stored).map(uuid),
			isCompleted: try Methods.reminderIsCompleted.boolean(from: stored),
			created: try Methods.reminderCreation.object(from: stored) as? Date ?? .distantPast
		)
		try addFields(of: object, storedIn: stored, to: &reminder)
		return StoredReminder(object: object, objectID: objectID, reminder: reminder)
	}

	private func newReminderID(of added: NSObject) throws -> UUID {
		guard let objectID = try Methods.reminderID.object(from: storage(of: added, by: Methods.reminderChangeStorage)) else {
			throw ReminderStoreError(detail: "a new reminder has no ID")
		}
		return try uuid(of: objectID)
	}

	private static func loadFramework() -> Bool {
		_ = dlopen(internalFrameworkPath, RTLD_NOW)
		return dlopen(frameworkPath, RTLD_NOW) != nil
	}

	func newSaveRequest() throws -> NSObject {
		let request = try Methods.saveRequest.newInstance(passing: store)
		try Methods.author.send(to: request, passing: Self.author as NSString)
		return request
	}

	func storedLists() throws -> [StoredList] {
		guard let accounts = try Methods.accounts.fetch(from: store) as? [NSObject] else {
			throw ReminderStoreError(detail: "the accounts have an unknown form")
		}
		return try accounts.flatMap { account in
			try objects(in: Methods.lists.fetch(from: store, passing: account)).flatMap { list in
				try listAndSublists(from: list, in: account)
			}
		}
	}

	func storedList(withID id: UUID) throws -> StoredList {
		guard let list = try storedLists().first(where: { $0.id == id }) else {
			throw ReminderStoreError(detail: "the list is gone, so nothing was changed")
		}
		return list
	}

	private func listAndSublists(from reminderList: NSObject, in account: NSObject) throws -> [StoredList] {
		let top = try storedList(from: reminderList, in: account)
		guard top.isGroup else { return [top] }
		guard let context = try Methods.sublistContext.object(from: reminderList) else {
			throw ReminderStoreError(detail: "\(Methods.sublistContext.description) gave no result")
		}
		return try [top] + objects(in: Methods.sublists.fetch(from: context)).flatMap { list in
			try listAndSublists(from: list, in: account)
		}
	}

	private func storedList(from reminderList: NSObject, in account: NSObject) throws -> StoredList {
		let list = try storage(of: reminderList, by: Methods.listStorage)
		let objectID = try objectID(of: list)
		return StoredList(
			object: reminderList,
			account: account,
			objectID: objectID,
			id: try uuid(of: objectID),
			name: try Methods.listName.object(from: list) as? String ?? "",
			isGroup: try Methods.listIsGroup.boolean(from: list),
			parentID: try Methods.listParentID.object(from: list).map(uuid)
		)
	}

	func objectID(of listStorage: NSObject) throws -> NSObject {
		guard let objectID = try Methods.listID.object(from: listStorage) else {
			throw ReminderStoreError(detail: "a list has no ID")
		}
		return objectID
	}

	private func reminders(in list: StoredList) throws -> [NSObject] {
		try objects(in: Methods.reminders.fetch(from: store, passing: [list.objectID] as NSArray))
	}

	private func incompleteCount(of list: StoredList) throws -> Int {
		try reminders(in: list).count { reminder in
			try !Methods.reminderIsCompleted.boolean(from: storage(of: reminder, by: Methods.reminderStorage))
		}
	}

	func storage(of object: NSObject, by method: PrivateMethod) throws -> NSObject {
		guard let storage = try method.object(from: object) else {
			throw ReminderStoreError(detail: "\(method.description) gave no result")
		}
		return storage
	}

	func uuid(of objectID: NSObject) throws -> UUID {
		guard let uuid = try Methods.uuid.object(from: objectID) as? NSUUID else {
			throw ReminderStoreError(detail: "an ID has an unknown form")
		}
		return uuid as UUID
	}

	func objects(in collection: NSObject) throws -> [NSObject] {
		if let dictionary = collection as? NSDictionary, let values = dictionary.allValues as? [NSObject] {
			return values
		}
		if let set = collection as? NSSet, let values = set.allObjects as? [NSObject] {
			return values
		}
		guard let values = collection as? [NSObject] else {
			throw ReminderStoreError(detail: "a result has an unknown form")
		}
		return values
	}
}
