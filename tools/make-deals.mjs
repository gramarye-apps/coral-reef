// Precompute the deal pack for the Godot app: for every reef number and fish
// count, the reef, the pieces, a difficulty label and the layout count. Blue
// tangs (two squares each) per reef follow solver.js tangsFor: one on reefs of
// three or four fish, two on five or six, three from seven on. The web page
// deals the same reefs live, so both versions share every deal.
// Run: node tools/make-deals.mjs [levels] [all|<fish>]
// "all" runs one process per fish count in parallel and merges them.
import { createRequire } from 'node:module';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const require = createRequire(import.meta.url);
const levels = Number(process.argv[2] || 300);
const mode = process.argv[3] || 'all';
const fishCounts = [1, 2, 3, 4, 5, 6, 7, 8];
const partsDir = path.join(here, '..', 'godot', 'build');

if (mode !== 'all') {
  const fish = Number(mode);
  const S = require('../solver.js');
  const part = {};
  const t0 = Date.now();
  let maxMs = 0;
  for (let level = 1; level <= levels; level++) {
    const t = Date.now();
    const d = S.makeDeal(level, fish);
    maxMs = Math.max(maxMs, Date.now() - t);
    if (!d) {
      console.log(`no deal for reef ${level} with ${fish} fish`);
      continue;
    }
    part[`${level}:${fish}`] = [d.rows.join('/'), d.pieces.join(''), d.label, d.exact ? d.ways : -d.ways];
    if (level % 50 === 0) console.log(`fish ${fish}: level ${level}, slowest so far ${maxMs} ms`);
  }
  fs.mkdirSync(partsDir, { recursive: true });
  fs.writeFileSync(path.join(partsDir, `deals-fish${fish}.json`), JSON.stringify(part));
  console.log(`fish ${fish}: ${Object.keys(part).length} deals in ${Date.now() - t0} ms, slowest ${maxMs} ms`);
} else {
  const out = { version: 2, levels, fish: fishCounts, deals: {} };
  const t0 = Date.now();
  await Promise.all(
    fishCounts.map(
      (fish) =>
        new Promise((resolve, reject) => {
          try {
            const log = execFileSync(process.execPath, [fileURLToPath(import.meta.url), String(levels), String(fish)], {
              encoding: 'utf8',
            });
            process.stdout.write(log);
            resolve(fish);
          } catch (err) {
            reject(err);
          }
        })
    )
  );
  for (const fish of fishCounts) {
    Object.assign(out.deals, JSON.parse(fs.readFileSync(path.join(partsDir, `deals-fish${fish}.json`), 'utf8')));
  }
  const file = path.join(here, '..', 'godot', 'deals.json');
  fs.writeFileSync(file, JSON.stringify(out));
  for (const fish of fishCounts) fs.unlinkSync(path.join(partsDir, `deals-fish${fish}.json`));
  console.log(
    `${Object.keys(out.deals).length} deals written to ${file}, ${fs.statSync(file).size} bytes, total ${Date.now() - t0} ms`
  );
}
