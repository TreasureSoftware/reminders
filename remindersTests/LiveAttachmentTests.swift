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

private struct ListedAttachment: Decodable {
	let id: String?
	let name: String
	let reminderID: String
	let url: String?
}

private func listed(of reminderID: String) throws -> [ListedAttachment] {
	try liveResult(["attachments"], as: [ListedAttachment].self).filter { $0.reminderID == reminderID }
}

private func refusal(_ arguments: [String], in space: TestSpace, code: String) throws {
	let run = try space.runWithoutChange(arguments + ["--json"])
	#expect(run.status == 1, "\(arguments)")
	#expect(run.output.isEmpty, "\(arguments)")
	#expect(try errorObject(of: run)["error"] == code, "\(arguments)")
}

extension LiveListsTests {
	@Test func anImageIsAttachedOnAddAndEditSavedWithTheSameBytesAndDeleted() throws {
		let images = try SyntheticImages()
		defer { images.remove() }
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

		#expect(try space.change([id], ["edit", id, "--attach", second.path]).status == 0)
		let both = try reminder(id)
		try #require(both.attachments.count == 2)
		#expect(both.attachments.contains(added.attachments[0]))
		#expect(both.title == added.title && both.notes == added.notes && both.link == added.link)
		#expect(both.priority == added.priority && both.flagged == added.flagged && both.list == added.list)
		#expect(try listed(of: id).compactMap(\.id).sorted() == both.attachments.compactMap(\.id).sorted())

		try refusal(["attachments", "delete", "00000000-0000-4000-8000-000000000000"], in: space, code: "not-found")

		let save = ["attachments", "save", firstID, "--to", folder.path]
		let preview = try liveResult(save + ["--dry-run"], as: SavedAttachment.self)
		#expect(preview.change == "save" && preview.dryRun)
		#expect(try images.contents(of: folder).isEmpty)

		let run = try space.runWithoutChange(save + ["--json"])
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
			let failure = try errorObject(of: run)["error"]
			try #require(run.status == 3 && failure == "attachment-read-denied")
			print(#"{"attachmentRead":"denied"}"#)
			#expect(try images.contents(of: folder).isEmpty)
		}

		let unsaved = try reminderDeletePreview(firstID)
		#expect(unsaved.change == "delete" && unsaved.dryRun)
		#expect(try reminder(id) == both)

		#expect(try space.change([id], ["attachments", "delete", firstID]).status == 0)
		let left = try reminder(id)
		#expect(left.attachments == both.attachments.filter { $0.id != firstID })
		#expect(left.title == added.title && left.notes == added.notes && left.link == added.link)
		#expect(left.priority == added.priority && left.flagged == added.flagged && left.list == added.list)
		#expect(try listed(of: id).compactMap(\.id) == left.attachments.compactMap(\.id))
		try refusal(["attachments", "delete", firstID], in: space, code: "not-found")

		try space.requireOwned()
		try space.requireOutsideUnchanged()
		try space.dismantle()
	}

	private func reminderDeletePreview(_ attachmentID: String) throws -> SavedAttachment {
		try liveResult(["attachments", "delete", attachmentID, "--dry-run"])
	}
}
