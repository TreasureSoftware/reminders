import Foundation
import ImageIO
import Testing
import os
import UniformTypeIdentifiers

struct SyntheticImages {
	let folder: URL

	init() throws {
		let temporary = try #require(realpath(FileManager.default.temporaryDirectory.path, nil))
		defer { free(temporary) }
		folder = URL(filePath: String(cString: temporary), directoryHint: .isDirectory)
			.appending(path: "reminders-images-\(UUID().uuidString)", directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	func remove() {
		try? FileManager.default.removeItem(at: folder)
	}

	@discardableResult
	func finish(done: Bool, gate: WriteGate = .live) -> Int {
		guard done && !gate.isStopped else {
			let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
			let files = items?.compactMap { $0 as? URL }
				.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
				.count ?? 0
			print(#"{"outstandingSyntheticFiles":\#(files)}"#)
			return files
		}
		remove()
		return 0
	}

	func subfolder(_ name: String) throws -> URL {
		let url = folder.appending(path: name, directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
		return url
	}

	func file(_ name: String, holding data: Data) throws -> URL {
		let url = folder.appending(path: name)
		try data.write(to: url)
		return url
	}

	func image(_ name: String = "probe.png", as type: UTType = .png, width: Int = 64, height: Int = 48) throws -> URL {
		let context = try #require(CGContext(
			data: nil,
			width: width,
			height: height,
			bitsPerComponent: 8,
			bytesPerRow: 0,
			space: CGColorSpaceCreateDeviceRGB(),
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
		))
		context.setFillColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1)
		context.fill(CGRect(x: 0, y: 0, width: width, height: height))
		let bytes = NSMutableData()
		let destination = try #require(CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil))
		CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
		#expect(CGImageDestinationFinalize(destination))
		return try file(name, holding: bytes as Data)
	}

	func contents(of folder: URL) throws -> [String] {
		try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
	}
}

private let work = ReminderList(id: UUID(), name: "Work", group: nil, incompleteCount: 0)
private let firstID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
private let secondID = UUID(uuidString: "11111111-9999-3333-4444-555555555555")!

private func reminder(holding attachments: [Attachment]) -> Reminder {
	var reminder = Reminder.draft(titled: "Plan", in: work.id, under: nil)
	reminder.attachments = attachments
	return reminder
}

private func stored(_ id: UUID, size: Int = 3, file: URL? = nil) -> Attachment {
	Attachment(id: id, name: file?.lastPathComponent ?? "stored.png", size: size, file: file)
}

private func object(_ text: String) throws -> [String: Any] {
	try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
}

@Suite(.serialized)
struct ImageFileTests {
	@Test(arguments: [(UTType.png, "probe.png"), (UTType.jpeg, "probe.jpg")])
	func readsTheBytesTheTypeAndTheSizeOfAnImage(type: UTType, name: String) throws {
		let images = try SyntheticImages()
		defer { images.remove() }
		let url = try images.image(name, as: type, width: 64, height: 48)

		let image = try ImageFile(path: url.path)

		#expect(image.name == name)
		#expect(image.data == (try Data(contentsOf: url)))
		#expect(image.uti == type.identifier)
		#expect(image.width == 64)
		#expect(image.height == 48)
	}

	@Test func refusesAFileThatIsNotThere() throws {
		let images = try SyntheticImages()
		defer { images.remove() }
		let path = images.folder.appending(path: "none.png").path

		#expect(throws: ImageFileError.missing(path)) { try ImageFile(path: path) }
	}

	@Test func refusesAFileThatIsNotAWholeImage() throws {
		let images = try SyntheticImages()
		defer { images.remove() }
		let whole = try Data(contentsOf: try images.image())
		let pdf = Data("%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF".utf8)
		let pipe = images.folder.appending(path: "pipe.png").path
		#expect(mkfifo(pipe, 0o600) == 0)
		let paths = [
			try images.file("words.png", holding: Data("not an image".utf8)).path,
			try images.file("empty.png", holding: Data()).path,
			try images.file("short.png", holding: whole.prefix(whole.count / 2)).path,
			try images.file("page.pdf", holding: pdf).path,
			try images.subfolder("folder.png").path,
			pipe,
		]

		for path in paths {
			#expect(throws: ImageFileError.notAnImage(path), "\(path)") { try ImageFile(path: path) }
		}
	}

	@Test func refusesAFileThatItCannotRead() throws {
		let images = try SyntheticImages()
		defer { images.remove() }
		let path = try images.image().path
		#expect(chmod(path, 0) == 0)

		#expect(throws: ImageFileError.unreadable(path)) { try ImageFile(path: path) }
	}
}

struct AttachmentModelTests {
	@Test func anImageIsAddedBesideTheEarlierAttachments() throws {
		let images = try SyntheticImages()
		defer { images.remove() }
		let image = try ImageFile(path: try images.image().path)
		var edit = ReminderEdit()
		edit.images = [image]

		let changed = try reminder(holding: [stored(firstID)]).applying(edit)

		#expect(changed.attachments.map(\.id) == [firstID, nil])
		#expect(changed.attachments.last?.name == "probe.png")
		#expect(changed.attachments.last?.size == image.data.count)
		#expect(changed.attachments.last?.image == image)
	}

	@Test func aFreshReadHasTheEarlierAttachmentsAndOneMoreOfTheSameSize() {
		let wanted = reminder(holding: [stored(firstID), Attachment(id: nil, name: "probe.png", size: 7)])

		#expect(reminder(holding: [stored(firstID), stored(secondID, size: 7)]).hasTheFields(of: wanted))
		#expect(!reminder(holding: [stored(firstID)]).hasTheFields(of: wanted))
		#expect(!reminder(holding: [stored(secondID, size: 7)]).hasTheFields(of: wanted))
		#expect(!reminder(holding: [stored(firstID), stored(secondID, size: 8)]).hasTheFields(of: wanted))
		#expect(!reminder(holding: [stored(firstID), stored(secondID, size: 7), stored(UUID(), size: 7)]).hasTheFields(of: wanted))
	}

	@Test func aFreshReadWithARemovedAttachmentIsNotTheWantedState() {
		let wanted = reminder(holding: [stored(firstID)])

		#expect(reminder(holding: [stored(firstID)]).hasTheFields(of: wanted))
		#expect(!reminder(holding: [stored(firstID), stored(secondID)]).hasTheFields(of: wanted))
		#expect(!reminder(holding: []).hasTheFields(of: wanted))
	}

	@Test func anAttachmentIsNamedByItsIDItsURLOrAUniqueStartOfItsID() throws {
		let owner = reminder(holding: [stored(firstID), stored(secondID)])
		let url = "x-apple-reminderkit://REMCDImageAttachment/\(firstID.uuidString)"

		for reference in [firstID.uuidString, firstID.uuidString.lowercased(), url, "11111111-2222"] {
			#expect(try Attachment.resolve(reference, in: [owner]).attachment.id == firstID, "\(reference)")
		}
		#expect(try Attachment.resolve(url, in: [owner]).reminder == owner)
		#expect(stored(firstID).url == url)
	}

	@Test func aSharedStartOfAnIDNamesEachMatch() {
		let owners = [reminder(holding: [stored(firstID)]), reminder(holding: [stored(secondID)])]

		#expect(throws: AttachmentReferenceError.ambiguous("11111111", [firstID, secondID])) {
			try Attachment.resolve("11111111", in: owners)
		}
	}

	@Test func aShortStartAnotherKindOfURLOrANameMatchesNothing() {
		let owner = reminder(holding: [stored(firstID)])

		for reference in ["1111111", "x-apple-reminderkit://REMCDReminder/\(firstID.uuidString)", "stored.png"] {
			#expect(throws: AttachmentReferenceError.notFound(reference), "\(reference)") {
				try Attachment.resolve(reference, in: [owner])
			}
		}
	}
}

struct AttachmentOutputTests {
	private let owner = reminder(holding: [stored(firstID, file: URL(filePath: "/private/container/abc.png"))])

	private var url: String { "x-apple-reminderkit://REMCDImageAttachment/\(firstID.uuidString)" }

	private var target: AttachmentTarget { AttachmentTarget(attachment: owner.attachments[0], reminder: owner) }

	@Test func aReminderShowsEachAttachmentWithItsIDNameAndURL() throws {
		let output = ReminderOutput(lists: [work], reminders: [owner])

		let json = try output.json(owner)
		let detail = try output.detail(owner)

		let attachments = try #require(try object(json)["attachments"] as? [[String: String]])
		#expect(attachments == [["id": firstID.uuidString, "name": "abc.png", "url": url]])
		#expect(detail.contains("attachment\t\(firstID.uuidString)\tabc.png\t\(url)"))
		#expect(!json.contains("container"))
		#expect(!detail.contains("container"))
	}

	@Test func theLiveChecksReadEachAttachmentOfTheOutput() throws {
		let output = ReminderOutput(lists: [work], reminders: [owner])

		let found = try JSONDecoder().decode(ShownReminder.self, from: Data(try output.json(owner).utf8))

		#expect(found.attachments == [ShownReminder.Attachment(id: firstID.uuidString, name: "abc.png", url: url)])
		#expect(found.fields.attachments == ["abc.png"])
	}

	@Test func aPreviewShowsTheNameOfTheImageWithNoID() throws {
		let images = try SyntheticImages()
		defer { images.remove() }
		var edit = ReminderEdit()
		edit.images = [try ImageFile(path: try images.image().path)]
		let output = ReminderOutput(lists: [work], reminders: [])

		let json = try output.json(.planned(title: "Plan", list: work, parent: nil, edit: edit))

		let row = try #require(try object(json)["reminder"] as? [String: Any])
		let attachments = try #require(row["attachments"] as? [[String: Any]])
		#expect(attachments.map { $0["name"] as? String } == ["probe.png"])
		#expect(attachments.first?["id"] is NSNull)
		#expect(attachments.first?["url"] is NSNull)
		#expect(!json.contains(images.folder.lastPathComponent))
	}

	@Test func theListOfAttachmentsNamesTheReminderOfEach() throws {
		let text = AttachmentOutput.text([target])
		let json = try AttachmentOutput.json([target])

		#expect(text == "abc.png\t\(firstID.uuidString)\t\(owner.id.uuidString)\t\(url)")
		#expect(
			json == #"[{"id":"\#(firstID.uuidString)","name":"abc.png","reminderID":"\#(owner.id.uuidString)","url":"\#(url)"}]"#
		)
	}

	@Test func aChangeSaysWhatHappensToWhichAttachment() throws {
		let saved = AttachmentChange(kind: .save, dryRun: false, target: target, path: "/tmp/out/abc.png")
		let planned = AttachmentChange(kind: .delete, dryRun: true, target: target)

		let fields = ["abc.png", firstID.uuidString, owner.id.uuidString, url]
		#expect(AttachmentOutput.text(saved) == (["saved"] + fields + ["/tmp/out/abc.png"]).joined(separator: "\t"))
		#expect(AttachmentOutput.text(planned) == (["would delete"] + fields).joined(separator: "\t"))
		let row = try object(try AttachmentOutput.json(saved))
		#expect(row["change"] as? String == "save")
		#expect(row["dryRun"] as? Bool == false)
		#expect(row["path"] as? String == "/tmp/out/abc.png")
		#expect((row["attachment"] as? [String: String])?["id"] == firstID.uuidString)
		#expect(try object(try AttachmentOutput.json(planned))["path"] is NSNull)
	}
}

@Suite(.serialized)
struct AttachmentFileTests {
	private let images: SyntheticImages
	private let source: URL
	private let bytes: Data
	private let folder: URL

	init() throws {
		images = try SyntheticImages()
		source = try images.image("stored.png")
		bytes = try Data(contentsOf: source)
		folder = try images.subfolder("out")
	}

	private var attachment: Attachment { stored(firstID, size: bytes.count, file: source) }

	@Test func savesTheSameBytesUnderTheFileName() throws {
		defer { images.remove() }

		let path = try AttachmentFiles.save(attachment, to: folder.path)

		#expect(path == folder.appending(path: "stored.png").path)
		#expect(try Data(contentsOf: URL(filePath: path)) == bytes)
		#expect(try images.contents(of: folder) == ["stored.png"])
	}

	@Test func aPreviewNamesTheFileAndWritesNothing() throws {
		defer { images.remove() }

		let path = try AttachmentFiles.destination(for: attachment, in: folder.path)

		#expect(path == folder.appending(path: "stored.png").path)
		#expect(try images.contents(of: folder).isEmpty)
	}

	@Test func keepsAFileThatHasTheName() throws {
		defer { images.remove() }
		let taken = folder.appending(path: "stored.png")
		try Data("earlier".utf8).write(to: taken)

		#expect(throws: AttachmentFileError.exists(taken.path)) { try AttachmentFiles.save(attachment, to: folder.path) }
		#expect(throws: AttachmentFileError.exists(taken.path)) {
			try AttachmentFiles.destination(for: attachment, in: folder.path)
		}
		#expect(try Data(contentsOf: taken) == Data("earlier".utf8))
		#expect(try images.contents(of: folder) == ["stored.png"])
	}

	@Test func writesNothingThroughALinkThatHasTheName() throws {
		defer { images.remove() }
		let outside = images.folder.appending(path: "outside.png")
		let link = folder.appending(path: "stored.png")
		try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

		#expect(throws: AttachmentFileError.exists(link.path)) { try AttachmentFiles.save(attachment, to: folder.path) }
		#expect(!FileManager.default.fileExists(atPath: outside.path))
		#expect(try images.contents(of: folder) == ["stored.png"])
	}

	@Test func refusesAFolderThatIsMissingAFileOrALink() throws {
		defer { images.remove() }
		let missing = images.folder.appending(path: "none").path
		let link = images.folder.appending(path: "link").path
		try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: folder.path)

		#expect(throws: AttachmentFileError.folderMissing(missing)) { try AttachmentFiles.save(attachment, to: missing) }
		#expect(throws: AttachmentFileError.notAFolder(source.path)) { try AttachmentFiles.save(attachment, to: source.path) }
		#expect(throws: AttachmentFileError.linkedFolder(link)) { try AttachmentFiles.save(attachment, to: link) }
		#expect(throws: AttachmentFileError.linkedFolder(link)) { try AttachmentFiles.destination(for: attachment, in: link) }
		#expect(try images.contents(of: folder).isEmpty)
	}

	enum LinkedPath: CaseIterable {
		case ancestor, relativeAncestor, leafWithSlash, dangling, linkBeforeParent
	}

	@Test(arguments: LinkedPath.allCases)
	func writesNothingThroughALinkAnywhereInTheFolderPath(_ linked: LinkedPath) throws {
		defer { images.remove() }
		let redirected = try images.subfolder("redirected/out")
		let link = images.folder.appending(path: "link").path
		try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: redirected.deletingLastPathComponent().path)
		let dangling = images.folder.appending(path: "dangling").path
		try FileManager.default.createSymbolicLink(atPath: dangling, withDestinationPath: images.folder.appending(path: "none").path)
		let path = switch linked {
		case .ancestor: link + "/out"
		case .relativeAncestor: relative(link + "/out")
		case .leafWithSlash: link + "/"
		case .dangling: dangling + "/out"
		case .linkBeforeParent: link + "/../out"
		}

		#expect(throws: AttachmentFileError.linkedFolder(path)) { try AttachmentFiles.save(attachment, to: path) }
		#expect(throws: AttachmentFileError.linkedFolder(path)) { try AttachmentFiles.destination(for: attachment, in: path) }
		#expect(try images.contents(of: redirected).isEmpty)
		#expect(try images.contents(of: redirected.deletingLastPathComponent()) == ["out"])
		#expect(try images.contents(of: folder).isEmpty)
	}

	@Test(arguments: [false, true])
	func savesTheSameBytesByAPhysicalAbsoluteOrRelativePath(isRelative: Bool) throws {
		defer { images.remove() }
		let path = isRelative ? relative(folder.path) : folder.path + "/"

		let saved = try AttachmentFiles.save(attachment, to: path)

		#expect(try Data(contentsOf: URL(filePath: saved)) == bytes)
		#expect(try Data(contentsOf: folder.appending(path: "stored.png")) == bytes)
		#expect(try images.contents(of: folder) == ["stored.png"])
		#expect(throws: AttachmentFileError.exists(saved)) { try AttachmentFiles.save(attachment, to: path) }
		#expect(try images.contents(of: folder) == ["stored.png"])
	}

	@Test func savesThatRaceLeaveOneWholeFileAndNoPartOfAnother() throws {
		defer { images.remove() }
		let large = Data((0..<4_000_000).map { UInt8(truncatingIfNeeded: $0) })
		let attachment = stored(firstID, size: large.count, file: try images.file("large.bin", holding: large))
		let saves = OSAllocatedUnfairLock(initialState: [Result<String, any Error>]())
		let destination = folder.path

		DispatchQueue.concurrentPerform(iterations: 12) { _ in
			let save = Result { try AttachmentFiles.save(attachment, to: destination) }
			saves.withLock { $0.append(save) }
		}

		let outcomes = saves.withLock { $0 }
		let path = folder.appending(path: "large.bin").path
		#expect(outcomes.count { (try? $0.get()) == path } == 1)
		#expect(outcomes.count { outcome in
			guard case .failure(let error) = outcome else { return false }
			return error as? AttachmentFileError == .exists(path)
		} == 11)
		#expect(try images.contents(of: folder) == ["large.bin"])
		#expect(try Data(contentsOf: URL(filePath: path)) == large)
	}

	private func relative(_ absolute: String) -> String {
		let depth = URL(filePath: FileManager.default.currentDirectoryPath).pathComponents.count - 1
		return "./" + String(repeating: "../", count: depth) + absolute.dropFirst()
	}

	@Test(arguments: ["", ".", "..", "../escape.png", "a/b.png"])
	func refusesANameThatLeavesTheFolder(name: String) throws {
		defer { images.remove() }
		let hostile = Attachment(id: firstID, name: name, size: bytes.count, file: source)

		#expect(throws: AttachmentFileError.unavailable) { try AttachmentFiles.save(hostile, to: folder.path) }
		#expect(try images.contents(of: folder).isEmpty)
		#expect(!FileManager.default.fileExists(atPath: images.folder.appending(path: "escape.png").path))
	}

	@Test func aSourceThatIsMissingShortOrClosedIsNoDenialByMacOS() throws {
		defer { images.remove() }
		let link = images.folder.appending(path: "link.png")
		try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
		let closed = try images.image("closed.png")
		#expect(chmod(closed.path, 0) == 0)
		let sources: [Attachment] = [
			stored(firstID, size: bytes.count),
			stored(firstID, size: bytes.count, file: images.folder.appending(path: "gone.png")),
			stored(firstID, size: bytes.count + 1, file: source),
			stored(firstID, size: bytes.count, file: link),
			stored(firstID, size: bytes.count, file: closed),
			stored(firstID, size: 0, file: images.folder),
		]

		for attachment in sources {
			#expect(throws: AttachmentFileError.unavailable) { try AttachmentFiles.save(attachment, to: folder.path) }
		}
		#expect(try images.contents(of: folder).isEmpty)
	}

	@Test func onlyTheCodeOfAPrivacyRefusalIsADenialByMacOS() {
		defer { images.remove() }

		#expect(AttachmentFileError.reading(EPERM) == .readDenied)
		for code in [EACCES, ENOENT, EIO, ELOOP, EISDIR, EBADF, EINTR] {
			#expect(AttachmentFileError.reading(code) == .unavailable, "\(code)")
		}
	}

	@Test func leavesNoPartOfAFileInAFolderThatItCannotWrite() throws {
		defer { images.remove() }
		#expect(chmod(folder.path, 0o500) == 0)
		defer { chmod(folder.path, 0o700) }
		let path = folder.appending(path: "stored.png").path

		#expect(throws: AttachmentFileError.writeFailed(path)) { try AttachmentFiles.save(attachment, to: folder.path) }
		#expect(try images.contents(of: folder).isEmpty)
	}
}

struct AttachmentCommandTests {
	@Test(arguments: [
		(AttachmentFileError.readDenied, "attachment-read-denied", Int32(3)),
		(.unavailable, "attachment-unavailable", 4),
		(.folderMissing("/x"), "not-found", 1),
		(.notAFolder("/x"), "usage", 1),
		(.linkedFolder("/x"), "usage", 1),
		(.exists("/x"), "file-exists", 1),
		(.writeDenied("/x"), "permission-denied", 3),
		(.writeFailed("/x"), "file-error", 4),
	])
	func eachFailureOfASaveHasItsOwnCode(error: AttachmentFileError, code: String, exitCode: Int32) {
		let failure = CommandFailure(error)

		#expect(failure.code == code)
		#expect(failure.exitCode == exitCode)
		#expect(!failure.hint.isEmpty)
	}

	@Test(arguments: [
		(ImageFileError.missing("/x"), "not-found", Int32(1)),
		(.notAnImage("/x"), "usage", 1),
		(.denied("/x"), "permission-denied", 3),
		(.unreadable("/x"), "file-error", 4),
	])
	func eachFailureOfAnInputImageHasItsOwnCode(error: ImageFileError, code: String, exitCode: Int32) {
		let failure = CommandFailure(error)

		#expect(failure.code == code)
		#expect(failure.exitCode == exitCode)
		#expect(failure.message.contains("/x"))
	}

	@Test func aReferenceToNoAttachmentOrToManyNamesEach() {
		let missing = CommandFailure(AttachmentReferenceError.notFound("abc"))
		let ambiguous = CommandFailure(AttachmentReferenceError.ambiguous("11111111", [firstID, secondID]))

		#expect(missing.code == "not-found")
		#expect(missing.hint.contains("reminders attachments"))
		#expect(ambiguous.code == "ambiguous")
		#expect(ambiguous.message.contains(firstID.uuidString))
		#expect(ambiguous.message.contains(secondID.uuidString))
	}

	@Test func theLiveGateChecksEachAttachmentCommandThatWrites() {
		#expect(!WriteGate.isMutation(["attachments"]))
		#expect(!WriteGate.isMutation(["attachments", "--json"]))
		#expect(!WriteGate.isMutation(["attachments", "delete", "ID", "--dry-run"]))
		#expect(WriteGate.isMutation(["attachments", "delete", "ID"]))
		#expect(WriteGate.isMutation(["attachments", "save", "ID", "--to", "/x"]))
	}

	@Test func theHelpNamesEachAttachmentCommandAndOption() throws {
		let group = try BuiltTool.run(["help", "attachments"])
		let save = try BuiltTool.run(["help", "attachments", "save"])
		let delete = try BuiltTool.run(["help", "attachments", "delete"])

		#expect(group.status == 0)
		#expect(group.output.contains("save"))
		#expect(group.output.contains("delete"))
		#expect(save.output.contains("--to"))
		#expect(save.output.contains("--dry-run"))
		#expect(delete.output.contains("--dry-run"))
		for command in ["add", "edit"] {
			#expect(try BuiltTool.run(["help", command]).output.contains("--attach"), "\(command)")
		}
	}
}
