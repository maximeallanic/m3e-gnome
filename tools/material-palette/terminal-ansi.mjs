// Terminal palette roles (audit COL-06): every colour of the 16 ANSI slots reaches a minimum contrast over the terminal's
// real background, in each mode, instead of inheriting whatever tone its Nord seed or its Material role has.
//
// Method: Material's own contrast utilities (material-color-utilities Contrast, the tone arithmetic behind its contrast
// levels). A colour keeps its hue and chroma, and only its tone moves, to the nearest tone that reaches the ratio over
// the background (lighter in a dark terminal, darker in a light one); a tone that already reaches it is kept. The ratio
// is then checked on the emitted 8-bit hex (WCAG 2 relative luminance, material-tint.mjs) and the tone nudged until the
// quantized colour passes too.
//
// Roles per custom colour <name>: <name>_terminal (normal, ANSI 1-6) and <name>_terminal_bright (ANSI 9-14: a higher
// ratio in a dark terminal, where the bright variants are the lighter ones; the same colour in a light one).
// Neutral roles terminal_black, terminal_bright_black, terminal_white, terminal_bright_white (ANSI 0, 8, 7, 15) take the
// hue and chroma of the scheme's neutral variant palette and the ratios of config.terminal.neutral.
//
// The rule is for text: ANSI 0 and 7 are also drawn as backgrounds by TUIs, and no combination of two ANSI colours is
// guaranteed (only foreground over the terminal background is).
import { argbFromHex, Contrast, Hct, hexFromArgb } from '@material/material-color-utilities';

import { contrast, luminance, rgbOf } from './material-tint.mjs';

const STEP = 0.25;   // tone nudge when the quantized hex falls short
const LIMIT = 100;

const lum = hex => luminance(rgbOf(hex));

// The tone, on the colour's own hue and chroma, that reaches `ratio` over `background` (hex), moving from `start` only
// when needed, away from the background.
export function toneFor(hue, chroma, start, background, ratio) {
    const bgTone = Hct.fromInt(argbFromHex(background)).tone;
    const lighterBg = bgTone < 50;                  // dark terminal: text must be lighter than the background
    let tone = lighterBg ? Math.max(start, Contrast.lighterUnsafe(bgTone, ratio)) : Math.min(start, Contrast.darkerUnsafe(bgTone, ratio));
    for (let i = 0; i < LIMIT * 4; i++) {
        const hex = hexFromArgb(Hct.from(hue, chroma, tone).toInt());
        if (contrast(lum(hex), lum(background)) >= ratio)
            return { tone, hex };
        tone += lighterBg ? STEP : -STEP;
        if (tone < 0 || tone > 100)
            break;
    }
    throw new Error(`no tone reaches ${ratio}:1 over ${background}`);
}

// roles: {name: {light, dark}} of hex; returns {name: [lightArgb, darkArgb]} of the terminal roles.
export function terminalRoles(config, neutral, hexOf, customs) {
    const out = {};
    const put = (name, light, dark) => { out[name] = [argbFromHex(light), argbFromHex(dark)]; };
    const bg = { light: hexOf(config.background.light, 'light'), dark: hexOf(config.background.dark, 'dark') };
    const solve = (hex, ratio, mode) => {
        const hct = Hct.fromInt(argbFromHex(hex));
        return toneFor(hct.hue, hct.chroma, hct.tone, bg[mode], ratio).hex;
    };
    for (const name of customs) {
        const source = mode => hexOf(`${name}_harmonized`, mode);
        const normalLight = solve(hexOf(name, 'light'), config.ratio, 'light');
        const normalDark = solve(source('dark'), config.ratio, 'dark');
        put(`${name}_terminal`, normalLight, normalDark);
        put(`${name}_terminal_bright`, normalLight, solve(hexOf(`on_${name}_container`, 'dark'), config.bright_ratio, 'dark'));
    }
    const grey = { light: hexFromArgb(neutral.light), dark: hexFromArgb(neutral.dark) };
    const at = (mode, ratio) => {
        const hct = Hct.fromInt(argbFromHex(grey[mode]));
        const start = mode === 'dark' ? 0 : 100;
        return toneFor(hct.hue, hct.chroma, start, bg[mode], ratio).hex;
    };
    const ratios = config.neutral;
    for (const [name, key] of [['terminal_black', 'black'], ['terminal_bright_black', 'bright_black'],
        ['terminal_white', 'white'], ['terminal_bright_white', 'bright_white']])
        put(name, at('light', ratios[key].light), at('dark', ratios[key].dark));
    return out;
}
