// The command line against the reference Pixel colours (SPEC_2025, PHONE, contrast 1.0, seed #7B9F1C): the library must
// reproduce the system colours byte for byte. Run by `npm test` against the bundled palette.mjs.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

const BUNDLE = new URL('../.test/palette.bundle.mjs', import.meta.url).pathname;

test('2025 spec reproduces the reference Pixel colours', () => {
    const dir = mkdtempSync(join(tmpdir(), 'palette-test-'));
    try {
        const cfg = join(dir, 'palette.json');
        writeFileSync(cfg, JSON.stringify({ scheme: 'scheme-tonal-spot', spec: '2025', platform: 'phone', contrast: 1.0,
            fallback_color: '#b7966a', custom_colors: {} }));
        const out = JSON.parse(execFileSync('node', [BUNDLE, '--config', cfg, '--color', '#7B9F1C', '--mode', 'light'],
            { encoding: 'utf8' }));
        assert.equal(out.colors.primary.default.hex, '#1c2800');
        assert.equal(out.colors.on_primary.default.hex, '#cee29d');
        assert.equal(out.colors.surface_container.default.hex, '#eeefe1');
        assert.equal(out.is_dark_mode, false);
    } finally {
        rmSync(dir, { recursive: true });
    }
});
