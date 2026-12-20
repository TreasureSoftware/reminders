import Foundation
import Testing
import UniformTypeIdentifiers

private func reminder(_ id: String) throws -> ShownReminder {
	try liveResult(["show", id])
}

private struct SavedAttachment: Decodable {
	let change: String
	let dryRun: Bool
	let path: String?
}

private let absent = "00000000-0000-4000-8000-000000000000"

private func listed(of reminderID: String) throws -> [ShownAttachmentRow] {
	try liveResult(["attachments"], as: [ShownAttachmentRow].self).filter { $0.reminderID == reminderID }
}

private func refusal(_ arguments: [String], in space: TestSpace, code: String) throws {
	_ = try space.runWithoutChange(arguments + ["--json"]) { $0.refuses(1, code: code) }
}

private func preview(_ arguments: [String], in space: TestSpace) throws -> SavedAttachment {
	let run = try space.runWithoutChange(arguments + ["--dry-run", "--json"]) { $0.status == 0 }
	try #require(run.status == 0, "\(run.errorOutput)")
	return try JSONDecoder().decode(SavedAttachment.self, from: Data(run.output.utf8))
}

extension LiveListsTests {
	@Test func anImageIsAttachedOnAddAndEditSavedWithTheSameBytesAndDeleted() throws {
		let images = try SyntheticImages()
		var isFinished = false
		defer { images.finish(done: isFinished) }
		let first = try images.image("first.png", width: 64, height: 48)
		let second = try images.image("second.jpg", as: .jpeg, width: 32, height: 32)
		let words = try images.file("words.png", holding: Data("not an image".utf8))
		let folder = try images.subfolder("saved")
		let space = try TestSpace()
		defer { stopUnfinished(space) }
		let list = try space.createList("reminders test")
		let fields = ["--notes", "synthetic note", "--priority", "high", "--flagged", "--url", "https://example.com/synthetic"]

		let planned = try reminderWrite(["add", "reminders test image", "--list", list, "--attach", first.path, "--dry-run"])
		#expect(planned.dryRun && planned.reminder?.attachments.map(\.name) == ["first.png"])
		#expect(planned.reminder?.attachments.first?.id == nil)
		try refusal(["add", "reminders test words", "--list", list, "--attach", words.path], in: space, code: "usage")

		let added = try space.add("reminders test image", ["--list", list, "--attach", first.path] + fields)
		let id = try #require(added.id)
		try #require(added.attachments.count == 1)
		let firstID = try #require(added.attachments[0].id)
		#expect(added.attachments[0].url?.hasSuffix(firstID) == true)
		#expect(!added.attachments[0].name.isEmpty)
		#expect(try reminder(id) == added)

		try space.attach(second.path, to: id)
		let both = try reminder(id)
		try #require(both.attachments.count == 2)
		#expect(both.attachments.contains(added.attachments[0]))
		#expect(both.title == added.title && both.notes == added.notes && both.link == added.link)
		#expect(both.priority == added.priority && both.flagged == added.flagged && both.list == added.list)
		#expect(try listed(of: id).compactMap(\.id).sorted() == both.attachments.compactMap(\.id).sorted())

		try refusal(["attachments", "delete", absent, "--dry-run"], in: space, code: "not-found")

		let save = ["attachments", "save", firstID, "--to", folder.path]
		let unwritten = try preview(save, in: space)
		#expect(unwritten.change == "save" && unwritten.dryRun)
		#expect(try images.contents(of: folder).isEmpty)
		try space.requireOwned()

		let run = try space.runWithoutChange(save + ["--json"]) {
			$0.status == 0 || $0.refuses(3, code: "attachment-read-denied")
		}
		if run.status == 0 {
			print(#"{"attachmentRead":"allowed"}"#)
			let saved = try JSONDecoder().decode(SavedAttachment.self, from: Data(run.output.utf8))
			let path = try #require(saved.path)
			#expect(path == folder.appending(path: added.attachments[0].name).path)
			let sameBytes = try Data(contentsOf: URL(filePath: path)) == Data(contentsOf: first)
			#expect(sameBytes)
			#expect(try images.contents(of: folder) == [added.attachments[0].name])
			try refusal(save, in: space, code: "file-exists")
		} else {
			print(#"{"attachmentRead":"denied"}"#)
			#expect(try images.contents(of: folder).isEmpty)
		}

		let unsaved = try preview(["attachments", "delete", firstID], in: space)
		#expect(unsaved.change == "delete" && unsaved.dryRun)
		#expect(try reminder(id) == both)
		try space.requireOwned()

		try space.deleteAttachment(firstID, of: id)
		let left = try reminder(id)
		#expect(try listed(of: id).compactMap(\.id) == left.attachments.compactMap(\.id))
		try refusal(["attachments", "delete", firstID, "--dry-run"], in: space, code: "not-found")

		try space.requireOwned()
		try space.requireOutsideUnchanged()
		try space.dismantle()
		isFinished = true
	}
}
