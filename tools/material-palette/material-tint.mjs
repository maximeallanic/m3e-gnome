// Tints of the blurred material (contract/tokens/material.json), computed from the palette when
// material-palette generates it, for both modes.
//
// A blurred surface is its colour laid at an opacity t over the blurred backdrop (St and the blur's cover blend on sRGB
// values). Over any backdrop that composite lies between the composites over black and over white, channel by
// channel, and so does its relative luminance: the content's contrast over the surface is at its lowest over one of
// those two. The tint of a family is therefore the lowest opacity, at or above the family's floor, that keeps every
// content role at the family's contrast over a black and over a white backdrop: from it upward, the content is
// legible whatever the blur shows. Opacities are counted in hundredths and rounded up (the 0.1 of margin in the
// tokens' contrast absorbs the 8-bit compositing).
//
// Pure functions without imports: palette.mjs imports them, and the tests (tests/test_material_tint.mjs, run by
// contract/tests/test_material.py) run them on plain colours.

export const STEPS = 100;
const BLACK = [0, 0, 0];
const WHITE = [1, 1, 1];

// [r, g, b] in 0..1 of a #rrggbb colour.
export function rgbOf(hex) {
    const m = /^#?([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(hex);
    if (!m)
        throw new Error(`not a #rrggbb colour: ${hex}`);
    return m.slice(1).map(h => parseInt(h, 16) / 255);
}

// WCAG 2 relative luminance of an sRGB colour.
export function luminance([r, g, b]) {
    const linear = c => c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
    return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b);
}

// WCAG 2 contrast ratio of two relative luminances.
export function contrast(a, b) {
    return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
}

// The surface laid at opacity t over the backdrop.
export function composite(backdrop, surface, t) {
    return backdrop.map((c, i) => c + (surface[i] - c) * t);
}

// Lowest contrast of the content colours over the surface at opacity t, over a black and over a white backdrop.
export function worstContrast(surface, contents, t) {
    const grounds = [BLACK, WHITE].map(b => luminance(composite(b, surface, t)));
    return Math.min(...contents.flatMap(c => grounds.map(g => contrast(luminance(c), g))));
}

// Lowest opacity in hundredths, at or above `floor`, that keeps every content colour at `ratio` over both backdrops;
// 1 when even the opaque surface does not (the palette's own contrast is then the limit: `legible` says so).
export function minimalTint(surface, contents, ratio, floor = 0) {
    for (let k = Math.ceil(floor * STEPS - 1e-9); k <= STEPS; k++) {
        if (worstContrast(surface, contents, k / STEPS) >= ratio)
            return {tint: k / STEPS, legible: true};
    }
    return {tint: 1, legible: false};
}

// Palette roles of the material table (outils/material-palette/materials.json `materials`), from `hexOf(role, mode)`
// giving a palette role's #rrggbb colour in a mode: {role name: {light: {hex, opacity}, dark: {hex, opacity}}}.
export function materialRoles(materials, hexOf) {
    const roles = {};
    for (const family of Object.values(materials)) {
        const entry = {};
        for (const mode of ['light', 'dark']) {
            const hex = hexOf(family.surface[mode], mode);
            const contents = Object.values(family.content).map(c => rgbOf(hexOf(c[mode], mode)));
            const {tint} = minimalTint(rgbOf(hex), contents, family.legibility, family.floor);
            entry[mode] = {hex, opacity: tint};
        }
        roles[family.role] = entry;
    }
    return roles;
}
