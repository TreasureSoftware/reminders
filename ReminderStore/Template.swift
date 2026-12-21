import Foundation

struct Template: Equatable {
	let id: UUID
	let name: String

	static func listing(of templates: [Template]) -> [Template] {
		Dictionary(templates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
			.values
			.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
	}

	static func resolve(_ reference: String, in templates: [Template]) throws -> Template {
		let parsed = ObjectReference(reference, urlKind: "REMCDTemplate")
		let matches = parsed.isURL ? [] : templates.filter { $0.name == reference || parsed.isPrefix(of: $0.id) }
		guard let match = matches.first else { throw TemplateReferenceError.notFound(reference) }
		guard matches.count == 1 else { throw TemplateReferenceError.ambiguous(reference, matches) }
		return match
	}
}

enum TemplateReferenceError: Error, Equatable {
	case notFound(String)
	case ambiguous(String, [Template])
}
