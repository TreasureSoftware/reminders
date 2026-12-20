import Foundation

struct SmartList: Equatable {
	let id: UUID
	let name: String
	let filter: ReminderFilter?

	var url: String { "x-apple-reminderkit://REMCDSmartList/\(id.uuidString)/contents" }

	static func listing(of smartLists: [SmartList]) -> [SmartList] {
		smartLists.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
	}

	static func matches(of reference: String, in smartLists: [SmartList]) -> [SmartList] {
		let parsed = ObjectReference(reference, urlKind: "REMCDSmartList")
		if parsed.isURL {
			let id = parsed.id(inURLEndingWith: "/contents")
			return smartLists.filter { $0.id == id }
		}
		return smartLists.filter { $0.name == reference || parsed.isPrefix(of: $0.id) }
	}

	static func resolve(_ reference: String, in smartLists: [SmartList]) throws -> SmartList {
		let matches = matches(of: reference, in: smartLists)
		guard let match = matches.first else { throw SmartListReferenceError.notFound(reference) }
		guard matches.count == 1 else { throw SmartListReferenceError.ambiguous(reference, matches) }
		return match
	}
}

enum SmartListReferenceError: Error, Equatable {
	case notFound(String)
	case ambiguous(String, [SmartList])
}

enum SmartListError: Error, Equatable {
	case unreadableFilter(SmartList)
	case nameTaken(SmartList)
}

extension ReminderFilter {
	private static var kinds: Set<String> { ["date", "flagged", "hashtags", "lists"] }

	init?(smartListData data: Data) {
		guard var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
			Self.keyCount(in: object) == Self.keyCount(writtenIn: data)
		else { return nil }
		let operation = object.removeValue(forKey: "operation") ?? "and"
		let isReadable = !object.isEmpty && Set(object.keys).isSubset(of: Self.kinds)
		guard isReadable, Self.requiresEach(operation, of: object.count) else { return nil }
		self.init()
		if let flagged = object["flagged"] {
			guard flagged as? Bool == true else { return nil }
			isFlagged = true
		}
		if let hashtags = object["hashtags"] {
			guard let names = Self.tags(smartListHashtags: hashtags) else { return nil }
			tags = names
		}
		if let date = object["date"] {
			guard let due = Self.due(smartListDate: date) else { return nil }
			self.due = due
		}
		if let lists = object["lists"] {
			guard let lists = lists as? [String: [String]], lists.count == 2, lists["exclude"] == [],
				let include = lists["include"], !include.isEmpty
			else { return nil }
			listIDs = include.compactMap(UUID.init(uuidString:))
			guard listIDs.count == include.count else { return nil }
		}
	}

	func smartListData() throws -> Data {
		var object: [String: Any] = [:]
		let usesLongForm = due != nil || !listIDs.isEmpty
		if usesLongForm {
			object["operation"] = "and"
		}
		if isFlagged {
			object["flagged"] = true
		}
		if !tags.isEmpty {
			let names: Any = usesLongForm ? ["include": tags, "exclude": [String](), "operation": "and"] : tags
			object["hashtags"] = ["hashtags": names]
		}
		switch due {
		case .today:
			object["date"] = ["today": false]
		case .on(let date):
			object["date"] = ["onDate": String(format: "%02d-%02d-%04d", date.day, date.month, date.year)]
		case nil:
			break
		}
		if !listIDs.isEmpty {
			object["lists"] = ["exclude": [String](), "include": listIDs.map(\.uuidString)]
		}
		return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
	}

	private static func keyCount(in value: Any) -> Int {
		if let object = value as? [String: Any] {
			return object.values.reduce(object.count) { $0 + keyCount(in: $1) }
		}
		return (value as? [Any])?.reduce(0) { $0 + keyCount(in: $1) } ?? 0
	}

	private static func keyCount(writtenIn data: Data) -> Int {
		let string = /"(?:\\.|[^"\\])*"/.matchingSemantics(.unicodeScalar)
		let structure = String(decoding: data, as: UTF8.self).replacing(string, with: "")
		return structure.unicodeScalars.filter { $0 == ":" }.count
	}

	private static func tags(smartListHashtags value: Any) -> [String]? {
		guard let hashtags = value as? [String: Any], hashtags.count == 1, let names = hashtags["hashtags"] else { return nil }
		if let names = names as? [String] {
			return names.isEmpty ? nil : names
		}
		guard let names = names as? [String: Any], Set(names.keys).isSubset(of: ["include", "exclude", "operation"]),
			let include = names["include"] as? [String], !include.isEmpty, names["exclude"] as? [String] == [],
			names["operation"].map({ requiresEach($0, of: include.count) }) ?? (include.count == 1)
		else { return nil }
		return include
	}

	private static func requiresEach(_ operation: Any, of count: Int) -> Bool {
		let operation = operation as? String
		return operation == "and" || operation == "or" && count == 1
	}

	private static func due(smartListDate value: Any) -> DueFilter? {
		guard let date = value as? [String: Any], date.count == 1 else { return nil }
		if date["today"] as? Bool == false {
			return .today
		}
		guard let text = date["onDate"] as? String, let match = text.wholeMatch(of: /([0-9]{2})-([0-9]{2})-([0-9]{4})/),
			let day = DueDate("\(match.3)-\(match.2)-\(match.1)", now: Date(), calendar: .ofTheMac)
		else { return nil }
		return .on(day)
	}
}
