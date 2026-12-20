import Foundation

enum OpenReferenceError: Error, Equatable {
	case notFound(String)
	case ambiguous(String, [String], builtInURL: String?)
}

enum OpenTarget {
	private static let urlStart = "x-apple-reminderkit://"

	private static let builtInURLs = Dictionary(
		uniqueKeysWithValues: BuiltInList.allCases.map { ($0.rawValue, $0.url) } + [("assigned", "\(urlStart)assigned/contents")]
	)

	static func opensAsGiven(_ reference: String) -> Bool {
		let url = reference.lowercased()
		return url.hasPrefix(urlStart) && !url.hasPrefix("\(urlStart)remcdlistsection/")
	}

	static func searchURL(for text: String) -> String {
		"\(urlStart)search/contents?q=\(text.encodedAsURLValue)"
	}

	static func url(
		of reference: String,
		lists: [ReminderList],
		groups: [ReminderGroup],
		sections: [ReminderSection],
		smartLists: [SmartList],
		tags: [Tag],
		reminders: [Reminder]
	) throws -> String {
		var matches = ReminderList.matches(of: reference, in: lists).map { (label: "list \($0.id.uuidString)", url: $0.url) }
		matches += ReminderGroup.matches(of: reference, in: groups).map { ("group \($0.id.uuidString)", $0.url) }
		matches += try ReminderSection.matches(of: reference, in: sections).map { section in
			guard let list = lists.first(where: { $0.id == section.listID }) else {
				throw ReminderStoreError(detail: "a section is in a list that the result does not have")
			}
			return ("section \(section.id.uuidString)", list.url)
		}
		matches += SmartList.matches(of: reference, in: smartLists).map { ("smart list \($0.id.uuidString)", $0.url) }
		matches += Reminder.matches(of: reference, in: reminders).map { ("reminder \($0.id.uuidString)", $0.url) }
		if let tag = try? Tag.resolve(reference, in: tags) {
			matches.append(("tag #\(tag.name)", tag.url))
		}
		let labels = matches.map(\.label)
		if let builtInURL = builtInURLs[reference] {
			guard matches.isEmpty else { throw OpenReferenceError.ambiguous(reference, labels, builtInURL: builtInURL) }
			return builtInURL
		}
		guard let match = matches.first else { throw OpenReferenceError.notFound(reference) }
		guard matches.count == 1 else { throw OpenReferenceError.ambiguous(reference, labels, builtInURL: nil) }
		return match.url
	}
}

extension String {
	var encodedAsURLValue: String {
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-._~")
		return addingPercentEncoding(withAllowedCharacters: allowed) ?? self
	}
}
