import Foundation

struct ReminderStore {
	private enum Methods {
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

		static let all = [
			accounts, defaultAccount, lists, reminders, listStorage, listID, listName, listIsGroup, listParentID, sublistContext,
			sublists, reminderStorage, reminderIsCompleted, uuid, saveRequest, author, accountChange, listChange, newList,
			changeStorage, removeList, save,
		]
	}

	private struct StoredList {
		let object: NSObject
		let objectID: NSObject
		let id: UUID
		let name: String
		let isGroup: Bool
		let parentID: UUID?
	}

	private static let frameworkPath = "/System/Library/PrivateFrameworks/ReminderKit.framework/ReminderKit"
	private static let author = "io.decoding.reminders"

	private let store: NSObject

	init() throws {
		guard Self.loadFramework(), let type = NSClassFromString("REMStore") as? NSObject.Type else {
			throw ReminderStoreError(detail: "this version of macOS does not have ReminderKit")
		}
		store = type.init()
	}

	static func unavailableCalls() -> [String] {
		_ = loadFramework()
		return Methods.all.filter { !$0.isAvailable }.map(\.description)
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

	func createList(named name: String) throws -> UUID {
		let account = try Methods.defaultAccount.fetch(from: store)
		let request = try newSaveRequest()
		let accountChange = try Methods.accountChange.object(from: request, passing: account)
		let listChange = try Methods.newList.object(from: request, passing: name as NSString, accountChange)
		let changed = try storage(of: listChange, by: Methods.changeStorage)
		let id = try uuid(of: objectID(of: changed))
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

	private static func loadFramework() -> Bool {
		dlopen(frameworkPath, RTLD_NOW) != nil
	}

	private func newSaveRequest() throws -> NSObject {
		let request = try Methods.saveRequest.newInstance(passing: store)
		try Methods.author.send(to: request, passing: Self.author as NSString)
		return request
	}

	private func storedLists() throws -> [StoredList] {
		guard let accounts = try Methods.accounts.fetch(from: store) as? [NSObject] else {
			throw ReminderStoreError(detail: "the accounts have an unknown form")
		}
		return try accounts.flatMap { account in
			try objects(in: Methods.lists.fetch(from: store, passing: account)).flatMap(listAndSublists)
		}
	}

	private func storedList(withID id: UUID) throws -> StoredList {
		guard let list = try storedLists().first(where: { $0.id == id }) else {
			throw ReminderStoreError(detail: "the list is gone, so nothing was changed")
		}
		return list
	}

	private func listAndSublists(from reminderList: NSObject) throws -> [StoredList] {
		let top = try storedList(from: reminderList)
		guard top.isGroup else { return [top] }
		guard let context = try Methods.sublistContext.object(from: reminderList) else {
			throw ReminderStoreError(detail: "\(Methods.sublistContext.description) gave no result")
		}
		return try [top] + objects(in: Methods.sublists.fetch(from: context)).flatMap(listAndSublists)
	}

	private func storedList(from reminderList: NSObject) throws -> StoredList {
		let list = try storage(of: reminderList, by: Methods.listStorage)
		let objectID = try objectID(of: list)
		return StoredList(
			object: reminderList,
			objectID: objectID,
			id: try uuid(of: objectID),
			name: try Methods.listName.object(from: list) as? String ?? "",
			isGroup: try Methods.listIsGroup.boolean(from: list),
			parentID: try Methods.listParentID.object(from: list).map(uuid)
		)
	}

	private func objectID(of listStorage: NSObject) throws -> NSObject {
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

	private func storage(of object: NSObject, by method: PrivateMethod) throws -> NSObject {
		guard let storage = try method.object(from: object) else {
			throw ReminderStoreError(detail: "\(method.description) gave no result")
		}
		return storage
	}

	private func uuid(of objectID: NSObject) throws -> UUID {
		guard let uuid = try Methods.uuid.object(from: objectID) as? NSUUID else {
			throw ReminderStoreError(detail: "an ID has an unknown form")
		}
		return uuid as UUID
	}

	private func objects(in collection: NSObject) throws -> [NSObject] {
		if let dictionary = collection as? NSDictionary, let values = dictionary.allValues as? [NSObject] {
			return values
		}
		guard let values = collection as? [NSObject] else {
			throw ReminderStoreError(detail: "a result has an unknown form")
		}
		return values
	}
}
