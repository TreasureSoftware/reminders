import Foundation

struct ReminderStore {
	private enum Methods {
		static let accounts = PrivateMethod(className: "REMStore", name: "fetchAccountsWithError:", result: .object)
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

		static let all = [accounts, lists, reminders, listStorage, listID, listName, listIsGroup, listParentID, sublistContext, sublists, reminderStorage, reminderIsCompleted, uuid]
	}

	private static let frameworkPath = "/System/Library/PrivateFrameworks/ReminderKit.framework/ReminderKit"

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
		guard let accounts = try Methods.accounts.fetch(from: store) as? [NSObject] else {
			throw ReminderStoreError(detail: "the accounts have an unknown form")
		}
		let containers = try accounts.flatMap { account in
			try objects(in: Methods.lists.fetch(from: store, passing: account)).flatMap(containers)
		}
		return try ReminderList.listing(of: containers)
	}

	private static func loadFramework() -> Bool {
		dlopen(frameworkPath, RTLD_NOW) != nil
	}

	private func containers(from reminderList: NSObject) throws -> [ListContainer] {
		let top = try container(from: reminderList)
		guard top.isGroup else { return [top] }
		guard let context = try Methods.sublistContext.object(from: reminderList) else {
			throw ReminderStoreError(detail: "\(Methods.sublistContext.description) gave no result")
		}
		return try [top] + objects(in: Methods.sublists.fetch(from: context)).flatMap(containers)
	}

	private func container(from reminderList: NSObject) throws -> ListContainer {
		let list = try storage(of: reminderList, by: Methods.listStorage)
		guard let objectID = try Methods.listID.object(from: list) else {
			throw ReminderStoreError(detail: "a list has no ID")
		}
		let isGroup = try Methods.listIsGroup.boolean(from: list)
		return ListContainer(
			id: try uuid(of: objectID),
			name: try Methods.listName.object(from: list) as? String ?? "",
			isGroup: isGroup,
			parentID: try Methods.listParentID.object(from: list).map(uuid),
			incompleteCount: isGroup ? 0 : try incompleteCount(inListWith: objectID)
		)
	}

	private func incompleteCount(inListWith objectID: NSObject) throws -> Int {
		let reminders = try objects(in: Methods.reminders.fetch(from: store, passing: [objectID] as NSArray))
		return try reminders.count { reminder in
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
