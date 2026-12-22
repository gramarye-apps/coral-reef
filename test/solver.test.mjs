// Regression checks for solver.js against the Python reference counts.
// Run: node test/solver.test.mjs
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const S = require('../solver.js');

let failed = 0;
function check(name, got, want) {
  const ok = got === want;
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}: got ${got}, want ${want}`);
}

const { SHAPES, orientations, Reef, search, makeDeal } = S;

// 1. orientation counts (a mislabeled shape breaks everything downstream)
const expected = { F: 8, I: 2, L: 8, N: 8, P: 8, T: 4, U: 4, V: 4, W: 4, X: 1, Y: 8, Z: 4, B: 2 };
for (const [name, want] of Object.entries(expected)) {
  check(`orientations ${name}`, orientations(SHAPES[name]).length, want);
}

// 2. known layout counts
const RECT = Array(5).fill('#######');
const REEF = ['.####....', '#######..', '#########', '.########', '.#######.', '..####...'];
const cases = [
  ['7x5 LNPUVY strict', RECT, 'LNPUVY', 'strict', 30528],
  ['7x5 LNPUVY loose', RECT, 'LNPUVY', 'loose', 50468],
  ['7x5 LNUVYZ strict', RECT, 'LNUVYZ', 'strict', 4332],
  ['reef LNPUVYZ strict', REEF, 'LNPUVYZ', 'strict', 12385],
  ['reef LNPUVYZ loose', REEF, 'LNPUVYZ', 'loose', 15886],
];
for (const [name, rows, names, rule, want] of cases) {
  const reef = new Reef(rows);
  const t = Date.now();
  const res = search(reef, [...names].map((n) => SHAPES[n]), { rule });
  console.log(`     ${name}: ${res.nodes} nodes in ${Date.now() - t} ms`);
  check(name, res.count, want);
}

// 3. a reported solution must really cover the reef and respect the rule
{
  const reef = new Reef(REEF);
  const names = [...'LNPUVYZ'];
  const res = search(reef, names.map((n) => SHAPES[n]), { mode: 'first' });
  const grid = REEF.map((r) => r.split('').map((ch) => (ch === '#' ? '.' : ' ')));
  let bad = 0;
  for (const mv of res.solution) {
    if ('fish' in mv) {
      const [r, c] = mv.fish;
      if (grid[r][c] !== '.') bad++;
      grid[r][c] = '()'.charAt(0);
    } else {
      for (const [r, c] of mv.cells) {
        if (grid[r][c] !== '.') bad++;
        grid[r][c] = names[mv.piece];
      }
    }
  }
  // each piece must form the named shape
  for (let p = 0; p < names.length; p++) {
    const cells = mvCells(res.solution, p);
    const canon = (cs) => S.norm(cs).map((c) => c.join(',')).join(';');
    const oris = orientations(SHAPES[names[p]]).map(canon);
    if (!oris.includes(canon(cells))) bad++;
  }
  // holes must not touch, and every reef cell must be covered or be a hole
  const holes = res.solution.filter((m) => 'fish' in m).map((m) => m.fish);
  for (const [r, c] of holes) {
    for (let dr = -1; dr <= 1; dr++) for (let dc = -1; dc <= 1; dc++) {
      if ((dr || dc) && holes.some(([a, b]) => a === r + dr && b === c + dc)) bad++;
    }
  }
  for (let r = 0; r < REEF.length; r++) for (let c = 0; c < REEF[r].length; c++) {
    if (REEF[r][c] === '#' && grid[r][c] === '.') bad++;
  }
  check('first solution is valid (0 problems)', bad, 0);
  check('fish count on reef', res.solution.filter((m) => 'fish' in m).length, 4);
}
function mvCells(sol, p) {
  return sol.find((m) => m.piece === p).cells;
}

// 4. search from a partly placed position
{
  const reef = new Reef(RECT);
  const shapes = [...'LNPUVY'].map((n) => SHAPES[n]);
  const full = search(reef, shapes, { mode: 'first' }).solution.filter((m) => 'piece' in m);
  const state = full.slice(0, 3).map((m) => ({ piece: m.piece, cells: m.cells }));
  const cont = search(reef, shapes, { mode: 'first', state });
  check('continuation found from 3 placed pieces', !!cont.solution, true);
  // a doomed state: five I pieces down the middle leave two one-wide
  // columns (10 touching cells) that would all have to be holes.
  const reef2 = new Reef(['#######', '#######', '#######', '#######', '#######']);
  const pocket = [0, 1, 2, 3, 4].map((p) => ({
    piece: p,
    cells: [[p, 1], [p, 2], [p, 3], [p, 4], [p, 5]],
  }));
  const fiveI = Array(5).fill(SHAPES.I);
  const r = search(reef2, fiveI, { state: pocket });
  check('doomed state has no solution', r.count, 0);
}

// 4b. a big fish needs two touching squares among the holes
{
  const reef = new Reef(RECT);
  const shapes = [...'LNPUVY'].map((n) => SHAPES[n]);
  const t = Date.now();
  const res = search(reef, shapes, { big: 1 });
  console.log(`     7x5 with one big fish: ${res.nodes} nodes in ${Date.now() - t} ms`);
  check('7x5 with three small fish and one big fish has layouts', res.count > 0 && !res.stopped ? String(res.count) : 'none', String(res.count));
  const first = search(reef, shapes, { big: 1, mode: 'first' }).solution;
  const holes = first.filter((m) => 'fish' in m);
  const bigs = holes.filter((m) => m.big);
  check('a solution holds three small fish and one big fish', holes.filter((m) => !m.big).length === 3 && bigs.length === 1 && bigs[0].fish_cells.length === 2, true);
  let touching = 0;  // cells of different fish that share an edge or a corner
  holes.forEach((m, i) => {
    for (const [r, c] of m.fish_cells) {
      holes.forEach((other, j) => {
        if (i === j) return;  // a big fish's own two squares touch by design
        for (const [a, b] of other.fish_cells) if (Math.abs(a - r) <= 1 && Math.abs(b - c) <= 1) touching++;
      });
    }
  });
  check('no two fish touch, big or small', touching, 0);
  const none = search(reef, shapes, { big: 0, fish: 5 });
  check('without a big fish the five squares are five single fish', none.count, 30528);
}

// 5. deals: deterministic, solvable, reasonable time
{
  let maxMs = 0;
  let bad = 0;
  for (const fish of [1, 2, 3, 4, 5, 6, 7, 8]) {
    for (const no of [1, 2, 7, 42]) {
      const t = Date.now();
      const a = makeDeal(no, fish);
      maxMs = Math.max(maxMs, Date.now() - t);
      const b = makeDeal(no, fish);
      if (!a) { bad++; console.log(`     no deal for ${no}/${fish}`); continue; }
      if (JSON.stringify(a.rows) !== JSON.stringify(b.rows) || a.pieces.join() !== b.pieces.join()) bad++;
      const reef = new Reef(a.rows);
      const big = S.tangsFor(fish);  // one tang at 2 to 4 fish, two at 5 to 6, three from 7
      const holes = fish + big;
      if (a.big !== big) bad++;
      const res = search(reef, a.pieces.map((n) => SHAPES[n]), { mode: 'first', big });
      if (!res.solution || res.fishTotal !== holes) bad++;
      const area = a.pieces.reduce((s, n) => s + SHAPES[n].length, 0);
      if (reef.n !== area + holes) bad++;
    }
  }
  check('32 deals deterministic and solvable (0 problems)', bad, 0);
  console.log(`     slowest deal ${maxMs} ms`);
  const d = makeDeal(3, 4);
  console.log(`     sample deal 3/4: ${d.pieces.join(' ')} ways=${d.exact ? d.ways : '>= ' + d.ways} ${d.label}`);
  console.log(d.rows.join('\n'));
}

console.log(failed ? `\n${failed} FAILED` : '\nall checks passed');
process.exit(failed ? 1 : 0);
