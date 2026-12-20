import Foundation
import Testing

private let mine = "AAAAAAAA-0000-4000-8000-000000000001"
private let second = "AAAAAAAA-0000-4000-8000-000000000002"
private let foreign = "BBBBBBBB-0000-4000-8000-000000000001"
private let absent = "00000000-0000-4000-8000-000000000000"
private let folder = "/synthetic/folder"

private func url(_ id: String) -> String {
	"x-apple-reminderkit://REMCDImageAttachment/\(id)"
}

private func attachment(_ id: String, _ name: String = "stored.png") -> ShownReminder.Attachment {
	ShownReminder.Attachment(id: id, name: name, url: url(id))
}

private func reminder(
	_ id: String,
	_ attachments: [ShownReminder.Attachment] = [],
	due: String? = nil,
	notes: String? = nil,
	title: String = "reminders test image"
) -> ShownReminder {
	ShownReminder(
		attachments: attachments,
		completed: false,
		due: due,
		flagged: false,
		id: id,
		link: nil,
		list: ShownReminder.List(id: "list", name: "reminders test", url: "url"),
		location: nil,
		notes: notes,
		parentID: nil,
		priority: "none",
		repeatRule: nil,
		section: nil,
		subtaskIDs: [],
		tags: [],
		title: title,
		url: nil
	)
}

private func members(_ reminders: ShownReminder...) -> [String: ShownReminder] {
	Dictionary(uniqueKeysWithValues: reminders.map { ($0.id ?? "", $0) })
}

private func row(_ id: String, on reminderID: String = "r", _ name: String = "stored.png") -> ShownAttachmentRow {
	ShownAttachmentRow(id: id, name: name, reminderID: reminderID, url: url(id))
}

private func evidence(
	listed: [ShownAttachmentRow] = [row(mine), row(foreign, on: "other")],
	owned: [String: ShownReminder] = members(reminder("r", [attachment(mine)])),
	outside: Set<String> = [foreign]
) -> () throws -> AttachmentEvidence {
	{ AttachmentEvidence(listed: listed, owned: owned, outside: outside) }
}

private func command(_ verb: String, _ reference: String, preview: Bool = false) -> [String] {
	let target = verb == "save" ? ["--to", folder] : []
	return ["attachments", verb, reference] + target + (preview ? ["--dry-run"] : []) + ["--json"]
}

enum UnownedTarget: CaseIterable {
	case collision, wrongOwner, outsideOnly, existedBefore, renamed, gone, recordedTwice

	var proof: () throws -> AttachmentEvidence {
		switch self {
		case .collision: evidence(listed: [row(mine), row(mine, on: "other")])
		case .wrongOwner: evidence(listed: [row(mine, on: "other")])
		case .outsideOnly: evidence(owned: members(reminder("r")))
		case .existedBefore: evidence(outside: [mine])
		case .renamed: evidence(listed: [row(mine, "other.png")])
		case .gone: evidence(listed: [])
		case .recordedTwice:
			evidence(owned: members(reminder("r", [attachment(mine)]), reminder("s", [attachment(mine)])))
		}
	}
}

struct AttachmentWriteGuardTests {
	@Test(arguments: ["save", "delete"], [false, true])
	func letsTheExactOwnedAttachmentThrough(verb: String, preview: Bool) throws {
		let gate = WriteGate()

		try gate.authorize(command(verb, mine, preview: preview), revalidate: {}, attachment: evidence())

		#expect(!gate.isStopped)
	}

	@Test(arguments: [["attachments"], ["attachments", "--json"], ["attachments", "--format", "json"]])
	func letsTheListingThroughWithNoProof(arguments: [String]) throws {
		let gate = WriteGate()

		try gate.authorize(arguments, revalidate: {})

		#expect(!gate.isStopped)
	}

	@Test(arguments: ["save", "delete"], [false, true])
	func refusesAnAttachmentCommandWithNoProof(verb: String, preview: Bool) {
		let gate = WriteGate()

		#expect(throws: OwnershipRefusal.attachmentUnproven) {
			try gate.authorize(command(verb, mine, preview: preview), revalidate: {})
		}
		#expect(gate.isStopped)
	}

	@Test(arguments: ["save", "delete"], UnownedTarget.allCases)
	func refusesAReferenceThatIsNotOneOwnedAttachment(verb: String, target: UnownedTarget) {
		let gate = WriteGate()

		#expect(throws: OwnershipRefusal.attachmentReference) {
			try gate.authorize(command(verb, mine), revalidate: {}, attachment: target.proof)
		}
		#expect(gate.isStopped)
	}

	@Test(arguments: ["save", "delete"], [absent, foreign])
	func refusesAWriteOfAnAbsentOrOutsideReference(verb: String, reference: String) {
		let gate = WriteGate()

		#expect(throws: OwnershipRefusal.attachmentReference) {
			try gate.authorize(command(verb, reference), revalidate: {}, attachment: evidence())
		}
		#expect(gate.isStopped)
	}

	@Test(arguments: ["save", "delete"])
	func letsAPreviewOfAnAbsentReferenceThroughAndRefusesAnOutsideOne(verb: String) throws {
		let gate = WriteGate()

		try gate.authorize(command(verb, absent, preview: true), revalidate: {}, attachment: evidence())
		#expect(!gate.isStopped)
		#expect(throws: OwnershipRefusal.attachmentReference) {
			try gate.authorize(command(verb, foreign, preview: true), revalidate: {}, attachment: evidence())
		}
		#expect(gate.isStopped)
	}

	@Test(arguments: [
		["attachments", "delete", String(mine.prefix(8))],
		["attachments", "delete", url(mine)],
		["attachments", "delete", mine, foreign],
		["attachments", "delete"],
		["attachments", "--json", "delete", mine],
		["attachments", "save", mine],
		["attachments", "save", "--to", folder, mine],
		["attachments", "save", mine, "--to=\(folder)"],
		["attachments", "purge", mine],
	])
	func refusesAShortReferenceOrAnotherForm(arguments: [String]) {
		let gate = WriteGate()

		#expect(throws: OwnershipRefusal.self) {
			try gate.authorize(arguments, revalidate: {}, attachment: evidence())
		}
		#expect(gate.isStopped)
	}

	@Test func readsNoProofAfterARevalidationThatFails() {
		let gate = WriteGate()
		var reads = 0

		#expect(throws: OwnershipRefusal.reminderContent) {
			try gate.authorize(command("delete", mine), revalidate: { throw OwnershipRefusal.reminderContent }) {
				reads += 1
				return try evidence()()
			}
		}
		#expect(reads == 0)
	}
}

struct AttachmentChangeProofTests {
	private let before = members(reminder("r", [attachment(mine)]), reminder("s"))

	private func require(_ after: [String: ShownReminder], _ edit: AttachmentEdit) throws {
		try OwnedReminders.require(after, follows: before, applying: edit, to: "r", outside: [foreign])
	}

	@Test func acceptsExactlyTheIntendedAttachmentChange() throws {
		try require(members(reminder("r", [attachment(mine), attachment(second)]), reminder("s")), .attaching(1))
		try require(members(reminder("r"), reminder("s")), .removing(mine))
	}

	@Test func refusesAChangedDueDateBesideTheIntendedChange() {
		let attached = reminder("r", [attachment(mine), attachment(second)], due: "2030-01-01")

		#expect(throws: OwnershipRefusal.reminderContent) {
			try require(members(attached, reminder("s")), .attaching(1))
		}
		#expect(throws: OwnershipRefusal.reminderContent) {
			try require(members(reminder("r", due: "2030-01-01"), reminder("s")), .removing(mine))
		}
	}

	@Test func refusesAChangeOfAnotherReminder() {
		#expect(throws: OwnershipRefusal.reminderContent) {
			try require(members(reminder("r"), reminder("s", notes: "synthetic")), .removing(mine))
		}
	}

	@Test(arguments: [
		[attachment(mine)],
		[attachment(second)],
		[attachment(mine, "other.png"), attachment(second)],
		[attachment(mine), attachment(foreign)],
		[attachment(mine), attachment(second), attachment(absent)],
		[attachment(mine), ShownReminder.Attachment(id: nil, name: "stored.png", url: nil)],
	])
	func refusesAnAttachThatIsNotOneNewAttachment(attachments: [ShownReminder.Attachment]) {
		#expect(throws: OwnershipRefusal.attachmentChange) {
			try require(members(reminder("r", attachments), reminder("s")), .attaching(1))
		}
	}

	@Test func refusesARemovalThatKeepsOrAddsAnAttachment() {
		for attachments in [[attachment(mine)], [attachment(second)]] {
			#expect(throws: OwnershipRefusal.attachmentChange) {
				try require(members(reminder("r", attachments), reminder("s")), .removing(mine))
			}
		}
		#expect(throws: OwnershipRefusal.attachmentChange) {
			try require(members(reminder("r", [attachment(mine)]), reminder("s")), .removing(second))
		}
	}

	@Test(arguments: [false, true])
	func onlyAProvenChangeReplacesTheBaselineAndSettles(isProven: Bool) throws {
		let ledgerFolder = URL.temporaryDirectory.appending(path: "reminders-ledger-\(UUID().uuidString)")
		defer { try? FileManager.default.removeItem(at: ledgerFolder) }
		let gate = WriteGate()
		var baseline = before
		let after = members(reminder("r", due: isProven ? nil : "2030-01-01"), reminder("s"))
		do {
			let ledger = try Ledger(folder: ledgerFolder)
			try ledger.intend(kind: "attachment")
			_ = try? ledger.accept("done", stopping: gate) {
				try require(after, .removing(mine))
				baseline = after
			}
		}

		#expect(baseline == (isProven ? after : before))
		#expect(gate.isStopped == !isProven)
		#expect(try Ledger(folder: ledgerFolder).entries.map(\.outcome) == [isProven ? "done" : nil])
	}
}

struct AddedReminderTests {
	private let arguments = [
		"add", "reminders test image", "--list", "list", "--attach", "first.png", "--notes", "synthetic note",
	]

	private func require(_ made: ShownReminder) throws {
		try AddedReminder.require(made, matches: arguments, known: [foreign])
	}

	@Test func acceptsTheReminderThatTheArgumentsName() throws {
		try require(reminder("n", [attachment(mine)], notes: "synthetic note"))
	}

	@Test func refusesAnotherFieldOrAttachmentSet() {
		for made in [
			reminder("n", [attachment(mine)], due: "2030-01-01", notes: "synthetic note"),
			reminder("n", [attachment(mine)]),
			reminder("n", [attachment(mine)], notes: "synthetic note", title: "reminders test other"),
		] {
			#expect(throws: OwnershipRefusal.reminderContent) { try require(made) }
		}
		for attachments in [[], [attachment(foreign)], [attachment(mine), attachment(second)]] {
			#expect(throws: OwnershipRefusal.attachmentChange) {
				try require(reminder("n", attachments, notes: "synthetic note"))
			}
		}
	}

	@Test func refusesAnOptionThatItCannotProve() {
		#expect(throws: OwnershipRefusal.ambiguousFixture) {
			try AddedReminder.require(
				reminder("n", [attachment(mine)]),
				matches: ["add", "reminders test image", "--list", "list", "--attach=first.png"],
				known: []
			)
		}
	}
}

struct NoChangeRunTests {
	@Test(arguments: [
		["attachments", "delete", absent, "--json"], ["complete", "a", absent], ["delete", "a"], ["uncomplete", "a"],
		["lists", "delete", "x", "--yes"], ["templates", "delete", "x", "--yes", "--json"],
	])
	func refusesACommandThatCanRemove(arguments: [String]) {
		let gate = WriteGate()

		#expect(throws: OwnershipRefusal.destructiveProbe) { try gate.refuseRemoval(arguments) }
		#expect(gate.isStopped)
	}

	@Test(arguments: [
		["attachments", "save", mine, "--to", folder], ["attachments", "delete", absent, "--dry-run"],
		["lists", "delete", "x"], ["lists", "delete", "x", "--yes", "--dry-run"], ["edit", "a", "--no-due"],
	])
	func letsACommandThatCannotRemoveThrough(arguments: [String]) throws {
		let gate = WriteGate()

		try gate.refuseRemoval(arguments)

		#expect(!gate.isStopped)
	}
}

struct ExpectedOutcomeTests {
	private func run(_ status: Int32, output: String = "", error: String = "") -> ToolRun {
		ToolRun(status: status, reason: .exit, output: output, errorOutput: error)
	}

	@Test func matchesOnlyTheNamedRefusal() {
		let refused = run(1, error: #"{"error":"not-found"}"#)

		#expect(refused.refuses(1, code: "not-found"))
		#expect(refused.refuses(1, code: nil))
		#expect(!refused.refuses(2, code: "not-found"))
		#expect(!refused.refuses(1, code: "usage"))
		#expect(!run(1, output: "synthetic", error: #"{"error":"not-found"}"#).refuses(1, code: "not-found"))
		#expect(!run(1, error: "synthetic").refuses(1, code: "not-found"))
	}

	@Test func readsNoChangeOnlyFromASuccessfulResult() {
		#expect(run(0, output: #"{"change":"none"}"#).reportsNoChange)
		#expect(!run(0, output: #"{"change":"delete"}"#).reportsNoChange)
		#expect(!run(1, output: #"{"change":"none"}"#).reportsNoChange)
		#expect(!run(0).reportsNoChange)
	}
}

struct SyntheticCleanupTests {
	@Test(arguments: [(true, false), (false, false), (true, true)])
	func removesTheFilesOnlyAfterAFinishedRunWithNoStop(done: Bool, stopped: Bool) throws {
		let images = try SyntheticImages()
		defer { images.remove() }
		_ = try images.image()
		let gate = WriteGate()
		if stopped {
			gate.stop()
		}

		let outstanding = images.finish(done: done, gate: gate)

		let isClean = done && !stopped
		#expect(outstanding == (isClean ? 0 : 1))
		#expect(FileManager.default.fileExists(atPath: images.folder.path) == !isClean)
	}
}

struct AttachmentPreviewTests {
	@Test func aSavePreviewReadsNoSourceAndWritesNoFile() throws {
		let images = try SyntheticImages()
		defer { images.remove() }
		let target = try images.subfolder("saved")
		let source = images.folder.appending(path: "missing.png")
		let attachment = Attachment(id: UUID(), name: "stored.png", size: 1, file: source)

		let path = try AttachmentFiles.destination(for: attachment, in: target.path)

		#expect(path == target.appending(path: "stored.png").path)
		#expect(try images.contents(of: target).isEmpty)
	}
}
