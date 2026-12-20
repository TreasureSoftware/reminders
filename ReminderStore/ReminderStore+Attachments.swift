import Foundation

extension ReminderStore {
	enum AttachmentMethods {
		static let files = PrivateMethod(className: "REMReminderAttachmentContext", name: "fileAttachments", result: .object)
		static let objectID = PrivateMethod(className: "REMAttachment", name: "objectID", result: .object)
		static let entityName = PrivateMethod(className: "REMObjectID", name: "entityName", result: .object)
		static let fileURL = PrivateMethod(className: "REMFileAttachment", name: "fileURL", result: .object)
		static let fileSize = PrivateMethod(className: "REMFileAttachment", name: "fileSize", result: .integer)
		static let addImage = PrivateMethod(
			className: "REMReminderAttachmentContextChangeItem",
			name: "addImageAttachmentWithData:uti:width:height:",
			result: .object
		)
		static let remove = PrivateMethod(
			className: "REMReminderAttachmentContextChangeItem",
			name: "removeAttachment:",
			result: .nothing
		)

		static let all = [files, objectID, entityName, fileURL, fileSize, addImage, remove]
	}

	func attachments(of object: NSObject) throws -> [Attachment] {
		try attachmentObjects(of: object)
			.map(attachment)
			.sorted { ($0.id?.uuidString ?? "") < ($1.id?.uuidString ?? "") }
	}

	func write(
		attachments wanted: [Attachment],
		replacing current: [Attachment],
		of object: NSObject?,
		on change: NSObject
	) throws {
		let context = try storage(of: change, by: FieldMethods.attachmentChange)
		var removed = Set(current.compactMap(\.id)).subtracting(wanted.compactMap(\.id))
		for stored in try object.map(attachmentObjects) ?? [] {
			let id = try attachment(stored).id
			if let id, removed.remove(id) != nil {
				try AttachmentMethods.remove.send(to: context, passing: stored)
			}
		}
		guard removed.isEmpty else {
			throw ReminderStoreError(detail: "an attachment is gone, so nothing was changed")
		}
		for image in wanted.compactMap(\.image) {
			_ = try AttachmentMethods.addImage.object(
				from: context,
				passing: image.data as NSData,
				image.uti as NSString,
				width: image.width,
				height: image.height
			)
		}
	}

	private func attachmentObjects(of object: NSObject) throws -> [NSObject] {
		guard let context = try FieldMethods.attachments.object(from: object),
			let files = try AttachmentMethods.files.object(from: context)
		else { return [] }
		return try objects(in: files)
	}

	private func attachment(_ object: NSObject) throws -> Attachment {
		guard let objectID = try AttachmentMethods.objectID.object(from: object) else {
			throw ReminderStoreError(detail: "an attachment has no ID")
		}
		let file = try AttachmentMethods.fileURL.object(from: object) as? URL
		let kind = try AttachmentMethods.entityName.object(from: objectID) as? String
		return Attachment(
			id: try uuid(of: objectID),
			name: file?.lastPathComponent ?? "",
			size: try AttachmentMethods.fileSize.integer(from: object),
			kind: kind ?? Attachment.fileKind,
			file: file
		)
	}
}
