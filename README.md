# reminders

A command-line tool for Apple Reminders on macOS.

It reads and changes reminders, lists, list groups, sections, tags, smart lists, templates and image attachments. It exports them as one JSON document, and it opens them in the Reminders app. It is made for agents and for people who work in a terminal.

```text
reminders lists
reminders show today --json
reminders add "Buy milk" --list Groceries --due tomorrow
reminders export --list Groceries
reminders skill show
```

`reminders skill show` prints the full guide: each command and option, the JSON fields, the exit codes and the URL forms of Reminders. The guide is part of the binary, so it describes the version that you run.

## Private framework

The tool uses ReminderKit, a private framework of Apple. EventKit, the public framework, has no tags, sections or smart lists. A macOS update can change ReminderKit and stop a part of the tool. Apple does not accept apps that use private frameworks in the App Store.

## Requirements

- macOS 27.2 or later
- Xcode 27.3
- An Apple Development signing identity. A free Apple account is sufficient.

## Build

The Xcode project is `reminders.xcodeproj`, and the scheme is `reminders`. Xcode downloads the one dependency, [swift-argument-parser](https://github.com/apple/swift-argument-parser).

The project selects one signing identity by its hash, and one team. On another Mac, give your own values. This command lists the identities of your Mac:

```sh
security find-identity -v -p codesigning
```

Then build with the hash of your identity and your team ID:

```sh
xcodebuild -project reminders.xcodeproj -scheme reminders -configuration Release \
	-derivedDataPath DerivedData \
	CODE_SIGN_IDENTITY=YOUR-IDENTITY-HASH DEVELOPMENT_TEAM=YOUR-TEAM-ID \
	build
```

The binary is `DerivedData/Build/Products/Release/reminders`. It is one file with no app bundle. Copy it to a folder on your `PATH`.

The `reminders` scheme runs the offline tests. CAUTION: Do not run the `reminders-live` scheme on data that you cannot lose. It writes test objects to your real Reminders data.

## Permissions

The permissions belong to `reminders` itself, not to your terminal app.

- **Reminders, full access:** necessary for each command that reads or changes Reminders. macOS asks on the first run.
- **Accessibility:** necessary only for `reminders selection`. The command sends Copy to Reminders and then puts the earlier content of the clipboard back. macOS can also ask you to allow the read of the clipboard.

You can change each permission in System Settings > Privacy & Security. The permission follows the signing identity and the bundle ID `io.decoding.reminders`. If you sign with another identity, macOS asks again.
