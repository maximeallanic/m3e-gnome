// Unit tests of material-tint.mjs (node --test; run by contract/tests/test_material.py).
import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
    composite, contrast, luminance, materialRoles, minimalTint, rgbOf, STEPS, worstContrast,
} from '../material-tint.mjs';

const near = (a, b, eps = 1e-9) => assert.ok(Math.abs(a - b) <= eps, `${a} ≉ ${b}`);

test('WCAG 2 luminance and contrast of the reference colours', () => {
    near(luminance([0, 0, 0]), 0);
    near(luminance([1, 1, 1]), 1);
    near(contrast(1, 0), 21);
    // #777777 on white: 4.48:1, the classic just-failing grey.
    near(contrast(luminance(rgbOf('#777777')), 1), 4.478, 1e-3);
    assert.deepEqual(rgbOf('#ff0080').map(c => Math.round(c * 255)), [255, 0, 128]);
    assert.throws(() => rgbOf('red'));
});

test('the composite moves from the backdrop to the surface', () => {
    assert.deepEqual(composite([0, 0, 0], [1, 0.5, 0], 0), [0, 0, 0]);
    assert.deepEqual(composite([0, 0, 0], [1, 0.5, 0], 1), [1, 0.5, 0]);
    assert.deepEqual(composite([1, 1, 1], [0, 0, 0], 0.25), [0.75, 0.75, 0.75]);
});

// A dark surface with light text (dark mode) and a light surface with dark text (light mode), M3-like tones.
const DARK = { surface: rgbOf('#1d2024'), text: rgbOf('#e2e2e6'), secondary: rgbOf('#c4c6cf') };
const LIGHT = { surface: rgbOf('#eceef4'), text: rgbOf('#1a1c1e'), secondary: rgbOf('#43474e') };

for (const [mode, s] of Object.entries({ dark: DARK, light: LIGHT })) {
    test(`minimal tint (${mode}): legible from it upward, not one step below`, () => {
        const contents = [s.text, s.secondary];
        const { tint, legible } = minimalTint(s.surface, contents, 4.6);
        assert.ok(legible);
        assert.ok(tint > 0 && tint < 1, `tint ${tint}`);
        assert.ok(worstContrast(s.surface, contents, tint) >= 4.6);
        assert.ok(worstContrast(s.surface, contents, tint - 1 / STEPS) < 4.6);
        for (let t = tint; t <= 1; t += 1 / STEPS)
            assert.ok(worstContrast(s.surface, contents, t) >= 4.6, `t ${t}`);
    });

    test(`the secondary text binds the tint (${mode})`, () => {
        const both = minimalTint(s.surface, [s.text, s.secondary], 4.6).tint;
        assert.equal(minimalTint(s.surface, [s.secondary], 4.6).tint, both);
        assert.ok(minimalTint(s.surface, [s.text], 4.6).tint <= both);
    });

    test(`any backdrop between black and white keeps the contrast at the minimal tint (${mode})`, () => {
        const contents = [s.text, s.secondary];
        const { tint } = minimalTint(s.surface, contents, 4.6);
        for (let v = 0; v <= 1; v += 1 / 32) {
            for (const backdrop of [[v, v, v], [v, 0, 0], [0, v, 1 - v], [1, v, 0]]) {
                const ground = luminance(composite(backdrop, s.surface, tint));
                for (const c of contents)
                    assert.ok(contrast(luminance(c), ground) >= 4.6 - 1e-9, `${backdrop}`);
            }
        }
    });
}

test('the floor is kept when it already holds the contrast, and rounded up to hundredths', () => {
    const contents = [DARK.text, DARK.secondary];
    const minimal = minimalTint(DARK.surface, contents, 4.6).tint;
    assert.equal(minimalTint(DARK.surface, contents, 4.6, 0.97).tint, 0.97);
    assert.equal(minimalTint(DARK.surface, contents, 4.6, minimal - 0.005).tint, minimal);
    assert.equal(minimalTint(DARK.surface, contents, 4.6, 0.501).tint, Math.max(0.51, minimal));
});

test('a palette that fails on the opaque surface gives an opaque tint, flagged', () => {
    assert.deepEqual(minimalTint(rgbOf('#808080'), [rgbOf('#909090')], 4.5), { tint: 1, legible: false });
});

test('materialRoles: one role per family, per mode, from the palette roles', () => {
    const palette = {
        light: { surface_container: '#eceef4', on_surface: '#1a1c1e', on_surface_variant: '#43474e' },
        dark: { surface_container: '#1d2024', on_surface: '#e2e2e6', on_surface_variant: '#c4c6cf' },
    };
    const materials = {
        bar: {
            role: 'material_bar', floor: 0.8, legibility: 4.6,
            surface: { light: 'surface_container', dark: 'surface_container' },
            content: {
                text: { light: 'on_surface', dark: 'on_surface' },
                secondary: { light: 'on_surface_variant', dark: 'on_surface_variant' },
            },
        },
    };
    const roles = materialRoles(materials, (role, mode) => palette[mode][role]);
    assert.deepEqual(Object.keys(roles), ['material_bar']);
    for (const mode of ['light', 'dark']) {
        const s = mode === 'dark' ? DARK : LIGHT;
        assert.equal(roles.material_bar[mode].hex, palette[mode].surface_container);
        assert.equal(roles.material_bar[mode].opacity, minimalTint(s.surface, [s.text, s.secondary], 4.6, 0.8).tint);
    }
});
