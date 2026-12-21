import Foundation

struct CommandFailure: Error {
	let code: String
	let exitCode: Int32
	let message: String
	let hint: String

	private static let settingHint = "Allow reminders in System Settings > Privacy & Security > Reminders, then run the command again."

	init(code: String, exitCode: Int32, message: String, hint: String) {
		self.code = code
		self.exitCode = exitCode
		self.message = message
		self.hint = hint
	}

	static func usage(_ message: String, hint: String) -> CommandFailure {
		CommandFailure(code: "usage", exitCode: 1, message: message, hint: hint)
	}

	static func notFound(_ message: String, hint: String) -> CommandFailure {
		CommandFailure(code: "not-found", exitCode: 1, message: message, hint: hint)
	}

	static func ambiguous(_ message: String, hint: String) -> CommandFailure {
		CommandFailure(code: "ambiguous", exitCode: 1, message: message, hint: hint)
	}

	init(_ error: any Error) {
		switch error {
		case let failure as CommandFailure:
			self = failure
		case ListReferenceError.notFound(let reference):
			self = .notFound("No list matches '\(reference)'.", hint: "Run 'reminders lists' to see each list with its ID and URL.")
		case ListReferenceError.ambiguous(let reference, let lists):
			let matches = lists.map { list in
				list.id.uuidString + (list.group.map { " (group \(ListOutput.singleLine($0.name)))" } ?? "")
			}
			self = .ambiguous(
				"'\(reference)' matches \(lists.count) lists: \(matches.joined(separator: ", ")).",
				hint: "Use the full ID or the URL of one list, from 'reminders lists'."
			)
		case OpenReferenceError.notFound(let reference):
			self = .notFound(
				"No object or built-in list matches '\(reference)'.",
				hint: "Run 'reminders lists', 'groups', 'sections', 'smart-lists', 'tags' or 'show LIST' to see each ID and URL."
			)
		case OpenReferenceError.ambiguous(let reference, let matches, let builtInURL):
			let found = ListOutput.singleLine(matches.joined(separator: ", "))
			self = .ambiguous(
				"'\(reference)' matches \(builtInURL == nil ? "" : "a built-in list and ")\(found).",
				hint: builtInURL.map { "Use \($0) for the built-in list, or the full ID of the other one." }
					?? "Use the full ID or the URL of one of them, or #NAME for a tag."
			)
		case ReminderReferenceError.notFound(let reference):
			self = .notFound("No reminder matches '\(reference)'.", hint: "Run 'reminders show LIST' to see each reminder with its ID and URL.")
		case ReminderReferenceError.noListOrReminder(let reference):
			self = .notFound(
				"No list, smart list or reminder matches '\(reference)'.",
				hint: "Run 'reminders lists' or 'reminders smart-lists' to see each one, and 'reminders show LIST' to see each reminder."
			)
		case ReminderReferenceError.ambiguous(let reference, let reminders):
			let matches = reminders.map(\.id.uuidString).joined(separator: ", ")
			self = .ambiguous(
				"'\(reference)' matches \(reminders.count) reminders: \(matches).",
				hint: "Use the full ID or the URL of one reminder, from 'reminders show LIST'."
			)
		case ReminderReferenceError.ambiguousListOrReminder(let reference, let ids):
			let matches = ids.map(\.uuidString).joined(separator: ", ")
			self = .ambiguous(
				"'\(reference)' matches more than one list, smart list or reminder: \(matches).",
				hint: "Use the full ID or the URL of one of them."
			)
		case ReminderReferenceError.ambiguousWithBuiltIn(let reference, let builtIn, let ids):
			let matches = ids.map(\.uuidString).joined(separator: ", ")
			self = .ambiguous(
				"'\(reference)' is a built-in list and also matches: \(matches).",
				hint: "Use \(builtIn.url) for the built-in list, or the full ID of the other one."
			)
		case SmartListReferenceError.notFound(let reference):
			self = .notFound("No smart list matches '\(reference)'.", hint: "Run 'reminders smart-lists' to see each smart list with its ID and URL.")
		case SmartListReferenceError.ambiguous(let reference, let smartLists):
			let matches = smartLists.map(\.id.uuidString).joined(separator: ", ")
			self = .ambiguous(
				"'\(reference)' matches \(smartLists.count) smart lists: \(matches).",
				hint: "Use the full ID or the URL of one smart list, from 'reminders smart-lists'."
			)
		case SmartListError.unreadableFilter(let smartList):
			code = "unsupported-filter"
			exitCode = 4
			message = "reminders cannot read a filter of the smart list '\(ListOutput.singleLine(smartList.name))'."
			hint = "Open it in Reminders: \(smartList.url)"
		case SmartListError.nameTaken(let smartList):
			self = .usage("A smart list with this name exists with another filter. Nothing was changed.", hint: "reminders smart-lists delete \(smartList.id.uuidString) --dry-run, or use another name.")
		case TemplateReferenceError.notFound(let reference):
			self = .notFound("No template matches '\(reference)'.", hint: "Run 'reminders templates' to see each template with its ID.")
		case TemplateReferenceError.ambiguous(let reference, let templates):
			let matches = templates.map(\.id.uuidString).joined(separator: ", ")
			self = .ambiguous("'\(reference)' matches \(templates.count) templates: \(matches).", hint: "Use the full ID of one template, from 'reminders templates'.")
		case TagReferenceError.notFound(let reference):
			self = .notFound("No tag matches '\(reference)'.", hint: "Run 'reminders tags' to see each tag with its ID and URL.")
		case TagReferenceError.ambiguous(let reference, let tags):
			let matches = tags.map { tag in
				"#\(ListOutput.singleLine(tag.name))" + (tag.id.map { " (\($0.uuidString))" } ?? "")
			}
			self = .ambiguous(
				"'\(reference)' matches \(tags.count) tags: \(matches.joined(separator: ", ")).",
				hint: "Use the full ID of one tag, from 'reminders tags', or #NAME for the tag with that name."
			)
		case ReminderPlacementError.parentIsSubtask(let subtask):
			self = .usage("A subtask cannot have subtasks.", hint: "Use the parent of that subtask: reminders add TITLE --parent \(subtask.parentID?.uuidString ?? "REMINDER")")
		case ReminderPlacementError.parentInAnotherList(let list):
			self = .usage(
				"The parent is in the list '\(ListOutput.singleLine(list.name))', not in the list that --list names.",
				hint: "Leave out --list: a subtask goes into the list of its parent."
			)
		case ReminderPlacementError.sectionInAnotherList(let list):
			self = .usage("The section is in the list '\(ListOutput.singleLine(list.name))'.", hint: "Name that list: --list \(list.id.uuidString)")
		case ReminderPlacementError.parentIsItself:
			self = .usage("A reminder cannot be its own subtask.", hint: "Name another reminder with --parent, from 'reminders show LIST'.")
		case ReminderPlacementError.parentHasSubtasks(let reminder):
			self = .usage(
				"A subtask cannot have subtasks, and this reminder has subtasks.",
				hint: "Move its subtasks first. 'reminders show \(reminder.id.uuidString)' prints the reminder."
			)
		case ReminderEditError.repeatNeedsDueDate:
			self = .usage("A repeat rule needs a due date.", hint: "Set the due date in the same command: --due YYYY-MM-DD")
		case ReminderEditError.dueDateNeededByRepeat:
			self = .usage("The reminder repeats, and a repeat rule needs a due date.", hint: "Remove the repeat rule also: --no-due --no-repeat")
		case ReminderCompletionError.repeatingWithAttachment(let reminder):
			self = CommandFailure(
				code: "unsupported-completion",
				exitCode: 4,
				message: "The reminder \(reminder.id.uuidString) repeats and has an attachment. Reminders refuses this tool the copy of the attachment into the completed occurrence, so it cannot complete the reminder. Nothing was changed.",
				hint: "Complete it in the Reminders app, or run 'reminders attachments delete ATTACHMENT' to remove the attachment first. 'reminders attachments' prints each attachment with its ID."
			)
		case ContainerReferenceError.groupNotFound(let reference):
			self = .notFound("No group matches '\(reference)'.", hint: "Run 'reminders groups' to see each group with its ID and URL.")
		case ContainerReferenceError.sectionNotFound(let reference):
			self = .notFound("No section matches '\(reference)'.", hint: "Run 'reminders sections' to see each section with its ID and URL.")
		case ContainerReferenceError.ambiguousGroup(let reference, let groups):
			let matches = groups.map(\.id.uuidString).joined(separator: ", ")
			self = .ambiguous("'\(reference)' matches \(groups.count) groups: \(matches).", hint: "Use the full ID or the URL of one group, from 'reminders groups'.")
		case ContainerReferenceError.ambiguousSection(let reference, let sections):
			let matches = sections.map(\.id.uuidString).joined(separator: ", ")
			self = .ambiguous("'\(reference)' matches \(sections.count) sections: \(matches).", hint: "Use the full ID or the URL of one section, from 'reminders sections'.")
		case ListPlacementError.inAnotherGroup(let list, let group):
			self = .usage(
				"The list '\(ListOutput.singleLine(list.name))' exists and is not in the group '\(ListOutput.singleLine(group.name))'. Nothing was changed.",
				hint: "reminders lists edit \(list.id.uuidString) --group \(group.id.uuidString)"
			)
		case AttachmentReferenceError.notFound(let reference):
			self = .notFound("No attachment matches '\(reference)'.", hint: "Run 'reminders attachments' to see each attachment with its ID and URL.")
		case AttachmentReferenceError.ambiguous(let reference, let ids):
			let matches = ids.map(\.uuidString).joined(separator: ", ")
			self = .ambiguous(
				"'\(reference)' matches \(ids.count) attachments: \(matches).",
				hint: "Use the full ID or the URL of one attachment, from 'reminders attachments'."
			)
		case let failure as ImageFileError:
			self = Self.inputImage(failure)
		case let failure as AttachmentFileError:
			self = Self.attachmentFile(failure)
		case let change as UnconfirmedChange:
			code = "unconfirmed-change"
			exitCode = 4
			message = "Reminders did not confirm the change: \(change.detail)"
			hint = "Run 'reminders lists', 'reminders groups', 'reminders templates' or 'reminders show LIST' to see the current state before you run the command again."
		case RemindersAccessError.denied:
			code = "permission-denied"
			exitCode = 3
			message = "reminders does not have the Reminders permission with full access."
			hint = Self.settingHint
		case RemindersAccessError.unanswered:
			code = "permission-unanswered"
			exitCode = 3
			message = "The request for the Reminders permission got no answer in \(Int(RemindersAccess.answerDeadline)) seconds."
			hint = Self.settingHint
		case SelectionError.accessibilityMissing:
			code = "permission-denied"
			exitCode = 3
			message = "reminders does not have the Accessibility permission."
			hint = "Allow reminders in System Settings > Privacy & Security > Accessibility, then run the command again."
		case SelectionError.clipboardDenied:
			code = "permission-denied"
			exitCode = 3
			message = "reminders is not allowed to read the clipboard."
			hint = "Allow reminders in System Settings > Privacy & Security > Paste from Other Apps, then run the command again."
		case SelectionError.noReminderSelected:
			self = .notFound(
				"No reminder is selected in Reminders.",
				hint: "Click one reminder in Reminders, outside its title, so that the reminder list has the focus, then run 'reminders selection' again."
			)
		case SelectionError.screenLocked:
			code = "reminders-error"
			exitCode = 4
			message = "The screen is locked, so the selection in Reminders cannot be read."
			hint = "Unlock the screen, then run 'reminders selection' again."
		case SelectionError.clipboardChanged:
			code = "clipboard-changed"
			exitCode = 4
			message = "The clipboard changed, but not by a copy of a reminder, so it was left as it is."
			hint = "Run 'reminders selection' again. If you need your earlier content, copy it again."
		case SelectionError.severalReminders(let count):
			self = .ambiguous("\(count) reminders are selected in Reminders.", hint: "Select only one reminder, then run 'reminders selection' again.")
		case SelectionError.clipboardNotSaveable:
			code = "clipboard-not-safe"
			exitCode = 4
			message = "The clipboard has content that cannot be saved and put back, so nothing was copied."
			hint = "Copy some plain text, then run 'reminders selection' again."
		case SelectionError.clipboardNotRestored:
			code = "clipboard-not-restored"
			exitCode = 4
			message = "The earlier content of the clipboard could not be put back."
			hint = "Copy it again from where you got it."
		case SelectionError.unreadableCopy:
			code = "reminders-error"
			exitCode = 4
			message = "The copy from Reminders does not name a reminder in a known form."
			hint = "Select one reminder in Reminders and run the command again. A new version of Reminders can use a form that this tool does not know."
		case SelectionError.copyNotSent:
			code = "reminders-error"
			exitCode = 4
			message = "The Copy command could not be sent to Reminders."
			hint = "Run the command again. If it fails again, quit Reminders and open it again."
		case SelectionError.copyNotReceived:
			code = "reminders-error"
			exitCode = 4
			message = "The Copy did not reach Reminders, so nothing was copied."
			hint = "Run 'reminders selection' again. If it fails again, quit Reminders and open it again."
		default:
			code = "reminders-error"
			exitCode = 4
			let detail = (error as? ReminderStoreError)?.detail ?? (error as? RestartError)?.detail ?? error.localizedDescription
			message = "Reminders failed: \(detail)"
			hint = "Run the command again. If it fails again, open the Reminders app and check that it shows your lists."
		}
	}

	private static func inputImage(_ error: ImageFileError) -> CommandFailure {
		switch error {
		case .missing(let path):
			notFound(
				"No file is at '\(path)', so nothing was changed.",
				hint: "Give --attach the path of an image file."
			)
		case .notAnImage(let path):
			usage(
				"'\(path)' is not a whole image file, so nothing was changed.",
				hint: "Give --attach an image file, such as a PNG or a JPEG."
			)
		case .denied(let path):
			CommandFailure(
				code: "permission-denied",
				exitCode: 3,
				message: "macOS denied the read of '\(path)', so nothing was changed.",
				hint: "Copy the image to a folder that reminders can read, then run the command again."
			)
		case .unreadable(let path):
			CommandFailure(
				code: "file-error",
				exitCode: 4,
				message: "'\(path)' could not be read, so nothing was changed.",
				hint: "Check that you can open the file, then run the command again."
			)
		}
	}

	private static func attachmentFile(_ error: AttachmentFileError) -> CommandFailure {
		switch error {
		case .readDenied:
			CommandFailure(
				code: "attachment-read-denied",
				exitCode: 3,
				message: "macOS denied the read of the attachment file, so nothing was saved.",
				hint: "Open the reminder in Reminders to see the image."
			)
		case .unavailable:
			CommandFailure(
				code: "attachment-unavailable",
				exitCode: 4,
				message: "The attachment file is missing or not whole, so nothing was saved.",
				hint: "Open the reminder in Reminders, wait until the image shows, then run the command again."
			)
		case .folderMissing(let path):
			notFound(
				"No folder is at '\(path)', so nothing was saved.",
				hint: "Create the folder, then run the command again."
			)
		case .notAFolder(let path):
			usage(
				"'\(path)' is not a folder, so nothing was saved.",
				hint: "Give --to the path of a folder."
			)
		case .linkedFolder(let path):
			usage(
				"'\(path)' goes through a link, so nothing was saved.",
				hint: "Give --to the physical path of the folder, which 'cd FOLDER && pwd -P' prints. On macOS, /tmp and /var are links to /private/tmp and /private/var."
			)
		case .exists(let path):
			CommandFailure(
				code: "file-exists",
				exitCode: 1,
				message: "'\(path)' exists, so nothing was saved.",
				hint: "Give --to another folder."
			)
		case .writeDenied(let path):
			CommandFailure(
				code: "permission-denied",
				exitCode: 3,
				message: "macOS denied the write of '\(path)', so nothing was saved.",
				hint: "Give --to a folder that reminders can write."
			)
		case .writeFailed(let path):
			CommandFailure(
				code: "file-error",
				exitCode: 4,
				message: "'\(path)' could not be written, so nothing was saved.",
				hint: "Check that you can write to the folder and that the disk has space."
			)
		}
	}

	func report(asJSON: Bool) {
		let line = (asJSON ? try? json() : nil) ?? text()
		FileHandle.standardError.write(Data("\(line)\n".utf8))
	}

	func text() -> String {
		"Error: \(message)\nHint: \(hint)"
	}

	func json() throws -> String {
		try ListOutput.encoded(["error": code, "message": message, "hint": hint])
	}
}
