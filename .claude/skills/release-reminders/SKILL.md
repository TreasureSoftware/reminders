---
name: release-reminders
description: Release facts of the reminders tool. Use to release, version, archive, package or notarize reminders, or to install its package.
---

# Release reminders

## Version

Marketing Version and Current Project Version are settings of the project, not of a target. Set both on the project. Give `<build>` a number higher than the present one.

```sh
xcrun xcodeproj setting set --project reminders.xcodeproj MARKETING_VERSION <version>
xcrun xcodeproj setting set --project reminders.xcodeproj CURRENT_PROJECT_VERSION <build>
```

Read them back:

```sh
xcrun xcodeproj setting get --project reminders.xcodeproj MARKETING_VERSION
xcrun xcodeproj setting get --project reminders.xcodeproj CURRENT_PROJECT_VERSION
```

The only file that changes is `reminders.xcodeproj/project.xcproj`.

## Archive

Run from the repository root:

```sh
rm -rf dist
xcodebuild archive -project reminders.xcodeproj -scheme reminders -archivePath dist/reminders.xcarchive
grep '^result:' dist/package.log
```

This one command builds and signs the tool, then makes, signs, notarizes, staples and assesses the package with `scripts/make-package.zsh`. It needs both Developer ID identities of team 7PVPPBLE8V and the notary profile `treasure-notary` in the keychain.

The exit status of `xcodebuild` says nothing about the package. The proof is the result line of `dist/package.log`:

- `result: ok package=<path>`: the package is ready.
- `result: failed step=<step>`: read the `== <step>` block of the log. For `notarize`, the issues of a refusal are in `dist/notary-log.json`. A login or network failure writes no such file, and its error is in the block.
- No `dist/package.log`: the script did not run.

A failed run can leave a package without a ticket in `dist/`. Release a package only after `result: ok`.

The log has one block of proof for each part: `read-archive`, `pkgbuild`, `productbuild`, `notarize`, `staple` and `assess`.

## Package

`dist/reminders-<version>.pkg`. It installs `/usr/local/bin/reminders`. Its ID is `software.treasure.reminders`.

## Read the version

Of the package:

```sh
expanded=$(mktemp -d)
pkgutil --expand dist/reminders-<version>.pkg "$expanded/package"
xmllint --xpath 'string(/pkg-info/@version)' "$expanded/package/reminders.pkg/PackageInfo"
```

Of the installed tool:

```sh
/usr/local/bin/reminders --version
pkgutil --pkg-info software.treasure.reminders
```

## Install

```sh
sudo installer -pkg <package> -target /
```

The command needs the admin password.
