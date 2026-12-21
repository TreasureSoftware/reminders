import Foundation

struct Attachment: Equatable {
	static let imageKind = "REMCDImageAttachment"
	static let fileKind = "REMCDFileAttachment"

	var id: UUID?
	let name: String
	let size: Int
	var kind = imageKind
	var file: URL? = nil
	var image: ImageFile? = nil

	var url: String? { id.map { "x-apple-reminderkit://\(kind)/\($0.uuidString)" } }

	static func resolve(_ reference: String, in reminders: [Reminder]) throws -> AttachmentTarget {
		let matches = targets(in: reminders).filter { $0.attachment.isNamed(by: reference) }
		guard let match = matches.first else { throw AttachmentReferenceError.notFound(reference) }
		guard matches.count == 1 else {
			let ids = matches.compactMap(\.attachment.id).sorted { $0.uuidString < $1.uuidString }
			throw AttachmentReferenceError.ambiguous(reference, ids)
		}
		return match
	}

	static func targets(in reminders: [Reminder]) -> [AttachmentTarget] {
		Reminder.outline(of: reminders).flatMap { reminder in
			reminder.attachments.map { AttachmentTarget(attachment: $0, reminder: reminder) }
		}
	}

	private func isNamed(by reference: String) -> Bool {
		guard let id else { return false }
		let parsed = ObjectReference(reference, urlKind: kind)
		return parsed.isURL ? parsed.id() == id : parsed.isPrefix(of: id)
	}
}

struct AttachmentTarget: Equatable {
	let attachment: Attachment
	let reminder: Reminder
}

enum AttachmentReferenceError: Error, Equatable {
	case notFound(String)
	case ambiguous(String, [UUID])
}
