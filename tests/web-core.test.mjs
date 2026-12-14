// Runs the verification core of verify/index.html in Node against the test vectors.
// Usage: node tests/web-core.test.mjs [file...]   (no arguments: check test-vectors/expected.txt)
// With files: prints each file's results, then the chain status lines (SPEC section 11.3).
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const html = readFileSync(join(root, 'verify', 'index.html'), 'utf8');
const core = html.match(/<script id="aisig-core">([\s\S]*?)<\/script>/)[1];
const AISIG = new Function(core + '\nreturn AISIG;')();

const args = process.argv.slice(2);
if (args.length) {
  const all = [];
  for (const f of args) {
    const res = await AISIG.verifyText(readFileSync(f, 'utf8'));
    console.log(f + ': ' + (res.map(r => r.result).join(' ') || 'NONE'));
    all.push(...res);
  }
  for (const c of AISIG.checkChains(all)) console.log(c.text);
} else {
  let failed = 0;
  for (const line of readFileSync(join(root, 'test-vectors', 'expected.txt'), 'utf8').split('\n')) {
    if (!line.trim() || line.startsWith('#')) continue;
    const [file, ...expected] = line.trim().split(/\s+/);
    const res = await AISIG.verifyText(readFileSync(join(root, 'test-vectors', file), 'utf8'));
    const got = res.map(r => r.result).join(' ');
    const ok = got === expected.join(' ');
    if (!ok) failed++;
    console.log(`${ok ? 'ok  ' : 'FAIL'} web  ${file}: ${got}`);
  }
  process.exit(failed ? 1 : 0);
}
