"""Scalable-cursor gate of the m3e-gnome GDM helper (Python standard library only).

GNOME Shell 51 draws the pointer with StCursor, which reads only
    <data dir>/icons/<theme>/cursors_scalable/<cursor>/metadata.json
and the SVG frames that file names (src/st/st-cursor.c at tag 51.0, load_cursor): a JSON array of objects with
`filename` (string, resolved against the folder of metadata.json), `hotspot_x`, `hotspot_y` (numbers), `nominal_size`
and `delay` (integers). StCursor trusts the file: a missing `filename` is a NULL child name, a missing or zero
`nominal_size` is a division by zero, and `filename` may be any relative path. This gate therefore accepts exactly
those five keys, with types and ranges that leave StCursor nothing to guess, and frames that are plain `.svg` files of
the same folder present in the data set. The frames themselves go through svggate.
"""
import json
import math
import re

MAX_METADATA = 64 * 1024
MAX_FRAME = 256 * 1024       # the largest Googlebook frame is under 7 KiB
MAX_FRAMES = 256
MAX_NOMINAL = 512
MAX_DELAY_MS = 60000
KEYS = frozenset(("filename", "hotspot_x", "hotspot_y", "nominal_size", "delay"))
CURSOR_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_+-]{0,63}$")
FRAME_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.+-]{0,63}\.svg$")
METADATA = "metadata.json"


class CursorRejected(Exception):
    pass


def _no_duplicate_keys(pairs):
    seen = {}
    for key, value in pairs:
        if key in seen:
            raise CursorRejected(f"repeated key {key!r}")
        seen[key] = value
    return seen


def _no_constant(name):
    raise CursorRejected(f"{name} is not a JSON number")


def _integer(frame, key, low, high, where):
    value = frame[key]
    if type(value) is not int or not low <= value <= high:
        raise CursorRejected(f"{where}: {key} must be an integer between {low} and {high}")
    return value


def check_metadata(data, shown):
    """Return the frame file names of a metadata.json (bytes); raise CursorRejected on anything StCursor would guess."""
    if len(data) > MAX_METADATA:
        raise CursorRejected(f"{shown}: {len(data)} bytes exceeds the limit of {MAX_METADATA}")
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        raise CursorRejected(f"{shown}: not valid UTF-8") from None
    try:
        frames = json.loads(text, object_pairs_hook=_no_duplicate_keys, parse_constant=_no_constant)
    except CursorRejected as e:
        raise CursorRejected(f"{shown}: {e}") from None
    except (ValueError, RecursionError):
        raise CursorRejected(f"{shown}: not valid JSON") from None
    if type(frames) is not list or not 1 <= len(frames) <= MAX_FRAMES:
        raise CursorRejected(f"{shown}: must be an array of 1 to {MAX_FRAMES} frames")
    names = []
    for n, frame in enumerate(frames, 1):
        where = f"{shown} frame {n}"
        if type(frame) is not dict:
            raise CursorRejected(f"{where}: not an object")
        unknown = sorted(set(frame) - KEYS)
        if unknown:
            raise CursorRejected(f"{where}: unknown key {unknown[0]!r}")
        for key in ("filename", "hotspot_x", "hotspot_y", "nominal_size"):
            if key not in frame:
                raise CursorRejected(f"{where}: {key} missing")
        name = frame["filename"]
        if type(name) is not str or not FRAME_NAME_RE.match(name) or ".." in name:
            raise CursorRejected(f"{where}: filename must be a plain .svg file name of the same folder")
        size = _integer(frame, "nominal_size", 1, MAX_NOMINAL, where)
        for key in ("hotspot_x", "hotspot_y"):
            value = frame[key]
            if type(value) not in (int, float) or not math.isfinite(value) or not 0 <= value <= size:
                raise CursorRejected(f"{where}: {key} must be a number between 0 and nominal_size")
        delay = _integer(frame, "delay", 0, MAX_DELAY_MS, where) if "delay" in frame else 0
        if len(frames) > 1 and delay < 1:
            raise CursorRejected(f"{where}: an animated cursor needs a delay of at least 1 ms on every frame")
        names.append(name)
    return names


def check_path(parts, shown):
    """Shape of assets/icons/THEME/cursors_scalable/CURSOR/FILE (parts = the path split on '/'): 'metadata' or 'frame'."""
    if len(parts) != 6:
        raise CursorRejected(f"{shown}: scalable cursors are cursors_scalable/CURSOR/metadata.json and its .svg frames, nothing else")
    if not CURSOR_NAME_RE.match(parts[4]):
        raise CursorRejected(f"{shown}: cursor name outside the allowed alphabet")
    if parts[5] == METADATA:
        return "metadata"
    if FRAME_NAME_RE.match(parts[5]) and ".." not in parts[5]:
        return "frame"
    raise CursorRejected(f"{shown}: neither metadata.json nor a plain .svg frame")


def check_folders(tree):
    """Every cursor folder has its metadata.json, and every frame it names is a file of that folder in the data set."""
    folders = {}
    for path in tree:
        parts = path.split("/")
        if len(parts) == 6 and parts[1] == "icons" and parts[3] == "cursors_scalable":
            folders.setdefault("/".join(parts[:5]), set()).add(parts[5])
    for folder in sorted(folders):
        if METADATA not in folders[folder]:
            raise CursorRejected(f"{folder}: no metadata.json")
        for name in check_metadata(tree[f"{folder}/{METADATA}"], f"{folder}/{METADATA}"):
            if name not in folders[folder]:
                raise CursorRejected(f"{folder}/{METADATA}: frame {name!r} is not in this folder")
