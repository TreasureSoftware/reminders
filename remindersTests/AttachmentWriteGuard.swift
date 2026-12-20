import Foundation

struct ShownAttachmentRow: Decodable, Equatable {
	let id: String?
	let name: String
	let reminderID: String
	let url: String?
}

struct AttachmentEvidence {
	let listed: [ShownAttachmentRow]
	let owned: [String: ShownReminder]
	let outside: Set<String>
}

enum AttachmentWriteGuard {
	private struct Target {
		let reference: String
		let isPreview: Bool
	}

	static func require(_ arguments: [String], evidence: (() throws -> AttachmentEvidence)?) throws {
		guard let target = try target(of: arguments) else { return }
		guard let evidence else { throw OwnershipRefusal.attachmentUnproven }
		guard let wanted = UUID(uuidString: target.reference) else { throw OwnershipRefusal.attachmentReference }
		let proof = try evidence()
		func isWanted(_ id: String?) -> Bool {
			id.flatMap(UUID.init(uuidString:)) == wanted
		}
		let matches = proof.listed.filter { isWanted($0.id) }
		if matches.isEmpty && target.isPreview {
			return
		}
		let recorded = proof.owned.values.flatMap { reminder in
			reminder.attachments.filter { isWanted($0.id) }.map { (owner: reminder.id, attachment: $0) }
		}
		guard matches.count == 1, recorded.count == 1, !proof.outside.contains(where: { isWanted($0) }),
			matches[0].reminderID == recorded[0].owner, matches[0].name == recorded[0].attachment.name,
			matches[0].url == recorded[0].attachment.url
		else { throw OwnershipRefusal.attachmentReference }
	}

	private static func target(of arguments: [String]) throws -> Target? {
		guard arguments.first == "attachments" else { return nil }
		let rest = Array(arguments.dropFirst())
		guard ![[], ["--json"], ["--format", "json"]].contains(rest) else { return nil }
		guard rest.count >= 2, ["save", "delete"].contains(rest[0]), !rest[1].hasPrefix("-") else {
			throw OwnershipRefusal.attachmentCommand
		}
		var options = rest.dropFirst(2)
		var isPreview = false
		var hasFolder = false
		while let option = options.popFirst() {
			switch option {
			case "--dry-run":
				isPreview = true
			case "--json":
				break
			case "--to" where rest[0] == "save" && !hasFolder:
				guard let folder = options.popFirst(), !folder.hasPrefix("-") else { throw OwnershipRefusal.attachmentCommand }
				hasFolder = true
			default:
				throw OwnershipRefusal.attachmentCommand
			}
		}
		guard hasFolder == (rest[0] == "save") else { throw OwnershipRefusal.attachmentCommand }
		return Target(reference: rest[1], isPreview: isPreview)
	}
}
