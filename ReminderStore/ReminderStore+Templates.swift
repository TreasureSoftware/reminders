import Foundation

enum TemplateMethods {
	static let accountID = PrivateMethod(className: "REMAccount", name: "remObjectID", result: .object)
	static let enumeration = PrivateMethod(
		className: "REMTemplatesDataViewInvocation_fetchTemplatesInAccount",
		name: "initWithParentAccountObjectID:",
		result: .object
	)
	static let perform = PrivateMethod(className: "REMStore", name: "resultFromPerformingInvocation:error:", result: .object)
	static let storages = PrivateMethod(className: "REMTemplatesDataViewInvocationResult", name: "templateStorages", result: .object)
	static let id = PrivateMethod(className: "REMTemplateStorage", name: "objectID", result: .object)
	static let name = PrivateMethod(className: "REMTemplateStorage", name: "name", result: .object)
	static let fetch = PrivateMethod(className: "REMStore", name: "fetchTemplateWithObjectID:error:", result: .object)
	static let configuration = PrivateMethod(
		className: "REMTemplateConfiguration",
		name: "initWithSourceListID:shouldSaveCompleted:",
		result: .object
	)
	static let create = PrivateMethod(
		className: "REMSaveRequest",
		name: "addTemplateWithName:configuration:toAccountChangeItem:",
		result: .object
	)
	static let change = PrivateMethod(className: "REMSaveRequest", name: "updateTemplate:", result: .object)
	static let changeStorage = PrivateMethod(className: "REMTemplateChangeItem", name: "storage", result: .object)
	static let remove = PrivateMethod(className: "REMTemplateChangeItem", name: "removeFromParentAccount", result: .nothing)
	static let newList = PrivateMethod(className: "REMSaveRequest", name: "addListUsingTemplate:toAccountChangeItem:", result: .object)

	static let every = [
		accountID, enumeration, perform, storages, id, name, fetch, configuration, create, change, changeStorage, remove,
		newList,
	]
}

extension ReminderStore {
	struct StoredTemplate {
		let account: NSObject
		let objectID: NSObject
		let template: Template
	}

	func templates() throws -> [Template] {
		try Template.listing(of: storedTemplates().map(\.template))
	}

	func createTemplate(named name: String, fromListWithID listID: UUID) throws -> UUID {
		let list = try storedList(withID: listID)
		guard !list.isGroup else { throw ReminderStoreError(detail: "a group cannot become a template") }
		let configuration = try TemplateMethods.configuration.newInstance(passing: list.objectID, flag: false)
		let request = try newSaveRequest()
		let accountChange = try Methods.accountChange.object(from: request, passing: list.account)
		let added = try TemplateMethods.create.object(from: request, passing: name as NSString, configuration, accountChange)
		let storage = try storage(of: added, by: TemplateMethods.changeStorage)
		guard let objectID = try TemplateMethods.id.object(from: storage) else {
			throw ReminderStoreError(detail: "a new template has no ID")
		}
		let id = try uuid(of: objectID)
		try Methods.save.confirm(on: request)
		return id
	}

	func deleteTemplate(_ template: Template) throws {
		let stored = try storedTemplate(template)
		let object = try TemplateMethods.fetch.fetch(from: store, passing: stored.objectID)
		let request = try newSaveRequest()
		try TemplateMethods.remove.send(to: TemplateMethods.change.object(from: request, passing: object))
		try Methods.save.confirm(on: request)
	}

	func storedTemplate(_ template: Template) throws -> StoredTemplate {
		guard let stored = try storedTemplates().first(where: { $0.template == template }) else {
			throw ReminderStoreError(detail: "the template changed before the write, so nothing was changed")
		}
		return stored
	}

	private func storedTemplates() throws -> [StoredTemplate] {
		guard let accounts = try Methods.accounts.fetch(from: store) as? [NSObject] else {
			throw ReminderStoreError(detail: "the accounts have an unknown form")
		}
		return try accounts.flatMap { account in
			guard let accountID = try TemplateMethods.accountID.object(from: account) else {
				throw ReminderStoreError(detail: "an account has no ID")
			}
			let enumeration = try TemplateMethods.enumeration.newInstance(passing: accountID)
			let result = try TemplateMethods.perform.fetch(from: store, passing: enumeration)
			guard let storages = try TemplateMethods.storages.object(from: result) else {
				throw ReminderStoreError(detail: "\(TemplateMethods.storages.description) gave no result")
			}
			return try objects(in: storages).map { storage in
				guard let objectID = try TemplateMethods.id.object(from: storage) else {
					throw ReminderStoreError(detail: "a template has no ID")
				}
				let name = try TemplateMethods.name.object(from: storage) as? String ?? ""
				return StoredTemplate(account: account, objectID: objectID, template: Template(id: try uuid(of: objectID), name: name))
			}
		}
	}
}
