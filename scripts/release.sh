#!/usr/bin/env bash
# Check that the repository is ready to release VERSION, then print (never run) the tag commands.
#
#   scripts/release.sh [--ci] VERSION    VERSION like 0.1.0 or 0.2.0-rc1, without the leading v
#   scripts/release.sh pin VERSION       after the release is published: download its tarball, check it against
#                                        SHA256SUMS, pin version and SHA-256 in install.sh (the one-line install
#                                        works from that commit on main), print the commit command
#   scripts/release.sh lint              the pin of install.sh is empty or well formed (CI)
#
# Checks: version format, M3E_VERSION in lib/common.sh equals VERSION, CHANGELOG.md has a section for it, EXT_REV in
# lib/pins.sh is a full 40-hex commit, clean working tree, the tag does not exist yet. It cannot check the network
# pins: run scripts/check-pins.sh for that (the release workflow does).
# --ci (release workflow): skip the working-tree and tag checks, print nothing to run.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
die() { echo "error: $*" >&2; exit 1; }

ci=0
if [[ "${1:-}" == --ci ]]; then ci=1; shift; fi
case "${1:-}" in -h|--help) sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;; esac

pinned() { sed -n "s/^$1=\"\(.*\)\"\$/\1/p" "$ROOT/install.sh"; }
lint() {
    local v s
    v="$(pinned RELEASE_VERSION)" s="$(pinned RELEASE_SHA256)"
    [[ "$(grep -c '^RELEASE_VERSION=' "$ROOT/install.sh")" == 1 && "$(grep -c '^RELEASE_SHA256=' "$ROOT/install.sh")" == 1 ]] ||
        die "install.sh must have exactly one RELEASE_VERSION and one RELEASE_SHA256 line"
    [[ -z "$v" && -z "$s" ]] && { echo "install.sh: no release pinned yet"; return 0; }
    [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || die "install.sh: bad RELEASE_VERSION '$v'"
    [[ "$s" =~ ^[0-9a-f]{64}$ ]] || die "install.sh: RELEASE_SHA256 is not 64 lowercase hex digits"
    echo "install.sh pins $v ($s)"
}
pin() {
    local v=$1 base="https://github.com/maximeallanic/m3e-gnome/releases/download/v$1" tmp sums got want
    tmp="$(mktemp -d)"
    curl -fsSL -o "$tmp/m3e-gnome-$v.tar.gz" "$base/m3e-gnome-$v.tar.gz" || { rm -rf -- "$tmp"; die "the release tarball is not downloadable yet"; }
    curl -fsSL -o "$tmp/SHA256SUMS" "$base/SHA256SUMS" || { rm -rf -- "$tmp"; die "SHA256SUMS is not downloadable"; }
    got="$(sha256sum "$tmp/m3e-gnome-$v.tar.gz" | cut -d' ' -f1)"
    want="$(sed -n "s/^\([0-9a-f]\{64\}\)  m3e-gnome-$v.tar.gz\$/\1/p" "$tmp/SHA256SUMS")"
    rm -rf -- "$tmp"
    [[ "$got" == "$want" ]] || die "the tarball ($got) does not match SHA256SUMS ($want)"
    sed -i "s/^RELEASE_VERSION=\".*\"\$/RELEASE_VERSION=\"$v\"/; s/^RELEASE_SHA256=\".*\"\$/RELEASE_SHA256=\"$got\"/" "$ROOT/install.sh"
    lint
    echo "Next, yourself: git commit -am 'chore(release): pin v$v in install.sh' && git push"
}
case "${1:-}" in
    lint) lint; exit 0 ;;
    pin) [[ "${2:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || die "usage: release.sh pin VERSION"; pin "$2"; exit 0 ;;
esac
version="${1:-}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || die "usage: release.sh [--ci] VERSION (like 0.1.0 or 0.2.0-rc1)"

found="$(sed -n 's/^M3E_VERSION=//p' "$ROOT/lib/common.sh")"
[[ "$found" == "$version" ]] || die "M3E_VERSION in lib/common.sh is '$found', expected $version"
"$ROOT/scripts/release-notes.sh" "$version" >/dev/null || die "CHANGELOG.md has no section [$version]"
ext_rev="$(sed -n 's/^EXT_REV=\([0-9a-f]*\).*/\1/p' "$ROOT/lib/pins.sh")"
[[ "$ext_rev" =~ ^[0-9a-f]{40}$ ]] || die "EXT_REV in lib/pins.sh is not a full 40-hex commit"
if [[ $ci -eq 0 ]]; then
    [[ -z "$(git -C "$ROOT" status --porcelain)" ]] || die "the working tree is not clean"
    if git -C "$ROOT" rev-parse -q --verify "refs/tags/v$version" >/dev/null; then die "tag v$version already exists"; fi
fi

[[ $ci -eq 0 ]] || { echo "version and pin format consistent: $version"; exit 0; }
case "$version" in
    0.*|*-*) kind="a pre-release" ;;
    *) kind="a stable release" ;;
esac
echo "Ready: v$version will be published as $kind (EXT_REV ${ext_rev:0:12})."
echo "Before tagging: scripts/check-pins.sh (network), and re-check that EXT_REV is the extensions release you want."
echo "Not done by this script (run them yourself, on main):"
echo "  git tag -s v$version -m 'v$version'     # or: git tag -a v$version -m 'v$version'"
echo "  git push origin v$version               # the Release workflow does the rest"
