import Foundation

struct ObjectReference {
	private static let shortestPrefix = 8

	private let text: String
	private let urlStart: String

	init(_ text: String, urlKind: String) {
		self.text = text
		urlStart = "x-apple-reminderkit://\(urlKind)/".lowercased()
	}

	var isURL: Bool { text.lowercased().hasPrefix(urlStart) }

	func id(inURLEndingWith suffix: String? = nil) -> UUID? {
		var path = text.dropFirst(urlStart.count)
		if let suffix, path.lowercased().hasSuffix(suffix) {
			path = path.dropLast(suffix.count)
		}
		return UUID(uuidString: String(path))
	}

	func isPrefix(of id: UUID) -> Bool {
		text.count >= Self.shortestPrefix && id.uuidString.hasPrefix(text.uppercased())
	}

	static func matches<Item>(
		of reference: String,
		urlKind: String,
		in items: [Item],
		id: KeyPath<Item, UUID>,
		name: KeyPath<Item, String>
	) -> [Item] {
		let parsed = ObjectReference(reference, urlKind: urlKind)
		if parsed.isURL {
			let urlID = parsed.id(inURLEndingWith: "/contents")
			return items.filter { $0[keyPath: id] == urlID }
		}
		return items.filter { $0[keyPath: name] == reference || parsed.isPrefix(of: $0[keyPath: id]) }
	}
}
