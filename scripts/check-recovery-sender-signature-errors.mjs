import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

// A malformed fixture is reported with its file name and the parser's own message (#307).
const script = fileURLToPath(new URL('./check-recovery-sender-signature.mjs', import.meta.url));
const fixtures = ['hpke-x25519-chacha20.json', 'hpke-base-sender-signature.json'];

function copyWithMalformed(broken) {
  const dir = mkdtempSync(join(tmpdir(), 'sender-signature-'));
  mkdirSync(join(dir, 'fixtures'));
  copyFileSync(script, join(dir, 'check.mjs'));
  for (const name of fixtures) {
    const target = join(dir, 'fixtures', name);
    if (name === broken) writeFileSync(target, '{');
    else copyFileSync(fileURLToPath(new URL(`./fixtures/${name}`, import.meta.url)), target);
  }
  return dir;
}

for (const broken of fixtures) {
  test(`a malformed ${broken} is named in the error`, () => {
    const dir = copyWithMalformed(broken);
    try {
      const run = spawnSync(process.execPath, [join(dir, 'check.mjs')], { encoding: 'utf8' });
      assert.notEqual(run.status, 0);
      assert.match(run.stderr, new RegExp(`${broken.replace(/[.]/g, '\\.')}: `));
      assert.match(run.stderr, /in JSON at position 1/);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
}

test('the copied check still passes with intact fixtures', () => {
  const dir = copyWithMalformed(null);
  try {
    const run = spawnSync(process.execPath, [join(dir, 'check.mjs')], { encoding: 'utf8' });
    assert.equal(run.status, 0, run.stderr);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
