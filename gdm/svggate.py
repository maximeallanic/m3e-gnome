"""SVG gate of the m3e-gnome GDM helper (Python standard library only): accept an SVG only when it is inert.

The greeter (GNOME Shell, as the `gdm` user) renders the icons and, since GNOME Shell 51, the cursor frames handed to
it with librsvg. An SVG can name other resources in many ways (href, url() in a presentation attribute or in CSS, an
entity or a DTD, a stylesheet processing instruction, XInclude, xml:base) and can embed foreign content. Listing what
is forbidden would always miss a spelling, so this gate lists what is allowed and refuses the rest:

- bytes: UTF-8, no NUL; an XML declaration may only say UTF-8;
- XML: well-formed; no DOCTYPE (so no entity and no DTD at all), no processing instruction;
- elements: a short list of static shapes, groups, gradients and clips, all in the SVG namespace, root `svg`
  (no script, style, image, foreignObject, a, animation, filter, text, or element of another namespace);
- attributes: no namespace except xlink:href; no `on...` handler; href only to a fragment of the same document (#id);
  url() only to a fragment (in every attribute, `style` included); no backslash (CSS escape) and no @ rule in `style`;
- bounded depth and element count.

The parser is expat through xml.parsers.expat, with the handlers defusedxml installs for the same purpose (refuse the
DOCTYPE and every entity declaration before anything is expanded); defusedxml itself is not part of the standard
library and the root helper takes no dependency. Nothing is rendered or decoded here.
"""
import re
from xml.parsers import expat

SVG_NS = "http://www.w3.org/2000/svg"
XLINK_NS = "http://www.w3.org/1999/xlink"
SEP = "\n"   # cannot appear in a namespace name or a local name
ELEMENTS = frozenset((
    "svg", "g", "defs", "title", "desc", "path", "rect", "circle", "ellipse", "line", "polyline", "polygon",
    "linearGradient", "radialGradient", "stop", "clipPath", "mask", "use"))
MAX_DEPTH = 32
MAX_ELEMENTS = 20000
FRAGMENT = re.compile(r"#[A-Za-z_][A-Za-z0-9_.:-]{0,127}\Z")
# A url() whose whole argument is a fragment, optionally quoted; anything else spelled "url(" is refused.
URL_FRAGMENT = re.compile(r"url\(\s*(['\"]?)#[A-Za-z_][A-Za-z0-9_.:-]{0,127}\1\s*\)")
URL_ANY = re.compile(r"url\s*\(", re.I)
XML_DECL_ENCODING = re.compile(rb"\A<\?xml[^>]*?encoding\s*=\s*[\"']([^\"']*)[\"']", re.S)


class SvgRejected(Exception):
    pass


def _check_attribute(element, name, value):
    uri, _, local = name.rpartition(SEP)
    if uri and not (uri == XLINK_NS and local == "href"):
        raise SvgRejected(f"attribute of another namespace on <{element}>: {local}")
    if local.lower().startswith("on"):
        raise SvgRejected(f"event handler attribute on <{element}>: {local}")
    if local == "href":
        if not FRAGMENT.match(value):
            raise SvgRejected(f"href on <{element}> is not a fragment of the same document")
        return
    if "\\" in value:
        raise SvgRejected(f"backslash in attribute {local} of <{element}>")
    if len(URL_ANY.findall(value)) != len(URL_FRAGMENT.findall(value)):
        raise SvgRejected(f"url() in attribute {local} of <{element}> is not a fragment of the same document")
    if local == "style" and "@" in value:
        raise SvgRejected(f"at-rule in the style attribute of <{element}>")


def check_svg(data, shown):
    """Raise SvgRejected unless `data` (bytes) is an inert SVG document."""
    if b"\x00" in data:
        raise SvgRejected(f"{shown}: NUL byte")
    try:
        data.decode("utf-8")
    except UnicodeDecodeError:
        raise SvgRejected(f"{shown}: not valid UTF-8") from None
    declared = XML_DECL_ENCODING.match(data.lstrip(b"\xef\xbb\xbf"))
    if declared and declared.group(1).lower() not in (b"utf-8", b"utf8"):
        raise SvgRejected(f"{shown}: declared encoding is not UTF-8")

    state = {"depth": 0, "count": 0}

    def refuse(what):
        def handler(*_args):
            raise SvgRejected(f"{shown}: {what}")
        return handler

    def start(name, attrs):
        uri, _, local = name.rpartition(SEP)
        state["count"] += 1
        state["depth"] += 1
        if state["count"] > MAX_ELEMENTS:
            raise SvgRejected(f"{shown}: more than {MAX_ELEMENTS} elements")
        if state["depth"] > MAX_DEPTH:
            raise SvgRejected(f"{shown}: nested deeper than {MAX_DEPTH}")
        if uri != SVG_NS:
            raise SvgRejected(f"{shown}: element outside the SVG namespace: {local}")
        if local not in ELEMENTS:
            raise SvgRejected(f"{shown}: element not allowed: {local}")
        if state["count"] == 1 and local != "svg":
            raise SvgRejected(f"{shown}: root element is not svg")
        for key, value in attrs.items():
            try:
                _check_attribute(local, key, value)
            except SvgRejected as e:
                raise SvgRejected(f"{shown}: {e}") from None

    def end(_name):
        state["depth"] -= 1

    parser = expat.ParserCreate(encoding="utf-8", namespace_separator=SEP)
    parser.SetParamEntityParsing(expat.XML_PARAM_ENTITY_PARSING_NEVER)
    parser.StartDoctypeDeclHandler = refuse("DOCTYPE")
    parser.EntityDeclHandler = refuse("entity declaration")
    parser.UnparsedEntityDeclHandler = refuse("entity declaration")
    parser.NotationDeclHandler = refuse("notation declaration")
    parser.ExternalEntityRefHandler = refuse("external entity")
    parser.SkippedEntityHandler = refuse("undefined entity")
    parser.ProcessingInstructionHandler = refuse("processing instruction")
    parser.StartElementHandler = start
    parser.EndElementHandler = end
    try:
        parser.Parse(data, True)
    except expat.ExpatError as e:
        raise SvgRejected(f"{shown}: not well-formed XML ({expat.errors.messages.get(e.code, e.code)}, line {e.lineno})") from None
    if state["count"] == 0:
        raise SvgRejected(f"{shown}: empty document")
