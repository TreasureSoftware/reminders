import Foundation
import Testing

func errorObject(of run: ToolRun) throws -> [String: String] {
	try #require(try JSONSerialization.jsonObject(with: Data(run.errorOutput.utf8)) as? [String: String], "\(run.errorOutput)")
}

func stopUnfinished(_ list: TestList) {
	do {
		try list.stopUnlessFinished()
	} catch {
		Issue.record(error, "the record of the stopped test failed")
	}
}

extension LiveListsTests {
	@Test func aDryRunOfACreateMakesNoList() throws {
		let planned = try TestList.planCreate()

		#expect(planned.change == "create")
		#expect(planned.dryRun)
		#expect(planned.list.id == nil)
		#expect(planned.list.name == TestList.name)
	}

	@Test func aListIsFoundByEachReferenceAndDeletedOnlyWithYes() throws {
		let list = try TestList.create()
		defer { stopUnfinished(list) }
		func requirePresent() throws {
			let rows = try readLists().filter { $0.id == list.id }
			try #require(rows.count == 1)
			#expect(rows[0].name == TestList.name)
			#expect(rows[0].url == list.url)
			#expect(rows[0].group == nil)
			#expect(rows[0].incompleteCount == 0)
		}
		try requirePresent()

		for arguments in [[TestList.name], [TestList.name, "--dry-run"]] {
			let repeated = try list.runWithoutChange(["lists", "create"] + arguments + ["--json"]) { $0.reportsNoChange }
			let again = try JSONDecoder().decode(WriteResult.self, from: Data(repeated.output.utf8))
			#expect(again.change == "none")
			#expect(again.list.id == list.id)
		}

		let prefix = String(list.id.prefix(8)).lowercased()
		let references = [TestList.name, list.url, String(list.url.dropLast("/contents".count)), list.id, list.id.lowercased(), prefix]
		for reference in references {
			let preview = try write(["lists", "delete", reference, "--dry-run"])
			#expect(preview.change == "delete", "\(reference)")
			#expect(preview.dryRun, "\(reference)")
			#expect(preview.list.id == list.id, "\(reference)")
			#expect(preview.removedReminderCount == 0, "\(reference)")
		}
		let preview = ["lists", "delete", list.id, "--dry-run"]
		let outputs = try [preview + ["--json"], preview + ["--format", "json"], ["lists", "--json"] + preview.dropFirst()]
			.map { try liveRun($0).output }
		#expect(Set(outputs).count == 1, "\(outputs)")
		#expect(outputs[0].hasPrefix("{\"change\":\"delete\",\"dryRun\":true,"), "\(outputs[0])")
		let text = try liveRun(["lists", "delete", list.id, "--yes", "--dry-run"])
		#expect(text.status == 0)
		#expect(text.output == "would delete\t\(TestList.name)\t-\t0\t\(list.id)\t\(list.url)\t0\n")
		try requirePresent()

		let refused = try list.runWithoutChange(["lists", "delete", TestList.name, "--json"]) {
			$0.refuses(2, code: "confirmation-required")
		}
		#expect(refused.status == 2)
		#expect(refused.output.isEmpty)
		let refusal = try errorObject(of: refused)
		#expect(refusal["error"] == "confirmation-required")
		#expect(refusal["hint"]?.contains("reminders lists delete \(list.id) --yes --json") == true)
		#expect(refusal["hint"]?.contains("reminders lists delete \(list.id) --dry-run --json") == true)
		let refusedText = try list.runWithoutChange(["lists", "delete", prefix]) { $0.refuses(2, code: nil) }
		#expect(refusedText.status == 2)
		#expect(refusedText.errorOutput.hasPrefix("Error: lists delete removes the list '\(TestList.name)'"))
		#expect(refusedText.errorOutput.contains("\nHint: "))
		let tooShort = try list.runWithoutChange(["lists", "delete", String(prefix.prefix(7)), "--json"]) {
			$0.refuses(1, code: "not-found")
		}
		#expect(tooShort.status == 1)
		#expect(try errorObject(of: tooShort)["error"] == "not-found")
		try requirePresent()

		try list.delete()

		let again = try list.runWithoutChange(["lists", "delete", list.id, "--yes", "--dry-run", "--json"]) {
			$0.refuses(1, code: "not-found")
		}
		#expect(again.status == 1)
		#expect(try errorObject(of: again)["error"] == "not-found")
	}

	@Test func anInterruptedDeleteLeavesTheListDeletedAndARetryChangesNothing() throws {
		let list = try TestList.create()
		defer { stopUnfinished(list) }
		try list.requireOwnedAndEmpty()
		let stuck = try list.startInterruptibleDelete()
		defer { stuck.discard() }

		let end = Date().addingTimeInterval(60)
		while try readLists().contains(where: { $0.id == list.id }) {
			try #require(Date() < end, "the delete did not reach Reminders")
		}
		try #require(stuck.childIsRunning, "the tool ended before the interruption")
		kill(stuck.parent, SIGINT)

		#expect(stuck.parentOutcome() == .signaled(SIGINT))
		#expect(stuck.childEnds())
		try list.acceptDeletion()
		let retry = try list.runWithoutChange(["lists", "delete", list.id, "--yes", "--dry-run", "--json"]) {
			$0.refuses(1, code: "not-found")
		}
		#expect(retry.status == 1)
		#expect(try errorObject(of: retry)["error"] == "not-found")
		try list.delete()
	}
}
