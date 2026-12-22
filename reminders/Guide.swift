import ArgumentParser

struct Skill: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print the guide for agents.",
		subcommands: [PrintGuide.self]
	)

	struct PrintGuide: ParsableCommand {
		static let configuration = CommandConfiguration(
			commandName: "show",
			abstract: "Print the guide: each command, option, JSON field, exit code and URL form."
		)

		@OptionGroup var output: OutputOptions

		func run() throws {
			try output.reporting {
				print(output.wantsJSON ? try ListOutput.encoded(["guide": guide]) : guide)
			}
		}
	}
}

private let guide = """
# reminders: guide for agents

reminders reads and changes Apple Reminders on this Mac. This guide is part of the binary, so it describes this version.

## Rules for agents

- Add --json when you read output. --format json does the same.
- Use IDs from the output. A name can match more than one object.
- Add --dry-run to a command that writes, to see the change first.
- A delete of a list, group, section, tag, smart list or template needs --yes.
- The tool never waits for input from the keyboard.
- Results go to standard output. Errors go to standard error.
- Add --help to a command to print its help. "reminders help COMMAND" does the same.
- "reminders" with no arguments prints a short help.
- "reminders --version" prints the version.

## Permissions

- macOS asks for the Reminders permission for reminders itself. Full access is necessary.
- The command waits 60 seconds for the answer.
- "reminders selection" also needs the Accessibility permission.
- After exit code 3, ask the person at the Mac to allow the permission in System Settings > Privacy & Security.

## Name an object

- Reminder: ID or URL. A title does not name a reminder.
- List, group, section, smart list: exact name, ID or URL.
- Tag: name, #name, ID or URL. The case of the letters does not matter.
- Template: exact name or ID. A template has no URL.
- Attachment: ID or URL.
- The first 8 or more characters of an ID work when only one object matches.
- If a name matches more than one object, the error gives each ID.
- Put a name that has spaces in quotes. Put a URL or #name in quotes.

## Exit codes

- 0: success. A read that finds nothing also gives 0.
- 1: a wrong command, or a missing or ambiguous object.
- 2: a delete without --yes. Nothing was deleted.
- 3: a missing permission, or an attachment file that macOS does not let reminders read.
- 4: an error of Reminders or of a file, or a change that a new read does not confirm.

With --json, an error is one JSON object with the fields error, message and hint. The field error is one of: usage, not-found, ambiguous, confirmation-required, permission-denied, permission-unanswered, unconfirmed-change, reminders-error, unsupported-filter, clipboard-changed, clipboard-not-safe, clipboard-not-restored, file-error, file-exists, attachment-read-denied, attachment-unavailable.

After unconfirmed-change, read the current state before you run the command again.

## Commands

The examples run from top to bottom. They write only to objects that they create, and the last part deletes these objects. Before you start, make sure that no list, group, smart list, template or tag has a name from the examples. Replace REMINDER, SUBTASK and ATTACHMENT with IDs from the output.

### Groups and lists

reminders groups
  Prints each list group with its lists.
  Example: reminders groups --json

reminders groups create NAME [--dry-run]
  A group that has this name stays as it is.
  Example: reminders groups create "reminders test group"

reminders lists
  Prints each list with its group and its count of incomplete reminders.
  Example: reminders lists --json

reminders lists create NAME [--group GROUP] [--template TEMPLATE] [--dry-run]
  A list that has this name stays as it is. --template gives the new list the sections and reminders of a template.
  Example: reminders lists create "reminders test" --group "reminders test group"

reminders lists edit LIST [--name NAME] [--group GROUP] [--no-group] [--dry-run]
  Changes the name or the group of a list.
  Example: reminders lists edit "reminders test" --no-group

reminders groups edit GROUP --name NAME [--dry-run]
  Changes the name of a group.
  Example: reminders groups edit "reminders test group" --name "reminders test folder"

### Sections

reminders sections [--list LIST]
  Prints each section of a list, or of all lists.
  Example: reminders sections --list "reminders test"

reminders sections create NAME --list LIST [--dry-run]
  A section that has this name stays as it is.
  Example: reminders sections create "reminders test part" --list "reminders test"

reminders sections edit SECTION --name NAME [--list LIST] [--dry-run]
  Use --list when the name is in more than one list.
  Example: reminders sections edit "reminders test part" --name "reminders test section" --list "reminders test"

### Add and change reminders

Field options of add and edit:

- --notes TEXT: the notes.
- --url ADDRESS: a web address that the reminder holds.
- --priority none, low, medium or high.
- --flagged: set the flag.
- --due DATE: YYYY-MM-DD, YYYY-MM-DDTHH:MM, today or tomorrow.
- --repeat daily, weekly, monthly or yearly. A repeat rule needs a due date.
- --repeat-every N: the number of days, weeks, months or years between two repeats.
- --location LATITUDE,LONGITUDE with --arriving or --leaving: a location alert.
- --attach FILE: attach an image file. Repeat it for more images.

reminders add TITLE [--list LIST] [--section SECTION] [--parent REMINDER] [--tag TAG] [field options] [--dry-run]
  With no --list, --section or --parent, the reminder goes to the default list. --parent makes a subtask. A subtask cannot have subtasks. Repeat --tag for more tags.
  Example: reminders add "Buy milk" --list "reminders test" --section "reminders test section" --tag reminderstest --due tomorrow --priority high --flagged --notes "Two liters" --url https://example.com
  Example: reminders add "Oat milk" --parent REMINDER
  Example: reminders add "Pay rent" --list "reminders test" --due 2026-12-24T09:00 --repeat monthly --repeat-every 1 --location 37.3349,-122.0090 --arriving

reminders edit REMINDER [--title TEXT] [field options] [--add-tag TAG] [--remove-tag TAG] [--no-notes] [--no-url] [--no-priority] [--no-flagged] [--no-due] [--no-repeat] [--no-location] [--dry-run]
  Changes only the fields that the options name. Each --no option removes one field.
  Example: reminders edit REMINDER --title "Buy whole milk" --add-tag reminderstestextra --no-url

reminders move REMINDER [--list LIST] [--section SECTION] [--parent REMINDER] [--dry-run]
  Moves a reminder. Its fields stay.
  Example: reminders move SUBTASK --list "reminders test"

reminders complete REMINDER... [--dry-run]
  A repeating reminder moves to its next due date and leaves a completed copy. Run the command again only to complete the next one.
  Example: reminders complete SUBTASK

reminders uncomplete REMINDER... [--dry-run]
  Example: reminders uncomplete SUBTASK

### Read reminders

reminders show [REFERENCE] [--list LIST] [--section SECTION] [--tag TAG] [--flagged] [--due DATE] [--completed]
  REFERENCE is a list, a smart list, a built-in list or a reminder. The built-in lists are today (due today or before), scheduled (has a due date), flagged, all and completed.
  The filters narrow the view. With no REFERENCE, they apply to all lists. Repeat --tag to need each tag. A --due value with a time needs that time. --completed adds the completed reminders.
  Example: reminders show "reminders test" --completed --json
  Example: reminders show REMINDER
  Example: reminders show today
  Example: reminders show --list "reminders test" --section "reminders test section" --tag reminderstest --flagged --due tomorrow

reminders selection
  Prints the reminder that is selected in Reminders. Select one reminder first. The command sends Copy to Reminders, then puts the earlier content of the clipboard back.
  Example: reminders selection --json

### Tags

reminders tags
  Prints each tag.
  Example: reminders tags --json

reminders tags rename TAG NAME [--dry-run]
  Changes the tag on each reminder that has it, also the completed ones.
  Example: reminders tags rename reminderstestextra reminderstestnew

### Smart lists and templates

reminders smart-lists
  Prints each custom smart list with its ID, URL and filter.
  Example: reminders smart-lists --json

reminders smart-lists create NAME [--tag TAG] [--flagged] [--dry-run]
  Needs one filter or more.
  Example: reminders smart-lists create "reminders test smart" --tag reminderstest --flagged

reminders templates
  Prints each template with its ID.
  Example: reminders templates --json

reminders templates create NAME --from LIST [--dry-run]
  The template gets the sections, reminders and subtasks of the list. Completed reminders are not included. A template that has this name stays as it is.
  Example: reminders templates create "reminders test template" --from "reminders test"
  Example: reminders lists create "reminders test copy" --template "reminders test template"
  Example: reminders lists edit "reminders test copy" --name "reminders test trip" --group "reminders test folder"

### Attachments

Before these examples, make an image file with the name photo.png and an empty folder with the name saved in the current folder.

reminders attachments
  Prints each attachment with its file name, ID, reminder ID and URL.
  Example: reminders edit REMINDER --attach photo.png
  Example: reminders attachments --json

reminders attachments save ATTACHMENT --to FOLDER [--dry-run]
  Saves the file into the folder. A file that is there stays as it is. No part of the folder path can be a link.
  Example: reminders attachments save ATTACHMENT --to saved

### Open in Reminders

reminders open REFERENCE [--details] [--print]
reminders open --search TEXT [--print]
  REFERENCE is one of these:
  - a reminder ID or URL
  - the name, ID or URL of a list, group, section, smart list or tag
  - today, scheduled, flagged, all, completed or assigned
  - an x-apple-reminderkit URL
  For a section, Reminders opens the list of the section. --details opens the details of a reminder. --print prints the URL and opens nothing.
  Example: reminders open "reminders test"
  Example: reminders open REMINDER --details
  Example: reminders open --search "milk"
  Example: reminders open today --print

### Export and guide

reminders export [--list LIST]
  Prints one JSON document. With --list, it has only that list, its sections, reminders and tags. The full export reads all reminders.
  Example: reminders export --list "reminders test"
  Example: reminders export

reminders skill show
  Prints this guide. With --json, the field guide holds the text.
  Example: reminders skill show

### Delete

reminders delete REMINDER... [--dry-run]
  Deletes reminders and their subtasks.
  Example: reminders delete SUBTASK

reminders attachments delete ATTACHMENT [--dry-run]
  Deletes an attachment. Its reminder stays.
  Example: reminders attachments delete ATTACHMENT

The next commands delete nothing without --yes. They give exit code 2 and show the command to run. --dry-run shows the change.

reminders sections delete SECTION [--list LIST] [--yes] [--dry-run]
  The reminders of the section stay in the list.
  Example: reminders sections delete "reminders test section" --list "reminders test" --yes

reminders tags delete TAG [--yes] [--dry-run]
  Removes the tag from each reminder. The reminders stay.
  Example: reminders tags delete reminderstestnew --yes

reminders smart-lists delete SMART-LIST [--yes] [--dry-run]
  The reminders stay.
  Example: reminders smart-lists delete "reminders test smart" --yes

reminders templates delete TEMPLATE [--yes] [--dry-run]
  The lists made from the template stay.
  Example: reminders templates delete "reminders test template" --yes

reminders lists delete LIST [--yes] [--dry-run]
  Deletes the list and its reminders.
  Example: reminders lists delete "reminders test" --dry-run
  Example: reminders lists delete "reminders test" --yes
  Example: reminders lists delete "reminders test trip" --yes

reminders groups delete GROUP [--yes] [--dry-run]
  The lists of the group stay.
  Example: reminders groups delete "reminders test folder" --yes

## JSON fields

Objects:

- Reminder: id, url, title, completed, list {id, name, url}, section {id, name, url}, parentID, subtaskIDs, notes, link, tags, priority, flagged, due, repeat {frequency, interval, custom}, location {latitude, longitude, proximity, radius, title}, attachments [{id, name, url}]. The field url opens the reminder in Reminders. The field link is the web address from --url.
- List: id, name, url, group {id, name, url}, incompleteCount.
- Group: id, name, url, lists [{id, name, url}].
- Section: id, name, url, list {id, name, url}.
- Tag: id, name, url.
- Smart list: id, name, url, filter {tags, flagged, due, listIDs}. A filter that reminders cannot read is null.
- Template: id, name.
- Attachment: id, name, reminderID, url.

A field with no value is null. A planned object from --dry-run has a null id.

Output of each command:

- lists, groups, sections, tags, smart-lists, templates, attachments: an array of these objects.
- show with a view or a filter: reminders [Reminder], sections [{id, name, url}].
- show REMINDER, selection: one Reminder.
- add, edit, move: change, dryRun, reminder. The change is create, edit, move or none.
- complete, uncomplete: change, changedReminderCount, dryRun, reminders.
- delete: change, dryRun, removedReminderCount, reminders.
- lists create, edit, delete: change, dryRun, list, removedReminderCount. A list from a template also has template {id, name}.
- groups create, edit, delete: change, dryRun, group.
- sections create, edit, delete: change, dryRun, section.
- tags rename, delete: change, changedReminderCount, dryRun, oldName, tag.
- smart-lists create, delete: change, dryRun, smartList.
- templates create, delete: change, dryRun, listID, template.
- attachments save, delete: change, dryRun, attachment, path.
- open: url.
- export: groups, lists, reminders, sections, smartLists, tags.
- skill show: guide.

## URL forms of Reminders

"reminders open" opens each URL. Replace each word in capital letters with an ID, a tag name or a text. Percent-encode a tag name or a text.

Built-in lists. The same form opens today, scheduled, flagged, allreminders, completed, assigned, urgent and sirifoundinapps.
  Example: reminders open "x-apple-reminderkit://today/contents"
  View: the Today list.

List. The URL must end in /contents.
  Example: reminders open "x-apple-reminderkit://REMCDList/LIST-ID/contents"
  View: the list.

List group.
  Example: reminders open "x-apple-reminderkit://REMCDList/GROUP-ID/contents"
  View: the group.

Smart list.
  Example: reminders open "x-apple-reminderkit://REMCDSmartList/SMART-LIST-ID/contents"
  View: the smart list.

Section.
  Example: reminders open "x-apple-reminderkit://REMCDListSection/SECTION-ID"
  View: the list of the section. A section has no view of its own.

Reminder.
  Example: reminders open "x-apple-reminderkit://REMCDReminder/REMINDER-ID"
  View: the list of the reminder. The reminder shows as selected for some seconds only.

Reminder details.
  Example: reminders open "x-apple-reminderkit://REMCDReminder/REMINDER-ID/details"
  View: the details popover of the reminder.

Subtasks.
  Example: reminders open "x-apple-reminderkit://REMCDReminder/REMINDER-ID/subtasks"
  View: the list, with the reminder and its subtasks selected for less than 6 seconds.

Select.
  Example: reminders open "x-apple-reminderkit://REMCDList/LIST-ID/select?reminder=REMINDER-ID"
  View: the list, with the reminder selected for less than 6 seconds.

Tag.
  Example: reminders open "x-apple-reminderkit://tagged/contents?labels=TAG"
  View: the reminders that have the tag.

Two tags.
  Example: reminders open "x-apple-reminderkit://tagged/contents?labels=TAG-A,TAG-B"
  View: the reminders that have both tags.

Untagged.
  Example: reminders open "x-apple-reminderkit://tagged/contents?none=true"
  View: the reminders that have no tag.

Search.
  Example: reminders open "x-apple-reminderkit://search/contents?q=TEXT"
  View: the search results for the text.

List details.
  Example: reminders open "x-apple-reminderkit://REMCDList/LIST-ID/details"
  View: the Info sheet of the list.

New reminder.
  Example: reminders open "x-apple-reminderkit://REMCDList/LIST-ID/newreminder"
  View: the list, with the cursor in a new empty reminder. Nothing is saved.

New list.
  Example: reminders open "x-apple-reminderkit://newlist"
  View: the New List sheet.

New smart list.
  Example: reminders open "x-apple-reminderkit://newlist/customsmartlist"
  View: the New List sheet for a smart list.

## Known limits

- smart-lists create has no --section, because ReminderKit cannot save that filter. It has no --list and no --due either: Reminders does not apply that part of a filter that this tool writes, and the smart list would show other reminders than 'reminders show'.
- tags rename does not update a smart list filter that names the old tag. Delete that smart list and create it again.
- The order of the reminders of one list is: the reminders with no section, then each section. In each part, the order is the creation date, and a subtask follows its parent. With more than one list, the order is the list name, then the creation date. The Reminders window can show another order.
- open has no URL for a template or for an attachment.
- attachments save can fail where macOS denies the read of the file. The exit code is then 3. Open the reminder in Reminders to see the image.
"""
