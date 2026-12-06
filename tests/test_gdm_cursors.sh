#!/usr/bin/env bash
# GDM privilege boundary, scalable cursors: GNOME Shell 51 reads cursors only from
# icons/<theme>/cursors_scalable/<name>/metadata.json and the SVG frames it names (st-cursor.c), so the greeter needs
# them, and the root helper must accept them as DATA only: exact path shape, the exact fields StCursor reads, frames
# that are plain files of the same folder, and SVG that cannot reach anything outside itself. The same SVG gate checks
# the icon theme. Most cases run the gate alone (ingest.py check); a few go through the helper to prove a refusal
# leaves the fake system untouched.
set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=tests/gdm_lib.sh
source "$TESTS_DIR/gdm_lib.sh"

for tool in dpkg-divert update-alternatives glib-compile-resources gresource dconf; do
    if ! command -v "$tool" >/dev/null 2>&1; then echo "skipped: $tool not installed (apt install dpkg libglib2.0-dev-bin libglib2.0-bin dconf-cli)"; exit 0; fi
done

gdm_setup
trap t_teardown EXIT
INGEST=(python3 -I "$GDM_SRC/ingest.py")
D="$T_ROOT/data"
CS="$D/assets/icons/Googlebook/cursors_scalable"
SVG_NS='xmlns="http://www.w3.org/2000/svg"'
fresh() { rm -rf -- "${D:?}"; gdm_make_data "$D"; }
refuses() { # description : the gate alone
    local out rc
    out="$("${INGEST[@]}" check "$D" 2>&1)"; rc=$?
    if ((rc == 1)) && grep -q 'refused' <<<"$out"; then pass "refused: $1"; else fail "not refused: $1 (rc=$rc: $out)"; fi
}
meta() { printf '%s' "$1" >"$CS/default/metadata.json"; }           # replaces the metadata of the still cursor
frame() { printf '%s' "$1" >"$CS/default/default.svg"; }            # replaces its only frame
icon() { printf '%s' "$1" >"$D/assets/icons/Material-Symbols/symbolic/actions/go-next-symbolic.svg"; }
GOOD='"filename": "default.svg", "hotspot_x": 4.5, "hotspot_y": 3.5, "nominal_size": 24'

echo "== accepted"
fresh
check "the fixture with a still and an animated scalable cursor is accepted" "${INGEST[@]}" check "$D"
"${INGEST[@]}" ingest "$D" "$T_ROOT/staged" >/dev/null 2>&1
check "…and staged byte for byte" bash -c "cd '$D' && find assets/icons/Googlebook/cursors_scalable -type f | sort | while read -r f; do cmp -s \"\$f\" '$T_ROOT/staged/'\"\$f\" || exit 1; done"
check "…as 0644 files" bash -c "[ \"\$(stat -c %a '$T_ROOT/staged/assets/icons/Googlebook/cursors_scalable/wait/metadata.json')\" = 644 ]"
fresh; meta "[{$GOOD, \"delay\": 0}]"; check "a still cursor may carry delay 0" "${INGEST[@]}" check "$D"
fresh; frame "<?xml version=\"1.0\" encoding=\"UTF-8\"?><svg $SVG_NS xmlns:xlink=\"http://www.w3.org/1999/xlink\"><defs><linearGradient id=\"a\"><stop offset=\"0\" stop-color=\"#fff\"/></linearGradient><path id=\"p\" d=\"M0 0h1\"/></defs><use xlink:href=\"#p\" fill=\"url(#a)\"/><g style=\"fill: url( '#a' )\"><use href=\"#p\"/></g></svg>"
check "internal references (#fragment href, url(#id)) are accepted" "${INGEST[@]}" check "$D"

echo "== path shape"
fresh; cp "$CS/default/default.svg" "$CS/loose.svg"; refuses "a file directly in cursors_scalable"
fresh; mkdir "$CS/default/deep"; cp "$CS/default/default.svg" "$CS/default/deep/x.svg"; refuses "a folder inside a cursor folder"
fresh; printf 'x' >"$CS/default/readme.txt"; refuses "a file that is neither metadata.json nor an SVG"
fresh; gdm_make_png "$CS/default/default.png" 8 8; refuses "a PNG frame"
fresh; rm "$CS/default/metadata.json"; refuses "a cursor folder without metadata.json"
fresh; mv "$CS/default" "$CS/de fault"; refuses "a cursor name with a space"
fresh; mv "$CS/default" "$CS/.default"; refuses "a hidden cursor folder"
fresh; cp "$CS/default/metadata.json" "$CS/default/Metadata.JSON"; refuses "metadata under another spelling"
fresh; mkdir -p "$D/assets/fonts/GoogleSansFlex/cursors_scalable/x"; cp "$CS/default/"* "$D/assets/fonts/GoogleSansFlex/cursors_scalable/x/"; refuses "scalable cursors outside an icon theme"
fresh; mv "$CS/default/metadata.json" "$T_ROOT/m.json"; ln -s "$T_ROOT/m.json" "$CS/default/metadata.json"; refuses "symlinked metadata.json"
fresh; ln -s ../wait/wait-01.svg "$CS/default/alias.svg"; refuses "symlinked frame (the user side must resolve aliases)"
fresh; ln "$CS/default/default.svg" "$T_ROOT/hard.svg"; refuses "hard-linked frame"
fresh; ln -s default "$CS/arrow"; refuses "symlinked cursor folder"
fresh; head -c $((300 * 1024)) /dev/zero | tr '\0' ' ' >>"$CS/default/default.svg"; refuses "oversized frame"
fresh; { printf '['; head -c $((70 * 1024)) /dev/zero | tr '\0' ' '; printf '{%s}]' "$GOOD"; } >"$CS/default/metadata.json"; refuses "oversized metadata"

echo "== metadata.json: exactly what StCursor reads"
fresh; meta 'not json'; refuses "not JSON"
fresh; meta "{$GOOD}"; refuses "root is an object, not the array of frames"
fresh; meta '[]'; refuses "no frame"
fresh; meta '["default.svg"]'; refuses "a frame that is not an object"
fresh; meta "[{$GOOD, \"exec\": \"x\"}]"; refuses "unknown key"
fresh; meta "[{$GOOD, \"nominal_size\": 24}]"; refuses "repeated key"
fresh; meta '[{"hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24}]'; refuses "frame without filename (StCursor would dereference NULL)"
fresh; meta '[{"filename": "default.svg", "hotspot_x": 1, "hotspot_y": 1}]'; refuses "frame without nominal_size (StCursor divides by it)"
fresh; meta '[{"filename": "default.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 0}]'; refuses "nominal_size 0"
fresh; meta '[{"filename": "default.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": -24}]'; refuses "negative nominal_size"
fresh; meta '[{"filename": "default.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 100000}]'; refuses "absurd nominal_size"
fresh; meta '[{"filename": "default.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24.5}]'; refuses "fractional nominal_size"
fresh; meta '[{"filename": "default.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": "24"}]'; refuses "nominal_size as a string"
fresh; meta '[{"filename": "default.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": true}]'; refuses "nominal_size as a boolean"
fresh; meta '[{"filename": "default.svg", "hotspot_x": -1, "hotspot_y": 1, "nominal_size": 24}]'; refuses "negative hotspot"
fresh; meta '[{"filename": "default.svg", "hotspot_x": 1e9, "hotspot_y": 1, "nominal_size": 24}]'; refuses "hotspot far outside the cursor"
fresh; meta '[{"filename": "default.svg", "hotspot_x": NaN, "hotspot_y": 1, "nominal_size": 24}]'; refuses "NaN hotspot"
fresh; meta '[{"filename": "default.svg", "hotspot_x": "1", "hotspot_y": 1, "nominal_size": 24}]'; refuses "hotspot as a string"
fresh; meta "[{$GOOD, \"delay\": -1}]"; refuses "negative delay"
fresh; meta "[{$GOOD, \"delay\": 1.5}]"; refuses "fractional delay"
fresh; meta "[{$GOOD, \"delay\": 99999999}]"; refuses "absurd delay"
fresh; printf '[{"filename": "wait-01.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24, "delay": 0}, {"filename": "wait-02.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24, "delay": 0}]' >"$CS/wait/metadata.json"; refuses "animation without a delay (a busy loop in the greeter)"
fresh; meta '[{"filename": "../wait/wait-01.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24}]'; refuses "filename leaving the folder"
fresh; meta '[{"filename": "/etc/passwd", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24}]'; refuses "absolute filename"
fresh; meta '[{"filename": "sub/default.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24}]'; refuses "filename with a directory"
fresh; meta '[{"filename": "metadata.json", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24}]'; refuses "filename that is not an SVG"
fresh; meta '[{"filename": "missing.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24}]'; refuses "filename of a frame that is not there"
fresh; meta '[{"filename": 7, "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24}]'; refuses "filename that is not a string"
fresh; printf '[{"filename": "d\xe9faut.svg", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24}]' >"$CS/default/metadata.json"; refuses "metadata that is not UTF-8"
fresh; python3 -c 'import sys; sys.stdout.write("[" * 30000 + "]" * 30000)' >"$CS/default/metadata.json"; refuses "deeply nested JSON"
fresh; python3 -c 'import sys; sys.stdout.write("[" + ",".join(["{\"filename\": \"default.svg\", \"hotspot_x\": 1, \"hotspot_y\": 1, \"nominal_size\": 24, \"delay\": 1}"] * 300) + "]")' >"$CS/default/metadata.json"; refuses "too many frames"

echo "== SVG frames: inert, or refused"
fresh; frame "<svg $SVG_NS><path d=\"M0 0\"></svg>"; refuses "XML that is not well-formed"
fresh; frame "<!DOCTYPE svg PUBLIC \"-//W3C//DTD SVG 1.1//EN\" \"http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd\"><svg $SVG_NS/>"; refuses "DOCTYPE"
fresh; frame "<!DOCTYPE svg [<!ENTITY x SYSTEM \"file:///etc/passwd\">]><svg $SVG_NS><title>&x;</title></svg>"; refuses "external entity"
fresh; frame "<!DOCTYPE svg [<!ENTITY a \"aaaaaaaaaa\"><!ENTITY b \"&a;&a;&a;&a;&a;&a;&a;&a;\">]><svg $SVG_NS><title>&b;</title></svg>"; refuses "entity expansion"
fresh; frame "<?xml-stylesheet href=\"http://x.invalid/a.css\" type=\"text/css\"?><svg $SVG_NS/>"; refuses "stylesheet processing instruction"
fresh; frame "<svg $SVG_NS><script>alert(1)</script></svg>"; refuses "script element"
fresh; frame "<svg $SVG_NS><foreignObject><body xmlns=\"http://www.w3.org/1999/xhtml\"/></foreignObject></svg>"; refuses "foreignObject"
fresh; frame "<svg $SVG_NS><image href=\"file:///etc/passwd\"/></svg>"; refuses "image with an external file"
fresh; frame "<svg $SVG_NS><image href=\"data:image/png;base64,AAAA\"/></svg>"; refuses "image with embedded data"
fresh; frame "<svg $SVG_NS><image href=\"#a\"/></svg>"; refuses "image element at all"
fresh; frame "<svg $SVG_NS><use href=\"wait-01.svg#a\"/></svg>"; refuses "use of another file"
fresh; frame "<svg $SVG_NS xmlns:xlink=\"http://www.w3.org/1999/xlink\"><use xlink:href=\"http://x.invalid/a.svg#a\"/></svg>"; refuses "xlink:href to the network"
fresh; frame "<svg $SVG_NS xmlns:q=\"http://www.w3.org/1999/xlink\"><use q:href=\"/etc/passwd\"/></svg>"; refuses "xlink:href under another prefix"
fresh; frame "<svg $SVG_NS><style>@import url(http://x.invalid/a.css);</style></svg>"; refuses "style element"
fresh; frame "<svg $SVG_NS><path d=\"M0 0\" style=\"fill: url(http://x.invalid/a.svg#a)\"/></svg>"; refuses "external url() in a style attribute"
fresh; frame "<svg $SVG_NS><path d=\"M0 0\" fill=\"url( 'file:///etc/passwd#a' )\"/></svg>"; refuses "external url() in a paint attribute"
fresh; frame "<svg $SVG_NS><path d=\"M0 0\" style=\"fill: URL(a.svg#a)\"/></svg>"; refuses "upper-case external url()"
fresh; frame "<svg $SVG_NS><path d=\"M0 0\" style=\"fill: u\\72l(a.svg#a)\"/></svg>"; refuses "CSS escape in a style attribute"
fresh; frame "<svg $SVG_NS onload=\"x()\"/>"; refuses "event handler attribute"
fresh; frame "<svg $SVG_NS xmlns:xi=\"http://www.w3.org/2001/XInclude\"><xi:include href=\"/etc/passwd\" parse=\"text\"/></svg>"; refuses "xi:include"
fresh; frame "<svg $SVG_NS xml:base=\"file:///etc/\"/>"; refuses "xml:base"
fresh; frame "<svg $SVG_NS><a href=\"#x\"><path d=\"M0 0\"/></a></svg>"; refuses "link element"
fresh; frame "<svg $SVG_NS><animate attributeName=\"href\" to=\"http://x.invalid\"/></svg>"; refuses "animation element"
fresh; frame "<svg><path d=\"M0 0\"/></svg>"; refuses "root outside the SVG namespace"
fresh; frame "<html xmlns=\"http://www.w3.org/1999/xhtml\"/>"; refuses "root that is not svg"
fresh; printf '<svg %s><title>a\0b</title></svg>' "$SVG_NS" >"$CS/default/default.svg"; refuses "NUL byte"
fresh; printf '<svg %s><title>\xff</title></svg>' "$SVG_NS" >"$CS/default/default.svg"; refuses "invalid UTF-8"
fresh; printf '<?xml version="1.0" encoding="UTF-16"?><svg %s/>' "$SVG_NS" | iconv -f UTF-8 -t UTF-16 >"$CS/default/default.svg"; refuses "UTF-16 document"
fresh; frame "<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?><svg $SVG_NS/>"; refuses "declared encoding other than UTF-8"
fresh; python3 -c 'import sys; n = 200; sys.stdout.write("<svg xmlns=\"http://www.w3.org/2000/svg\">" + "<g>" * n + "</g>" * n + "</svg>")' >"$CS/default/default.svg"; refuses "absurd nesting"

echo "== the icon theme goes through the same SVG gate"
fresh; icon "<svg $SVG_NS><image href=\"data:image/svg+xml;base64,AAAA\"/></svg>"; refuses "icon embedding data (accepted by the old pattern check)"
fresh; icon "<svg $SVG_NS><style>@import 'http://x.invalid/a.css';</style></svg>"; refuses "icon with a style element (accepted by the old pattern check)"
fresh; icon "<!DOCTYPE svg [<!ENTITY x SYSTEM \"file:///etc/passwd\">]><svg $SVG_NS><title>&x;</title></svg>"; refuses "icon with an external entity (accepted by the old pattern check)"
fresh; icon "<svg $SVG_NS><path d=\"M0 0\" fill=\"url(/etc/passwd#a)\"/></svg>"; refuses "icon with an external url() (accepted by the old pattern check)"

echo "== through the helper: a refusal leaves the system untouched, an accepted set is installed"
GR="$T_ROOT/root"; gdm_make_root "$GR" debian; gdm_install_helper_into "$GR"
gdm_snapshot "$GR" >"$T_ROOT/clean.snap"
for case in meta frame; do
    fresh
    if [[ "$case" == meta ]]; then meta '[{"filename": "../../../../../../etc/passwd", "hotspot_x": 1, "hotspot_y": 1, "nominal_size": 24}]'
    else frame "<svg $SVG_NS><script>x</script></svg>"; fi
    gdm_run apply --from "$D" >/dev/null 2>&1; rc=$?
    check "helper apply refuses hostile cursor $case" test "$rc" -ne 0
    gdm_snapshot "$GR" | grep -v 'diversions-old\|run/m3e-gdm.lock' >"$T_ROOT/now.snap"
    check "…and the system is untouched" cmp -s "$T_ROOT/clean.snap" "$T_ROOT/now.snap"
done
fresh
gdm_ok apply --from "$D"
dest="$GR/usr/local/share/icons/Googlebook/cursors_scalable"
check "the scalable cursors are where StCursor looks (a system data directory)" cmp -s "$CS/wait/metadata.json" "$dest/wait/metadata.json"
check "…with their frames" cmp -s "$CS/wait/wait-02.svg" "$dest/wait/wait-02.svg"
gdm_ok restore --remove-helper
check "restore removes them" test ! -e "$GR/usr/local/share/icons/Googlebook"

echo
if ((FAILS)); then echo "gdm cursors: $FAILS failure(s)"; exit 1; fi
echo "gdm cursors: all checks passed"
