import Foundation

extension ReminderStore {
	enum SmartListMethods {
		static let all = PrivateMethod(className: "REMStore", name: "fetchCustomSmartListsWithError:", result: .object)
		static let storage = PrivateMethod(className: "REMSmartList", name: "storage", result: .object)
		static let account = PrivateMethod(className: "REMSmartList", name: "account", result: .object)
		static let id = PrivateMethod(className: "REMSmartListStorage", name: "objectID", result: .object)
		static let name = PrivateMethod(className: "REMSmartListStorage", name: "name", result: .object)
		static let filter = PrivateMethod(className: "REMSmartListStorage", name: "filterData", result: .object)
		static let setFilter = PrivateMethod(className: "REMSmartListStorage", name: "setFilterData:", result: .nothing)
		static let newID = PrivateMethod(className: "REMSmartList", name: "newObjectID", result: .object, isOfClass: true)
		static let create = PrivateMethod(
			className: "REMSaveRequest",
			name: "addCustomSmartListWithName:toAccountChangeItem:smartListObjectID:",
			result: .object
		)
		static let change = PrivateMethod(className: "REMSaveRequest", name: "updateSmartList:", result: .object)
		static let remove = PrivateMethod(
			className: "REMSmartListChangeItem",
			name: "removeFromParentWithAccountChangeItem:",
			result: .nothing
		)

		static let every = [all, storage, account, id, name, filter, setFilter, newID, create, change, remove]
	}

	func smartLists() throws -> [SmartList] {
		SmartList.listing(of: try storedSmartLists().map(\.smartList))
	}

	func createSmartList(named name: String, filter: ReminderFilter) throws -> UUID {
		let account = try Methods.defaultAccount.fetch(from: store)
		let request = try newSaveRequest()
		let accountChange = try Methods.accountChange.object(from: request, passing: account)
		let objectID = try SmartListMethods.newID.objectOfClass()
		let change = try SmartListMethods.create.object(from: request, passing: name as NSString, accountChange, objectID)
		try SmartListMethods.setFilter.send(forwardedBy: change, passing: try filter.smartListData() as NSData)
		try Methods.save.confirm(on: request)
		return try uuid(of: objectID)
	}

	func deleteSmartList(_ smartList: SmartList) throws {
		guard let stored = try storedSmartLists().first(where: { $0.smartList == smartList }) else {
			throw ReminderStoreError(detail: "the smart list changed before the delete, so nothing was deleted")
		}
		guard let account = try SmartListMethods.account.object(from: stored.object) else {
			throw ReminderStoreError(detail: "\(SmartListMethods.account.description) gave no result")
		}
		let request = try newSaveRequest()
		let accountChange = try Methods.accountChange.object(from: request, passing: account)
		let change = try SmartListMethods.change.object(from: request, passing: stored.object)
		try SmartListMethods.remove.send(to: change, passing: accountChange)
		try Methods.save.confirm(on: request)
	}

	private func storedSmartLists() throws -> [(object: NSObject, smartList: SmartList)] {
		try objects(in: SmartListMethods.all.fetch(from: store)).map { object in
			let stored = try storage(of: object, by: SmartListMethods.storage)
			guard let objectID = try SmartListMethods.id.object(from: stored) else {
				throw ReminderStoreError(detail: "a smart list has no ID")
			}
			let data = try SmartListMethods.filter.object(from: stored) as? Data
			let smartList = SmartList(
				id: try uuid(of: objectID),
				name: try SmartListMethods.name.object(from: stored) as? String ?? "",
				filter: data.flatMap { ReminderFilter(smartListData: $0) }
			)
			return (object, smartList)
		}
	}
}
