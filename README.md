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
- To build from source: Xcode 27.3 and an Apple Development signing identity. A free Apple account is sufficient.

## Install

Download `reminders-<version>.pkg` from a release on the [releases page](https://github.com/TreasureSoftware/reminders/releases) of this repository. Open the file, or install it in a terminal:

```sh
sudo installer -pkg reminders-<version>.pkg -target /
```

The package puts the tool at `/usr/local/bin/reminders`. If the page has no release, build from source.

## Build

The Xcode project is `reminders.xcodeproj`, and the scheme is `reminders`. Xcode downloads the one dependency, [swift-argument-parser](https://github.com/apple/swift-argument-parser).

The project has one team and two ways to sign:

- **Debug**, for development: an Apple Development identity. The project selects it by its hash, because more than one identity can have the same name.
- **Release**, for the package: the `Developer ID Application` identity, with the Hardened Runtime.

Build for development:

```sh
xcodebuild -project reminders.xcodeproj -scheme reminders -configuration Debug \
	-derivedDataPath DerivedData \
	build
```

On another Mac, give your own identity and team. This command lists the identities of your Mac:

```sh
security find-identity -v -p codesigning
```

Then add `CODE_SIGN_IDENTITY=YOUR-IDENTITY-HASH DEVELOPMENT_TEAM=YOUR-TEAM-ID` before `build`. The binary is `DerivedData/Build/Products/Debug/reminders`.

Build a tool to install, with your own identity and team:

```sh
xcodebuild -project reminders.xcodeproj -scheme reminders -configuration Release \
	-derivedDataPath DerivedData \
	CODE_SIGN_IDENTITY=YOUR-IDENTITY-HASH DEVELOPMENT_TEAM=YOUR-TEAM-ID \
	build
```

The binary is `DerivedData/Build/Products/Release/reminders`. It is one file with no app bundle. Copy it to a folder on your `PATH`.

The `reminders` scheme runs the offline tests. They never touch your Reminders data.

To make a release, follow [release-reminders](.claude/skills/release-reminders/SKILL.md).

## Permissions

The permissions belong to `reminders` itself, not to your terminal app.

- **Reminders, full access:** necessary for each command that reads or changes Reminders. macOS asks on the first run.
- **Accessibility:** necessary only for `reminders selection`. The command sends Copy to Reminders and then puts the earlier content of the clipboard back. macOS can also ask you to allow the read of the clipboard.

You can change each permission in System Settings > Privacy & Security. The permission follows the signing identity and the bundle ID `software.treasure.reminders`. If you sign with another identity, macOS asks again. It also asks again when you change from your own build to the package of a release, or from a build with an earlier bundle ID.
