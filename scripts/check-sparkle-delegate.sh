#!/bin/sh
# Sparkle's standard user driver delegate, as Varnick implements it (Sources/Varnick/Updates.swift, `SparkleUserDriverDelegate`; ADR 0052). Sparkle reads every method of it
# with `respondsToSelector` and calls it with the types its header gives, so a selector spelled wrong is a silent no-op in every installed copy and a wrong type is a crash.
# This reads the pinned framework (`make sparkle` fetches it) and says: (1) the protocol's twelve optional methods have the type encodings below, in the header's order;
# (2) every selector Varnick implements is in the framework's binary; (3) Updates.swift spells each of them in an @objc(...) and nothing else, and (4) the framework has the three properties Updates.swift reads by key. A Swift Bool in an @objc
# method is `B` on arm64, which is what `BOOL` is there, so the encodings of Varnick's methods are the ones read here.
#
#   scripts/check-sparkle-delegate.sh <Sparkle.framework>    (`make check-sparkle-delegate`)
set -eu

framework=${1:?usage: check-sparkle-delegate.sh <Sparkle.framework>}
binary="$framework/Versions/B/Sparkle"
source=Sources/Varnick/Updates.swift
[ -f "$binary" ] || { echo "error: sparkle-delegate: no $binary (make sparkle fetches it)" >&2; exit 1; }

# The protocol's optional instance methods, in the header's order: willShowModalAlert, didShowModalAlert, requestsVersionDisplayer, shouldShowVersionHistory,
# showVersionHistory, allowsMinimizableStatusWindow, shouldHandleShowingScheduledUpdate:andInImmediateFocus:, willHandleShowingUpdate:forUpdate:state:,
# didReceiveUserAttentionForUpdate:, willFinishUpdateSession, willShowReleaseNotesText:..., supportsGentleScheduledUpdateReminders.
expected="v16@0:8 v16@0:8 @16@0:8 B24@0:8@16 v24@0:8@16 B16@0:8 B28@0:8@16B24 v36@0:8B16@20@28 v24@0:8@16 v16@0:8 @48@0:8@16@24@32@40 B16@0:8"
found=$(otool -arch arm64 -ov "$binary" | awk '
  /^    name +0x[0-9a-f]+ SPUStandardUserDriverDelegate$/ { inproto = 1 }
  inproto && /^    optionalInstanceMethods/ { inopt = 1; next }
  inopt && /^    optionalClassMethods/ { exit }
  inopt && /types/ { print $NF }' | tr '\n' ' ')
found=${found% }
[ "$found" = "$expected" ] || { echo "error: sparkle-delegate: the framework's SPUStandardUserDriverDelegate has other method types than the ones Varnick was written against" >&2
  echo "  expected: $expected" >&2; echo "  found:    $found" >&2; exit 1; }

selectors="supportsGentleScheduledUpdateReminders
standardUserDriverShouldHandleShowingScheduledUpdate:andInImmediateFocus:
standardUserDriverWillHandleShowingUpdate:forUpdate:state:
standardUserDriverDidReceiveUserAttentionForUpdate:
standardUserDriverWillFinishUpdateSession
standardUserDriverRequestsVersionDisplayer"
strings -a "$binary" > .build/sparkle/binary-strings.txt
for selector in $selectors; do
  grep -qxF "$selector" .build/sparkle/binary-strings.txt || { echo "error: sparkle-delegate: the framework has no selector $selector" >&2; exit 1; }
  grep -qF "@objc($selector)" "$source" || { echo "error: sparkle-delegate: $source does not spell @objc($selector)" >&2; exit 1; }
done
# No misspelt cousin: every @objc(standardUserDriver...) in the file is one of the above.
grep -o '@objc(standardUserDriver[^)]*)' "$source" | sed 's/^@objc(//; s/)$//' | while read -r spelled; do
  printf '%s\n' "$selectors" | grep -qxF "$spelled" || { echo "error: sparkle-delegate: $source has @objc($spelled), which is not a selector of the pinned Sparkle" >&2; exit 1; }
done
# The names Updates.swift reads by key-value coding (`value(forKey:)`): a key the framework no longer has raises NSUnknownKeyException, a crash, in every installed copy.
# `userInitiated` is SPUUserUpdateState's, the other two SUAppcastItem's.
for key in userInitiated displayVersionString versionString; do
  grep -qxF "$key" .build/sparkle/binary-strings.txt || { echo "error: sparkle-delegate: the framework has no property $key, which $source reads by key" >&2; exit 1; }
  grep -qF "forKey: \"$key\"" "$source" || { echo "error: sparkle-delegate: $source does not read $key by key" >&2; exit 1; }
done
echo "check-sparkle-delegate: ok (Sparkle's 12 optional methods have the pinned types; 6 selectors present and spelled in $source; 3 key-value names present)"
