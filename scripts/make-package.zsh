#!/bin/zsh -f

readonly installer_identity="Developer ID Installer: Zsolt Benke (7PVPPBLE8V)"
readonly notary_profile="treasure-notary"

readonly output=${0:A:h:h}/dist
readonly log=$output/package.log
readonly notary_log=$output/notary-log.json

mkdir -p $output
rm -f $log $notary_log $output/reminders-*.pkg(N)
exec >> $log 2>&1
unset -m 'SWIFT_DEBUG_*'

work=$(mktemp -d)

begin() {
	step=$1
	print "\n== $step"
}

fail() {
	rm -rf $work
	print "\nresult: failed step=$step"
	exit 1
}

run() {
	print -r -- "$ ${(j: :)${(q-)@}}"
	"$@" || fail
}

print "started: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
print "archive: ${1:-}"

begin read-archive
readonly products=${1:-}/Products
run xcrun segedit $products/usr/local/bin/reminders -extract __TEXT __info_plist $work/Info.plist
identifier=$(plutil -extract CFBundleIdentifier raw $work/Info.plist) || fail
version=$(plutil -extract CFBundleShortVersionString raw $work/Info.plist) || fail
print "identifier: $identifier"
print "version: $version"
readonly package=$output/reminders-$version.pkg

begin pkgbuild
run pkgbuild --root $products --identifier $identifier --version $version --install-location / $work/reminders.pkg

begin productbuild
run productbuild --package $work/reminders.pkg --sign $installer_identity $package

begin notarize
print -r -- "$ xcrun notarytool submit ${(q-)package} --keychain-profile $notary_profile --wait --output-format json"
xcrun notarytool submit $package --keychain-profile $notary_profile --wait --output-format json > $work/submission.json
cat $work/submission.json
print
submission=$(plutil -extract id raw $work/submission.json) || fail
run xcrun notarytool log $submission --keychain-profile $notary_profile $notary_log
notary_status=$(plutil -extract status raw $work/submission.json) || fail
print "status: $notary_status"
[[ $notary_status == Accepted ]] || fail

begin staple
run xcrun stapler staple $package

begin assess
run spctl --assess --verbose --type install $package

rm -rf $work
print "\nresult: ok package=$package"
