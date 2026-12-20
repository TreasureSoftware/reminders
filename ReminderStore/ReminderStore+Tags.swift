import Foundation

extension ReminderStore {
	enum TagMethods {
		static let allLabels = PrivateMethod(
			className: "REMHashtagLabelDataView_AllHashtagLabelsDetailedInvocation",
			name: "initWithFetchResultTokenToDiffAgainst:",
			result: .object
		)
		static let perform = PrivateMethod(
			className: "REMStore",
			name: "resultFromPerformingSwiftInvocation:parametersData:storages:error:",
			result: .object
		)
		static let resultData = PrivateMethod(className: "REMStoreSwiftInvocationResult", name: "resultData", result: .object)
		static let context = PrivateMethod(className: "REMReminder", name: "hashtagContext", result: .object)
		static let hashtags = PrivateMethod(className: "REMReminderHashtagContext", name: "hashtags", result: .object)
		static let name = PrivateMethod(className: "REMHashtag", name: "name", result: .object)
		static let changeContext = PrivateMethod(className: "REMReminderChangeItem", name: "hashtagContext", result: .object)
		static let add = PrivateMethod(
			className: "REMReminderHashtagContextChangeItem",
			name: "addHashtagWithType:name:",
			result: .object
		)
		static let remove = PrivateMethod(className: "REMReminderHashtagContextChangeItem", name: "removeHashtag:", result: .nothing)

		static let all = [allLabels, perform, resultData, context, hashtags, name, changeContext, add, remove]
	}

	private static var userTagType: Int { 1 }

	func tags() throws -> [Tag] {
		guard TagMethods.allLabels.isAvailable else {
			let names = try reminders().flatMap(\.tags)
			return Tag.listing(of: Tag.names([], adding: names).map { Tag(id: nil, name: $0) })
		}
		let invocation = try TagMethods.allLabels.newInstance(passing: nil)
		let parameters = try PropertyListSerialization.data(fromPropertyList: [String: String](), format: .binary, options: 0)
		let result = try TagMethods.perform.fetch(from: store, passing: invocation, parameters as NSData, NSDictionary())
		guard let data = try TagMethods.resultData.object(from: result) as? Data,
			let rows = try PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
		else {
			throw ReminderStoreError(detail: "the tags have an unknown form")
		}
		return Tag.listing(
			of: try rows.map { row in
				guard let name = row["name"] as? String else { throw ReminderStoreError(detail: "a tag has no name") }
				return Tag(id: (row["uuidForChangeTracking"] as? String).flatMap(UUID.init), name: name)
			}
		)
	}

	func tagNames(of object: NSObject) throws -> [String] {
		Tag.names([], adding: try hashtags(of: object).map(\.name))
	}

	func write(tags wanted: [String], replacing current: [String], of object: NSObject?, on change: NSObject) throws {
		let context = try storage(of: change, by: TagMethods.changeContext)
		for hashtag in try object.map(hashtags) ?? [] where !wanted.contains(hashtag.name) {
			try TagMethods.remove.send(to: context, passing: hashtag.object)
		}
		for name in wanted where !current.contains(name) {
			_ = try TagMethods.add.object(from: context, integer: Self.userTagType, passing: name as NSString)
		}
	}

	private func hashtags(of object: NSObject) throws -> [(object: NSObject, name: String)] {
		guard let context = try TagMethods.context.object(from: object),
			let collection = try TagMethods.hashtags.object(from: context)
		else { return [] }
		return try objects(in: collection).map { hashtag in
			guard let name = try TagMethods.name.object(from: hashtag) as? String else {
				throw ReminderStoreError(detail: "a tag has no name")
			}
			return (hashtag, name)
		}
	}
}
