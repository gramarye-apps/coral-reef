// Difficulty experiment: random blob reefs, fixed pieces L N P U V Y, one deal
// per fish count bucket. Corrects the first Python run, which missed placements
// on irregular reefs. Run: node test/deals-experiment.mjs [perBucket]
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const S = require('../solver.js');
const perBucket = Number(process.argv[2] || 10);
const names = [...'LNPUVY'];
const shapes = names.map((n) => S.SHAPES[n]);

let bad = 0;
const rows = [];
for (let fish = 1; fish <= 8; fish++) {
  const counts = [];
  for (let seed = 0; seed < perBucket; seed++) {
    const rng = S.mulberry32((seed * 7919 + fish * 104729) >>> 0);
    const reef = new S.Reef(S.growReef(rng, 30 + fish));
    const res = S.search(reef, shapes, { rule: 'strict', cap: 20000, budgetMs: 6000 });
    counts.push({ n: res.count, cut: res.stopped });
  }
  const dead = counts.filter((c) => c.n === 0).length;
  const cut = counts.filter((c) => c.cut && c.n > 0).length;
  const live = counts.filter((c) => c.n > 0).map((c) => c.n).sort((a, b) => a - b);
  const med = live.length ? live[Math.floor(live.length / 2)] : 0;
  rows.push({ fish, dead, cut, min: live[0] || 0, med, max: live[live.length - 1] || 0, all: counts.map((c) => (c.cut ? `>=${c.n}` : c.n)).join(' ') });
  if (fish >= 4 && dead) bad++;
}
console.log('fish dead cut-off   min  median    max');
for (const r of rows) {
  console.log(`${String(r.fish).padStart(4)} ${String(r.dead).padStart(4)} ${String(r.cut).padStart(7)} ${String(r.min).padStart(5)} ${String(r.med).padStart(7)} ${String(r.max).padStart(6)}`);
}
console.log('\nper-deal layout counts:');
for (const r of rows) console.log(`${r.fish} fish: ${r.all}`);
