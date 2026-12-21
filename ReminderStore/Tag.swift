import Foundation

struct Tag: Equatable {
	private static let urlStart = "x-apple-reminderkit://tagged/contents?labels="

	let id: UUID?
	let name: String

	var url: String { Self.urlStart + name.encodedAsURLValue }

	static func canonical(_ name: String) -> String {
		name.lowercased()
	}

	static func name(in input: String) -> String? {
		if input.hasPrefix(urlStart) {
			let value = input.dropFirst(urlStart.count)
			guard !value.contains(","), let decoded = String(value).removingPercentEncoding else { return nil }
			return word(decoded)
		}
		guard !input.contains("://") else { return nil }
		return word(input.hasPrefix("#") ? String(input.dropFirst()) : input)
	}

	private static func word(_ text: String) -> String? {
		let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",#"))
		return !text.isEmpty && text.rangeOfCharacter(from: separators) == nil ? text : nil
	}

	private static func ordered(_ first: String, _ second: String) -> Bool {
		(canonical(first), first) < (canonical(second), second)
	}

	static func listing(of tags: [Tag]) -> [Tag] {
		tags.sorted { ordered($0.name, $1.name) }
	}

	static func known(_ labels: [Tag], on reminders: [Reminder]) -> [Tag] {
		let oldestFirst = reminders.sorted { ($0.created, $0.id.uuidString) < ($1.created, $1.id.uuidString) }
		let carried = Dictionary(grouping: oldestFirst.flatMap(\.tags), by: canonical)
		let listed = labels.map { label in
			let spellings = carried[canonical(label.name)] ?? []
			return Tag(id: label.id, name: spellings.contains(label.name) ? label.name : spellings.first ?? label.name)
		}
		let labelled = Set(labels.map { canonical($0.name) })
		let unlisted = carried.filter { !labelled.contains($0.key) }.compactMap(\.value.first).map { Tag(id: nil, name: $0) }
		return listing(of: listed + unlisted)
	}

	static func matches(of reference: String, in tags: [Tag]) -> [Tag] {
		let wanted = name(in: reference).map(canonical)
		let parsed = ObjectReference(reference, urlKind: "REMCDHashtagLabel")
		var seen: Set<String> = []
		return tags.filter { tag in
			(canonical(tag.name) == wanted || tag.id.map(parsed.isPrefix) == true) && seen.insert(canonical(tag.name)).inserted
		}
	}

	static func resolve(_ reference: String, in tags: [Tag]) throws -> Tag {
		let matches = matches(of: reference, in: tags)
		guard let match = matches.first else { throw TagReferenceError.notFound(reference) }
		guard matches.count == 1 else { throw TagReferenceError.ambiguous(reference, matches) }
		return match
	}

	static func spelling(of input: String, in tags: [Tag]) -> String {
		(try? resolve(input, in: tags))?.name ?? name(in: input) ?? input
	}

	static func spelling(renaming old: Tag, to new: String, in tags: [Tag]) -> String {
		let wanted = name(in: new) ?? new
		return canonical(wanted) == canonical(old.name) ? wanted : spelling(of: wanted, in: tags)
	}

	static func names(_ names: [String], removing removed: [String] = [], adding added: [String] = []) -> [String] {
		let gone = Set(removed.map(canonical))
		var result = names.filter { !gone.contains(canonical($0)) }
		var present = Set(result.map(canonical))
		for name in added where present.insert(canonical(name)).inserted {
			result.append(name)
		}
		return result.sorted(by: ordered)
	}
}

enum TagReferenceError: Error, Equatable {
	case notFound(String)
	case ambiguous(String, [Tag])
}

extension Reminder {
	func carries(_ names: [String]) -> Bool {
		Set(names.map(Tag.canonical)).isSubset(of: tags.map(Tag.canonical))
	}

	func replacingTag(_ old: String, with new: String?) -> Reminder {
		guard carries([old]) else { return self }
		var result = self
		result.tags = Tag.names(tags, removing: [old], adding: new.map { [$0] } ?? [])
		return result
	}
}

extension ReminderEdit {
	func spellingTags(as labels: [Tag], on reminders: [Reminder]) -> ReminderEdit {
		let tags = Tag.known(labels, on: reminders)
		var result = self
		result.addedTags = addedTags.reduce(into: []) { names, input in
			let name = Tag.spelling(of: input, in: tags)
			if !names.contains(where: { Tag.canonical($0) == Tag.canonical(name) }) {
				names.append(name)
			}
		}
		result.removedTags = removedTags.map { Tag.spelling(of: $0, in: tags) }
		return result
	}
}
