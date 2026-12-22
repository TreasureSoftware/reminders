#!/bin/zsh -f

readonly output=${0:A:h:h}/dist
readonly log=$output/package.log

mkdir -p $output
rm -f $log $output/reminders-*.pkg(N)
exec >> $log 2>&1

step=start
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

rm -rf $work
print "\nresult: ok"
