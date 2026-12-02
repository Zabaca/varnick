#!/bin/sh
# The browser engine's licences and source (docs/releasing.md, steps 1 and 4). The pins are in scripts/engine-licences.pins, in the
# style of the Makefile's: a revision or a checksum for everything fetched. It runs through make, which passes ZEBKIT_VERSION and
# ZEBKIT_SHA256 (the values the build fetches the engine with, command line overrides included).
#
#   scripts/engine-licences.sh check            offline: the licences folder and the pins are in step with those (`make check-licences`)
#   scripts/engine-licences.sh notices [--write] fetches what the notices are made of (zebkit 0.5.0's archive; Playwright, yaml and
#                                               pixelmatch's texts) and compares them with LICENSES/, or with --write replaces them
#                                               (only when the pins change and every pin check passes)
#   scripts/engine-licences.sh source           builds the file a release attaches, .build/engine-source/Varnick-engine-source-zebkit-<version>.tar.xz
#                                               and its .sha256, from public upstream repositories; uploads nothing (`make engine-source`)
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
cd "$here"
pins=scripts/engine-licences.pins
work=.build/engine-source

[ -f "$pins" ] || { echo "error: engine-licences: no $pins" >&2; exit 1; }
# shellcheck disable=SC1090
. "./$pins"

: "${ZEBKIT_VERSION:?run it through make (make check-licences, make engine-source): make passes the version and checksum of the engine}"
: "${ZEBKIT_SHA256:?run it through make (make check-licences, make engine-source): make passes the version and checksum of the engine}"

bad=0
fail() {
  echo "error: engine-licences: $1" >&2
  bad=1
}

sha256_of() {
  shasum -a 256 "$1" | cut -d' ' -f1
}

# What the source file is called, and the one name the releasing doc, the offer text and the release notes share.
source_name="Varnick-engine-source-zebkit-$ENGINE_ZEBKIT_VERSION"

# The digest of a folder's content: every file's SHA-256 and every link's target, sorted by path, then hashed. Gitiles' archives are not
# byte-stable (two downloads of one tree differ), so the content is what is pinned, never the download.
tree_digest() {
  (
    cd "$1"
    {
      LC_ALL=C find . -type f -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256
      LC_ALL=C find . -type l -print0 | LC_ALL=C sort -z | xargs -0 -I{} sh -c 'printf "link %s -> %s\n" "$1" "$(readlink "$1")"' sh {}
    } | shasum -a 256 | cut -d' ' -f1
  )
}

# curl that survives Gitiles' occasional 503.
fetch() {
  curl -sfL --retry 6 --retry-delay 5 --retry-all-errors -o "$2" "$1" || { echo "error: engine-licences: could not fetch $1" >&2; exit 1; }
}

check() {
  for name in ENGINE_ZEBKIT_VERSION ENGINE_ZEBKIT_ARCHIVE_SHA256 ENGINE_ZEBKIT_COMMIT ENGINE_CHROMIUM_VERSION ENGINE_CHROMIUM_COMMIT \
    ENGINE_FFMPEG_COMMIT ENGINE_NOTICES_VERSION ENGINE_NOTICES_ARCHIVE_SHA256 ENGINE_LGPL_SHA256 ENGINE_NOTICES_SHA256 \
    ENGINE_PLAYWRIGHT_COMMIT ENGINE_YAML_VERSION ENGINE_BUNDLED_NOTICES_SHA256 \
    ENGINE_DIGEST_FFMPEG ENGINE_DIGEST_LIBUSB ENGINE_DIGEST_BLINK_RENDERER ENGINE_DIGEST_BLINK_PUBLIC ENGINE_DIGEST_BLINK_COMMON ENGINE_DIGEST_SYMPHONIA; do
    eval "value=\${$name:-}"
    [ -n "$value" ] || fail "$pins does not set $name"
  done
  [ "$bad" = 0 ] || return

  # A zebkit bump changes what ships: the pins, the notices and the offer text are reviewed with it, so the build refuses until they say the same.
  [ "$ZEBKIT_VERSION" = "$ENGINE_ZEBKIT_VERSION" ] ||
    fail "the build fetches zebkit $ZEBKIT_VERSION but $pins pins the engine's licences and source for $ENGINE_ZEBKIT_VERSION; a new zebkit needs its commit, Chromium revision, notices and digests pinned (docs/releasing.md, step 1)"
  [ "$ZEBKIT_SHA256" = "$ENGINE_ZEBKIT_ARCHIVE_SHA256" ] ||
    fail "the build fetches a zebkit archive that is not the one $pins pins the source for"

  [ -f LICENSES/LGPL-2.1.txt ] || fail "LICENSES/LGPL-2.1.txt is missing"
  [ -f LICENSES/Chromium-third-party-notices.txt ] || fail "LICENSES/Chromium-third-party-notices.txt is missing"
  [ -f LICENSES/Zebkit-bundled-notices.txt ] || fail "LICENSES/Zebkit-bundled-notices.txt is missing"
  [ -f LICENSES/Engine-source.txt ] || fail "LICENSES/Engine-source.txt is missing"
  [ "$bad" = 0 ] || return
  [ "$(sha256_of LICENSES/LGPL-2.1.txt)" = "$ENGINE_LGPL_SHA256" ] || fail "LICENSES/LGPL-2.1.txt is not the pinned text"
  [ "$(sha256_of LICENSES/Chromium-third-party-notices.txt)" = "$ENGINE_NOTICES_SHA256" ] ||
    fail "LICENSES/Chromium-third-party-notices.txt is not the pinned file (scripts/engine-licences.sh notices --write)"
  [ "$(sha256_of LICENSES/Zebkit-bundled-notices.txt)" = "$ENGINE_BUNDLED_NOTICES_SHA256" ] ||
    fail "LICENSES/Zebkit-bundled-notices.txt is not the pinned file (scripts/engine-licences.sh notices --write)"
  # Code zebkit compiles in itself, which Chromium's tool never lists: its notices must be in that file, and named where the notices are read.
  for needle in "Copyright (c) Microsoft Corporation" "Puppeteer" "Eemeli Aro" "ISC License" "Mapbox"; do
    grep -qF -- "$needle" LICENSES/Zebkit-bundled-notices.txt || fail "LICENSES/Zebkit-bundled-notices.txt does not hold $needle"
  done
  for needle in Playwright yaml pixelmatch; do
    grep -qF -- "$needle" THIRD_PARTY_NOTICES.md || fail "THIRD_PARTY_NOTICES.md does not name $needle"
    grep -qF -- "$needle" LICENSES/Engine-source.txt || fail "LICENSES/Engine-source.txt does not name $needle"
  done
  grep -qF -- "Zebkit-bundled-notices.txt" LICENSES/Engine-source.txt || fail "LICENSES/Engine-source.txt does not point to Zebkit-bundled-notices.txt"

  # The offer text names what the pins say, so a changed pin without the text, or the reverse, is caught here.
  for needle in "$ENGINE_ZEBKIT_VERSION" "$ENGINE_ZEBKIT_COMMIT" "$ENGINE_CHROMIUM_VERSION" "$ENGINE_CHROMIUM_COMMIT" "$ENGINE_FFMPEG_COMMIT" \
    "$source_name.tar.xz" "$ENGINE_NOTICES_VERSION"; do
    grep -qF -- "$needle" LICENSES/Engine-source.txt || fail "LICENSES/Engine-source.txt does not say $needle"
  done
  grep -qF -- "LICENSES/Engine-source.txt" THIRD_PARTY_NOTICES.md || fail "THIRD_PARTY_NOTICES.md does not point to LICENSES/Engine-source.txt"
  grep -qF -- "Varnick-engine-source-zebkit-<zebkit version>.tar.xz" docs/releasing.md || fail "docs/releasing.md does not name the attached file (Varnick-engine-source-zebkit-<zebkit version>.tar.xz)"
}

# The notices of code zebkit compiles in itself (src/engine/playwright and automation_compare.cc), outside the Chromium graph its licence tool reads.
# Verbatim from where each project keeps its own: Playwright's NOTICE and LICENSE at the commit zebkit bundles, yaml's LICENSE at the version
# bundled into injected_script.js, and the ISC text pixelmatch's header carries in Playwright's copy (comment marks removed).
bundled_notices() {
  dir=$1
  {
    echo "Code that zebkit compiles into the engine itself, which Chromium's licence tool does not list: Playwright's scripts"
    echo "(src/engine/playwright, from github.com/microsoft/playwright at commit $ENGINE_PLAYWRIGHT_COMMIT, with the yaml"
    echo "library $ENGINE_YAML_VERSION bundled into injected_script.js) and a port of pixelmatch (src/engine/automation_compare.cc)."
    echo
    echo "--------------------"
    echo "Playwright (Apache License 2.0; its NOTICE, then its LICENSE; the licence text is also in Apache-2.0.txt)"
    echo "--------------------"
    cat "$dir/playwright-NOTICE"
    echo
    cat "$dir/playwright-LICENSE"
    echo
    echo "--------------------"
    echo "yaml $ENGINE_YAML_VERSION (ISC License)"
    echo "--------------------"
    cat "$dir/yaml-LICENSE"
    echo
    echo "--------------------"
    echo "pixelmatch (ISC License)"
    echo "--------------------"
    sed -n '3,17p' "$dir/pixelmatch.js" | sed 's/^ \* \{0,1\}//; s/^ \*$//'
  }
}

notices() {
  mkdir -p "$work/notices"
  archive="$work/notices/zebkit-$ENGINE_NOTICES_VERSION.tar.xz"
  package="zebkit-$ENGINE_NOTICES_VERSION-aarch64-apple-darwin"
  fetch "https://github.com/ikey4u/zebkit/releases/download/v$ENGINE_NOTICES_VERSION/$package.tar.xz" "$archive"
  [ "$(sha256_of "$archive")" = "$ENGINE_NOTICES_ARCHIVE_SHA256" ] || { echo "error: engine-licences: the zebkit $ENGINE_NOTICES_VERSION archive is not the pinned one" >&2; exit 1; }
  rm -rf "$work/notices/unpacked" && mkdir "$work/notices/unpacked"
  tar -xJf "$archive" -C "$work/notices/unpacked" "$package/LICENSE" "$package/THIRD_PARTY_NOTICES.txt"
  # The file is Chromium's tool's list for the engine, then the Rust crates of zebkit-mcp, which Varnick does not ship: only the first part is kept.
  awk '/^The Rust crates compiled into /{exit} {print}' "$work/notices/unpacked/$package/THIRD_PARTY_NOTICES.txt" > "$work/notices/engine-notices.txt"
  cp "$work/notices/unpacked/$package/LICENSE" "$work/notices/LGPL-2.1.txt"
  [ "$(sha256_of "$work/notices/LGPL-2.1.txt")" = "$ENGINE_LGPL_SHA256" ] || fail "the archive's LICENSE is not the pinned LGPL-2.1 text"
  [ "$(sha256_of "$work/notices/engine-notices.txt")" = "$ENGINE_NOTICES_SHA256" ] || fail "the engine part of the archive's notices is not the pinned file"

  # What zebkit 0.4.0 itself bundles: its own lock and copies must say what the pins say, and the originals must be what the copies are.
  rm -rf "$work/notices/bundled" && mkdir "$work/notices/bundled"
  b="$work/notices/bundled"
  zraw=https://raw.githubusercontent.com/ikey4u/zebkit/$ENGINE_ZEBKIT_COMMIT
  fetch "$zraw/upstream.lock" "$b/upstream.lock"
  grep -qx "PLAYWRIGHT_COMMIT=$ENGINE_PLAYWRIGHT_COMMIT" "$b/upstream.lock" || fail "zebkit's upstream.lock does not pin Playwright at $ENGINE_PLAYWRIGHT_COMMIT"
  grep -qx "PLAYWRIGHT_YAML_VERSION=$ENGINE_YAML_VERSION" "$b/upstream.lock" || fail "zebkit's upstream.lock does not pin yaml $ENGINE_YAML_VERSION"
  fetch "https://raw.githubusercontent.com/microsoft/playwright/$ENGINE_PLAYWRIGHT_COMMIT/NOTICE" "$b/playwright-NOTICE"
  fetch "https://raw.githubusercontent.com/microsoft/playwright/$ENGINE_PLAYWRIGHT_COMMIT/LICENSE" "$b/playwright-LICENSE"
  fetch "$zraw/src/engine/playwright/NOTICE" "$b/zebkit-NOTICE"
  fetch "$zraw/src/engine/playwright/LICENSE" "$b/zebkit-LICENSE"
  cmp -s "$b/playwright-NOTICE" "$b/zebkit-NOTICE" || fail "zebkit's copy of Playwright's NOTICE is not Playwright's"
  cmp -s "$b/playwright-LICENSE" "$b/zebkit-LICENSE" || fail "zebkit's copy of Playwright's LICENSE is not Playwright's"
  fetch "https://raw.githubusercontent.com/eemeli/yaml/v$ENGINE_YAML_VERSION/LICENSE" "$b/yaml-LICENSE"
  fetch "https://raw.githubusercontent.com/microsoft/playwright/$ENGINE_PLAYWRIGHT_COMMIT/packages/utils/third_party/pixelmatch.js" "$b/pixelmatch.js"
  bundled_notices "$b" > "$work/notices/bundled-notices.txt"
  [ "$(sha256_of "$work/notices/bundled-notices.txt")" = "$ENGINE_BUNDLED_NOTICES_SHA256" ] || fail "the bundled code's notices, made from their sources, are not the pinned file"

  # Nothing is written after a failed pin check.
  [ "$bad" = 0 ] || return
  if [ "${1:-}" = "--write" ]; then
    cp "$work/notices/LGPL-2.1.txt" LICENSES/LGPL-2.1.txt
    cp "$work/notices/engine-notices.txt" LICENSES/Chromium-third-party-notices.txt
    cp "$work/notices/bundled-notices.txt" LICENSES/Zebkit-bundled-notices.txt
    echo "engine-licences: LICENSES/ written from zebkit $ENGINE_NOTICES_VERSION and the bundled code's sources"
  else
    cmp -s "$work/notices/LGPL-2.1.txt" LICENSES/LGPL-2.1.txt || fail "LICENSES/LGPL-2.1.txt differs from the archive's LICENSE"
    cmp -s "$work/notices/engine-notices.txt" LICENSES/Chromium-third-party-notices.txt || fail "LICENSES/Chromium-third-party-notices.txt differs from the archive's"
    cmp -s "$work/notices/bundled-notices.txt" LICENSES/Zebkit-bundled-notices.txt || fail "LICENSES/Zebkit-bundled-notices.txt differs from what its sources make"
  fi
}

# One Gitiles archive of a path (or of a whole tree, with no path) at a commit, unpacked into a folder.
gitiles_unpinned() {
  repo=$1 commit=$2 path=$3 dest=$4
  if [ -n "$path" ]; then url="$repo/+archive/$commit/$path.tar.gz"; else url="$repo/+archive/$commit.tar.gz"; fi
  mkdir -p "$dest"
  fetch "$url" "$work/download.tar.gz"
  tar -xzf "$work/download.tar.gz" -C "$dest"
  rm -f "$work/download.tar.gz"
}

# The same, with the folder's content checked against its pin.
gitiles() {
  repo=$1 commit=$2 path=$3 dest=$4 pin=$5
  gitiles_unpinned "$repo" "$commit" "$path" "$dest"
  got=$(tree_digest "$dest")
  [ "$got" = "$pin" ] || { echo "error: engine-licences: ${path:-$repo} at $commit has content $got, not the pinned $pin" >&2; exit 1; }
}

# A tag still names the commit pinned for it (the peeled commit when the tag is annotated).
tag_commit() {
  refs=$(git ls-remote "$1" "refs/tags/$2" "refs/tags/$2^{}") || { echo "error: engine-licences: could not read the tags of $1" >&2; exit 1; }
  got=$(printf '%s\n' "$refs" | awk -v tag="refs/tags/$2" '$2 == tag "^{}" {peeled=$1} $2 == tag {plain=$1} END {print (peeled != "" ? peeled : plain)}')
  [ "$got" = "$3" ] || { echo "error: engine-licences: tag $2 of $1 is at '$got', not the pinned $3" >&2; exit 1; }
}

source_file() {
  chromium=https://chromium.googlesource.com/chromium/src
  rm -rf "$work/tree" "$work/zebkit.git"
  root="$work/tree/$source_name"
  mkdir -p "$root"

  # The tags still point at the pinned commits (the content is then fixed by git itself, and by the digests below).
  tag_commit "https://github.com/ikey4u/zebkit.git" "v$ENGINE_ZEBKIT_VERSION" "$ENGINE_ZEBKIT_COMMIT"
  tag_commit "$chromium.git" "$ENGINE_CHROMIUM_VERSION" "$ENGINE_CHROMIUM_COMMIT"

  # zebkit at its release tag, by the commit, which git itself checks.
  git init -q "$work/zebkit.git"
  git -C "$work/zebkit.git" fetch -q --depth 1 https://github.com/ikey4u/zebkit.git "$ENGINE_ZEBKIT_COMMIT"
  [ "$(git -C "$work/zebkit.git" rev-parse FETCH_HEAD)" = "$ENGINE_ZEBKIT_COMMIT" ] || { echo "error: engine-licences: zebkit is not at $ENGINE_ZEBKIT_COMMIT" >&2; exit 1; }
  mkdir -p "$root/zebkit"
  git -C "$work/zebkit.git" --work-tree="$(cd "$root/zebkit" && pwd)" checkout -q -f FETCH_HEAD -- .
  rm -rf "$work/zebkit.git"

  # Chromium's copy of FFmpeg at the revision Chromium's DEPS names for this release.
  gitiles https://chromium.googlesource.com/chromium/third_party/ffmpeg "$ENGINE_FFMPEG_COMMIT" "" "$root/chromium/third_party/ffmpeg" "$ENGINE_DIGEST_FFMPEG"
  # Chromium's own tree at the release's commit: libusb, Blink (the code that came from WebKit; not its tests) and the symphonia crates.
  gitiles "$chromium" "$ENGINE_CHROMIUM_COMMIT" third_party/libusb "$root/chromium/third_party/libusb" "$ENGINE_DIGEST_LIBUSB"
  gitiles "$chromium" "$ENGINE_CHROMIUM_COMMIT" third_party/blink/renderer "$root/chromium/third_party/blink/renderer" "$ENGINE_DIGEST_BLINK_RENDERER"
  gitiles "$chromium" "$ENGINE_CHROMIUM_COMMIT" third_party/blink/public "$root/chromium/third_party/blink/public" "$ENGINE_DIGEST_BLINK_PUBLIC"
  gitiles "$chromium" "$ENGINE_CHROMIUM_COMMIT" third_party/blink/common "$root/chromium/third_party/blink/common" "$ENGINE_DIGEST_BLINK_COMMON"
  # The symphonia crates the notices list (MPL-2.0), which Chromium vendors with its other Rust crates, a folder each.
  for crate in bundle-flac bundle-mp3 codec-pcm codec-vorbis common core metadata; do
    gitiles_unpinned "$chromium" "$ENGINE_CHROMIUM_COMMIT" "third_party/rust/chromium_crates_io/vendor/symphonia-$crate-v0_6" \
      "$root/chromium/third_party/rust/chromium_crates_io/vendor/symphonia-$crate-v0_6"
  done
  got=$(tree_digest "$root/chromium/third_party/rust")
  [ "$got" = "$ENGINE_DIGEST_SYMPHONIA" ] || { echo "error: engine-licences: the symphonia crates have content $got, not the pinned $ENGINE_DIGEST_SYMPHONIA" >&2; exit 1; }

  cp LICENSES/LGPL-2.1.txt "$root/LGPL-2.1.txt"
  cp LICENSES/Engine-source.txt "$root/Engine-source.txt"

  # Everything below is fixed by the pins and the content, so a second run makes the same file: names sorted, times, owners and modes set.
  find "$root" -exec env TZ=UTC touch -h -t 202601010000 {} +
  find "$root" -type d -exec chmod 755 {} +
  find "$root" -type f ! -perm -u+x -exec chmod 644 {} +
  find "$root" -type f -perm -u+x -exec chmod 755 {} +
  list="$work/tree/files.txt"
  (cd "$work/tree" && find "$source_name" | LC_ALL=C sort) > "$list"
  out="$work/$source_name.tar.xz"
  rm -f "$out"
  (cd "$work/tree" && tar --no-recursion --format gnutar --uid 0 --gid 0 --uname root --gname root --no-xattrs --no-mac-metadata --numeric-owner -cf - -T files.txt) | xz -9 -T1 > "$out"
  (cd "$work" && shasum -a 256 "$source_name.tar.xz" > "$source_name.tar.xz.sha256")
  rm -rf "$work/tree"
  echo "engine-licences: $out ($(du -h "$out" | cut -f1)), sha256 $(sha256_of "$out")"
}

case "${1:-}" in
  check) check ;;
  notices) mkdir -p "$work"; notices "${2:-}" ;;
  source) check; [ "$bad" = 0 ] || exit 1; mkdir -p "$work"; source_file ;;
  *) echo "usage: scripts/engine-licences.sh check | notices [--write] | source" >&2; exit 2 ;;
esac
exit "$bad"
