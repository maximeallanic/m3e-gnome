// material-palette: Material 3 colour roles computed the way a Pixel computes them, written as matugen render data.
//
// Android 16+ builds its dynamic theme with the 2025 colour spec (SpecVersion.SPEC_2025, platform PHONE) of
// material-color-utilities; matugen 4.2 only implements the 2021 spec. This tool uses the official library (pinned in
// package.json) and emits the JSON that `matugen json <file>` renders templates from, with the same shape matugen
// produces itself (colors.<role>.{default,light,dark}.{hex,red,green,blue,…}, mode, is_dark_mode), so templates stay
// unchanged.
//
// Usage:
//   palette.mjs --config FILE (--image FILE | --color HEX) --mode light|dark [--scheme NAME] [--contrast LEVEL]
//               [--swatch NAME=HEX[:SCHEME][,…]] [--output FILE]
//
// --contrast replaces the contrast level of the settings (material-color-utilities contrastLevel, -1 to 1; Android's
// "high" contrast is 1, "medium" 0.5): material-sync passes 1 while org.gnome.desktop.a11y.interface high-contrast is
// on (audit CON-01), so every surface drawn from the palette (Shell, GTK, Qt, GDM) follows the accessibility setting.
//
// --scheme replaces the scheme of the settings for the palette itself (an accent of Settings may ask for its own, e.g.
// slate → scheme-content); custom colours keep the scheme of the settings, so they stay colours.
//
// --swatch adds, to every palette, the colour an accent of Settings really gives: accent_swatch_<NAME> is the primary
// role of the palette seeded by HEX in SCHEME (the scheme of the settings without one), at the same spec, platform and
// contrast, in each mode. Settings draws its accent discs in libadwaita's colours; an accent whose palette is seeded by
// another colour (bin/material_accent.py, SEEDS) shows this one instead (overrides/accent-swatch-gtk4.template).
//
// Seed extraction follows Android's WallpaperColors: the image is scaled down to at most 112×112 pixels of area,
// quantized with QuantizerCelebi (128 colours) and ranked by Score.

import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import {
    argbFromHex, argbFromRgb, Blend, blueFromArgb, DynamicColor, greenFromArgb, Hct, hexFromArgb,
    MaterialDynamicColors, QuantizerCelebi, redFromArgb, SchemeContent, SchemeExpressive, SchemeFidelity,
    SchemeFruitSalad, SchemeMonochrome, SchemeNeutral, SchemeRainbow, SchemeTonalSpot, SchemeVibrant, Score,
} from '@material/material-color-utilities';

import MATERIAL_TABLE from './materials.json' with { type: 'json' };
import { materialRoles } from './material-tint.mjs';
import { terminalRoles } from './terminal-ansi.mjs';

const SCHEMES = {
    'scheme-content': SchemeContent, 'scheme-expressive': SchemeExpressive, 'scheme-fidelity': SchemeFidelity,
    'scheme-fruit-salad': SchemeFruitSalad, 'scheme-monochrome': SchemeMonochrome, 'scheme-neutral': SchemeNeutral,
    'scheme-rainbow': SchemeRainbow, 'scheme-tonal-spot': SchemeTonalSpot, 'scheme-vibrant': SchemeVibrant,
};

// WallpaperColors.MAX_WALLPAPER_EXTRACTION_AREA (frameworks/base, core/java/android/app/WallpaperColors.java).
const EXTRACTION_AREA = 112 * 112;

// SystemUI's extra roles (frameworks/libs/systemui, monet/CustomDynamicColors.java, android17-release):
// palette, tone in light / dark, opacity in light / dark. Used by the shade (tiles, notifications, sliders).
const SYSTEMUI_ROLES = {
    surface_effect_0: { palette: 'primaryPalette', tone: [90, 20], opacity: [0.5, 0.5] },
    surface_effect_1: { palette: 'neutralPalette', tone: [98, 6], opacity: [0.54, 0.54] },
    surface_effect_2: { palette: 'primaryPalette', tone: [100, 90], opacity: [0.32, 0.15] },
    surface_effect_3: { palette: 'primaryPalette', tone: [40, 90], opacity: [0.15, 0.10] },
};

function parseArgs(argv) {
    const args = {};
    for (let i = 0; i < argv.length; i += 2) {
        const key = argv[i];
        if (!key.startsWith('--') || argv[i + 1] === undefined)
            throw new Error(`bad argument: ${key}`);
        args[key.slice(2)] = argv[i + 1];
    }
    if (!args.config || !args.mode || (!args.image === !args.color))
        throw new Error('usage: palette.mjs --config FILE (--image FILE | --color HEX) --mode light|dark [--scheme NAME] [--contrast LEVEL] [--swatch NAME=HEX[:SCHEME][,…]] [--output FILE]');
    if (args.contrast !== undefined) {
        const level = Number(args.contrast);
        if (!(args.contrast.trim() !== '' && level >= -1 && level <= 1))
            throw new Error(`contrast must be a number from -1 to 1, not ${args.contrast}`);
        args.contrast = level;
    }
    if (!['light', 'dark'].includes(args.mode))
        throw new Error(`mode must be light or dark, not ${args.mode}`);
    args.swatch = args.swatch === undefined ? [] : args.swatch.split(',').map(parseSwatch);
    return args;
}

function parseSwatch(text) {
    const m = /^([a-z][a-z0-9_]*)=(#[0-9a-fA-F]{6})(?::([a-z-]+))?$/.exec(text);
    if (!m)
        throw new Error(`swatch must be NAME=#RRGGBB[:SCHEME], not ${text}`);
    return { name: m[1], color: m[2], scheme: m[3] };
}

function imagePixels(path) {
    const probe = execFileSync('ffprobe', ['-v', 'error', '-select_streams', 'v:0', '-show_entries',
        'stream=width,height', '-of', 'csv=p=0', path], { encoding: 'utf8' }).trim().split('\n')[0];
    const [w, h] = probe.split(',').map(Number);
    if (!(w > 0 && h > 0))
        throw new Error(`cannot read image size: ${path}`);
    const scale = Math.min(1, Math.sqrt(EXTRACTION_AREA / (w * h)));
    const sw = Math.max(1, Math.round(w * scale)), sh = Math.max(1, Math.round(h * scale));
    const raw = execFileSync('ffmpeg', ['-v', 'error', '-i', path, '-frames:v', '1', '-vf', `scale=${sw}:${sh}:flags=area`,
        '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], { maxBuffer: 64 * 1024 * 1024 });
    const pixels = [];
    for (let i = 0; i + 2 < raw.length; i += 3)
        pixels.push(argbFromRgb(raw[i], raw[i + 1], raw[i + 2]));
    return pixels;
}

function seedFromImage(path, fallback) {
    const quantized = QuantizerCelebi.quantize(imagePixels(path), 128);
    return Score.score(quantized, { desired: 4, fallbackColorARGB: fallback, filter: true })[0];
}

function colorEntry(argb, opacity) {
    const hex = hexFromArgb(argb);
    const entry = {
        hex, hex_stripped: hex.slice(1),
        red: String(redFromArgb(argb)), green: String(greenFromArgb(argb)), blue: String(blueFromArgb(argb)),
        alpha: '1',
    };
    if (opacity !== undefined)
        entry.opacity = String(opacity);
    return entry;
}

const snake = name => name.replace(/[A-Z]/g, c => `_${c.toLowerCase()}`).replace(/(\D)(\d)/g, '$1_$2');

function schemes(seed, cfg, scheme = cfg.scheme) {
    const Scheme = SCHEMES[scheme];
    if (!Scheme)
        throw new Error(`unknown scheme ${scheme}`);
    const hct = Hct.fromInt(seed);
    return {
        light: new Scheme(hct, false, cfg.contrast, cfg.spec, cfg.platform),
        dark: new Scheme(hct, true, cfg.contrast, cfg.spec, cfg.platform),
    };
}

function main() {
    const args = parseArgs(process.argv.slice(2));
    const settings = JSON.parse(readFileSync(args.config, 'utf8'));
    const cfg = args.contrast === undefined ? settings : { ...settings, contrast: args.contrast };
    const fallback = argbFromHex(cfg.fallback_color);
    const seed = args.image ? seedFromImage(args.image, fallback) : argbFromHex(args.color);
    const s = schemes(seed, cfg, args.scheme ?? cfg.scheme);
    const mdc = new MaterialDynamicColors();
    const colors = {};
    const put = (name, light, dark, opacity = [undefined, undefined]) => {
        const l = colorEntry(light, opacity[0]), d = colorEntry(dark, opacity[1]);
        colors[name] = { light: l, dark: d, default: args.mode === 'dark' ? d : l };
    };

    // Every role MaterialDynamicColors exposes (allColors leaves out shadow, scrim, surface_variant… in the 2025 spec).
    for (const key of Object.getOwnPropertyNames(MaterialDynamicColors.prototype)) {
        const dc = key === 'constructor' || typeof mdc[key] !== 'function' || mdc[key].length ? null : mdc[key]();
        if (dc instanceof DynamicColor)
            put(snake(dc.name), dc.getArgb(s.light), dc.getArgb(s.dark));
    }
    put('source_color', seed, seed);
    // Accent discs of Settings: the primary role of the palette each accent gives (--swatch).
    for (const sw of args.swatch) {
        const ss = schemes(argbFromHex(sw.color), cfg, sw.scheme ?? cfg.scheme);
        put(`accent_swatch_${sw.name}`, mdc.primary().getArgb(ss.light), mdc.primary().getArgb(ss.dark));
    }
    for (const [name, role] of Object.entries(SYSTEMUI_ROLES)) {
        const tone = isDark => s[isDark ? 'dark' : 'light'][role.palette].tone(role.tone[isDark ? 1 : 0]);
        put(name, tone(false), tone(true), role.opacity);
    }
    // Blurred material (contract/tokens/material.json): one role per family, the surface's colour with the
    // lowest tint keeping its content legible over any backdrop as its opacity (material-tint.mjs).
    const materials = materialRoles(MATERIAL_TABLE.materials, (role, mode) => {
        if (!colors[role])
            throw new Error(`material table names an unknown palette role: ${role}`);
        return colors[role][mode].hex;
    });
    for (const [name, m] of Object.entries(materials))
        put(name, argbFromHex(m.light.hex), argbFromHex(m.dark.hex), [m.light.opacity, m.dark.opacity]);
    // Custom colours, computed like matugen's [config.custom_colors] (src/color/color.rs, make_custom_color): the colour
    // is harmonized toward the seed if `blend`, a scheme of the same variant and spec is built from it, and its primary
    // roles become <name>, on_<name>, <name>_container, on_<name>_container. <name>_harmonized is the colour itself after
    // harmonization: its own tone and chroma, only the hue moved toward the seed (Blend.harmonize keeps both), for
    // palettes whose look rests on the tones of their colours rather than on a role tone (terminal).
    for (const [name, c] of Object.entries(cfg.custom_colors ?? {})) {
        const original = argbFromHex(c.color);
        const harmonized = c.blend ? Blend.harmonize(original, seed) : original;
        const cs = schemes(harmonized, cfg);
        const role = r => [mdc[r]().getArgb(cs.light), mdc[r]().getArgb(cs.dark)];
        put(name, ...role('primary'));
        put(`on_${name}`, ...role('onPrimary'));
        put(`${name}_container`, ...role('primaryContainer'));
        put(`on_${name}_container`, ...role('onPrimaryContainer'));
        put(`${name}_harmonized`, harmonized, harmonized);
        put(`${name}_source`, original, original);
        put(`${name}_value`, original, original);
    }
    // Terminal roles (COL-06): the ANSI colours at a minimum contrast over the terminal's real background (terminal-ansi.mjs).
    if (cfg.terminal) {
        const hexOf = (role, mode) => {
            if (!colors[role])
                throw new Error(`terminal palette names an unknown role: ${role}`);
            return colors[role][mode].hex;
        };
        const neutral = { light: s.light.neutralVariantPalette.tone(50), dark: s.dark.neutralVariantPalette.tone(50) };
        for (const [name, [light, dark]] of Object.entries(terminalRoles(cfg.terminal, neutral, hexOf, cfg.terminal.colors)))
            put(name, light, dark);
    }

    const out = JSON.stringify({ colors, mode: args.mode, is_dark_mode: args.mode === 'dark' }, null, 1);
    if (args.output)
        writeFileSync(args.output, out);
    else
        process.stdout.write(out + '\n');
}

try {
    main();
} catch (e) {
    process.stderr.write(`material-palette: ${e.message}\n`);
    process.exit(1);
}
