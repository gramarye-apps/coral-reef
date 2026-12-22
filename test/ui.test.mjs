// End-to-end checks for the Reef page in headless Chrome. The page plays by
// the Android app's rules: 3 to 8 fish, blue tangs on two squares, the same
// reefs for the same reef number and fish count.
// Needs a static server (tools/serve.py) and Google Chrome; if no server
// answers it starts one for as long as the test runs.
// Run: node test/ui.test.mjs
import fs from 'node:fs';
import { spawn } from 'node:child_process';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import puppeteer from 'puppeteer-core';

const require = createRequire(import.meta.url);
const S = require('../solver.js');
const PAGE_URL = process.env.REEF_URL || 'http://127.0.0.1:8771/';
const SHOTS = new URL('./shots/', import.meta.url).pathname;
const PACK = JSON.parse(fs.readFileSync(new URL('../godot/deals.json', import.meta.url))).deals;
fs.mkdirSync(SHOTS, { recursive: true });

// The app's schedule, repeated here to know what each reef should deal.
const fishFor = (level) => (level <= 3 ? 3 : level <= 6 ? 4 : level <= 10 ? 5 : level <= 15 ? 6 : level <= 21 ? 7 : 8);
const packDeal = (level, fish) => {
  const d = PACK[`${level}:${fish}`];
  return { rows: d[0].split('/'), pieces: d[1].split('') };
};
const sameDeal = (a, b) => a.rows.join('/') === b.rows.join('/') && a.pieces.join('') === b.pieces.join('');

const browser = await puppeteer.launch({
  executablePath: process.env.CHROME || '/usr/bin/google-chrome',
  headless: true,
  args: ['--no-sandbox', '--disable-gpu'],
});
const page = await browser.newPage();
await page.setViewport({ width: 1100, height: 880, deviceScaleFactor: 1 });
const errors = [];
page.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
page.on('console', (m) => {
  if (m.type() === 'error') errors.push('console: ' + m.text());
});

let failed = 0;
function check(name, ok, detail) {
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ' — ' + detail : ''}`);
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const reachable = async () => {
  try {
    return (await fetch(PAGE_URL, { signal: AbortSignal.timeout(2000) })).ok;
  } catch {
    return false;
  }
};
if (!(await reachable())) {
  const root = fileURLToPath(new URL('../', import.meta.url));
  const server = spawn('python3', [fileURLToPath(new URL('../tools/serve.py', import.meta.url)), new URL(PAGE_URL).port || '8771'], {
    cwd: root,
    stdio: 'ignore',
  });
  process.on('exit', () => server.kill());
  for (let i = 0; i < 50 && !(await reachable()); i++) await sleep(200);
  if (!(await reachable())) {
    console.error(`No static server answers at ${PAGE_URL} and python3 could not start one: run "npm run serve" first.`);
    process.exit(2);
  }
}

async function waitDeal() {
  await page.waitForFunction(
    () =>
      window.__reef &&
      window.__reef.deal &&
      document.querySelectorAll('.piece').length > 0 &&
      !document.querySelector('#meta').textContent.includes('dealing'),
    { timeout: 30000 }
  );
  await sleep(150);
}
const state = () =>
  page.evaluate(() => {
    const G = window.__reef;
    return {
      level: G.level,
      deal: G.deal,
      won: G.won,
      selected: G.selected,
      history: G.history.length,
      pieces: G.pieces.map((p) => ({ name: p.name, cells: p.cells, placed: p.placed, resting: p.resting })),
      status: document.querySelector('#status').textContent,
      warn: document.querySelector('#status').classList.contains('warn'),
      meta: document.querySelector('#meta').textContent,
      banner: !document.querySelector('#banner').hidden,
      homes: document.querySelectorAll('.cell.home').length,
      bad: document.querySelectorAll('.cell.bad').length,
      claimed: document.querySelectorAll('.cell.claimed').length,
      swimmers: G.school.map((f) => ({
        kind: f.kind,
        where: f.where,
        home: f.home ? f.home.cells : null,
        x: Math.round(f.x),
        y: Math.round(f.y),
        angle: f.angle || 0,
        vertical: Boolean(f.home && G.reef.cells[f.home.cells[0]][0] !== G.reef.cells[f.home.cells[1]]?.[0]),
      })),
      strip: G.strip,
      stripScale: G.stripScale,
      bubbles: document.querySelectorAll('.bubble').length,
      coral: document.querySelectorAll('.piece.coral').length,
      red: document.querySelectorAll('.piece.resting').length,
      hintCells: document.querySelectorAll('.cell.hintCell').length,
      tray: document.querySelectorAll('#tray .piece').length,
      fish: document.querySelector('#fishCount').textContent,
      fishDown: document.querySelector('#fishDown').disabled,
      fishUp: document.querySelector('#fishUp').disabled,
      takeBack: document.querySelector('#takeBack').disabled,
      tangRule: !document.querySelector('#tangRule').hidden,
      outlines: document.querySelectorAll('.outline').length,
      solHoles: document.querySelectorAll('.cell.solHole').length,
      solTangs: document.querySelectorAll('.solFish.big').length,
      solFish: document.querySelectorAll('.solFish:not(.big)').length,
      cheatOn: document.querySelector('#cheat').classList.contains('active'),
    };
  });
const boardRect = () =>
  page.evaluate(() => {
    const r = document.querySelector('#board').getBoundingClientRect();
    const G = window.__reef;
    return { left: r.left, top: r.top, width: r.width, cell: r.width / G.reef.nc };
  });

async function shot(name) {
  await page.screenshot({ path: SHOTS + name + '.png' });
}

// Orientation keys that turn the piece's base shape into the target cells,
// and where the grabbed unit ends up inside the piece after those keys.
function planTurn(base, target, gr, gc) {
  const key = (cs) => cs.map((c) => c.join(',')).join(';');
  const want = key(S.norm(target));
  for (let b = 0; b < 2; b++) {
    let cells = base.map((c) => c.slice());
    let r = gr;
    let c = gc;
    if (b) {
      const w = Math.max(...cells.map((x) => x[1])) + 1;
      c = w - 1 - c;
      cells = S.flipH(cells);
    }
    for (let a = 0; a < 4; a++) {
      if (key(cells) === want) return { keys: [...Array(b).fill('f'), ...Array(a).fill('r')], gr: r, gc: c };
      const h = Math.max(...cells.map((x) => x[0])) + 1;
      const old = r;
      r = c;
      c = h - 1 - old;
      cells = S.rotateCW(cells);
    }
  }
  throw new Error('cannot reach orientation');
}

// Drag a piece so that it lands with its corner at (r0, c0), turning it with
// the keyboard on the way, the way a player would.
async function dragPiece(idx, r0, c0, target, from = '#tray') {
  const st = await state();
  const piece = st.pieces[idx];
  const base = piece.cells;
  const grab = piece.cells[0];
  const plan = planTurn(base, target, grab[0], grab[1]);
  const rect = await page.evaluate(
    (i, sel) => {
      const el = document.querySelector(`${sel} .piece[data-idx="${i}"]`);
      const r = el.getBoundingClientRect();
      const w = Math.max(...window.__reef.pieces[i].cells.map((c) => c[1])) + 1;
      return { left: r.left, top: r.top, unit: r.width / w };
    },
    idx,
    from
  );
  const unit = rect.unit;
  const sx = rect.left + (grab[1] + 0.5) * unit;
  const sy = rect.top + (grab[0] + 0.5) * unit;
  await page.mouse.move(sx, sy);
  await page.mouse.down();
  await page.mouse.move(sx + 9, sy + 9, { steps: 3 });
  for (const k of plan.keys) await page.keyboard.press(k);
  const b = await boardRect();
  await page.mouse.move(b.left + (c0 + plan.gc + 0.5) * b.cell, b.top + (r0 + plan.gr + 0.5) * b.cell, { steps: 4 });
  await page.mouse.up();
  await sleep(80);
}

const drop = (mv) => {
  const [r0, c0] = [Math.min(...mv.cells.map((c) => c[0])), Math.min(...mv.cells.map((c) => c[1]))];
  return dragPiece(mv.piece, r0, c0, mv.cells.map(([r, c]) => [r - r0, c - c0]));
};

const solution = () =>
  page.evaluate(() => {
    const S = window.ReefSolver;
    const G = window.__reef;
    const res = S.search(new S.Reef(G.deal.rows), G.deal.pieces.map((n) => S.SHAPES[n]), { mode: 'first', big: G.deal.big });
    return res.solution.filter((m) => 'piece' in m);
  });

async function gotoLevel(n) {
  await page.evaluate((v) => {
    const input = document.querySelector('#level');
    input.value = String(v);
    input.dispatchEvent(new Event('change', { bubbles: true }));
  }, n);
  await waitDeal();
}

async function clickCell(r, c) {
  const b = await boardRect();
  await page.mouse.click(b.left + (c + 0.5) * b.cell, b.top + (r + 0.5) * b.cell);
  await sleep(80);
}

// Select a piece by clicking its first square, in the tray or on the reef.
// A click toggles the selection, so an already selected piece is left alone.
async function selectPiece(idx, where) {
  if ((await state()).selected === idx) return;
  await clickPiece(idx, where);
  const got = (await state()).selected;
  if (got !== idx) throw new Error(`piece ${idx} not selected (got ${got})`);
}

// Click the first square of a piece, in the tray or on the reef.
async function clickPiece(idx, where) {
  const pt = await page.evaluate(
    (i, sel) => {
      const G = window.__reef;
      const r = document.querySelector(`${sel} .piece[data-idx="${i}"]`).getBoundingClientRect();
      const unit = r.width / (Math.max(...G.pieces[i].cells.map((c) => c[1])) + 1);
      return { x: r.left + (G.pieces[i].cells[0][1] + 0.5) * unit, y: r.top + (G.pieces[i].cells[0][0] + 0.5) * unit };
    },
    idx,
    where
  );
  await page.mouse.click(pt.x, pt.y);
  await sleep(80);
}

const middle = (cells, [r0, c0]) => [
  r0 + Math.floor(Math.max(...cells.map((c) => c[0])) / 2),
  c0 + Math.floor(Math.max(...cells.map((c) => c[1])) / 2),
];

// The middle of a swimmer's home in board pixels, from the cell indices.
// Cell indices count reef squares only, so read the squares from a Reef.
function homeMid(st, cells, cell) {
  const reef = new S.Reef(st.deal.rows);
  const rs = cells.map((i) => reef.cells[i][0]);
  const cs = cells.map((i) => reef.cells[i][1]);
  return { x: (Math.min(...cs) + (Math.max(...cs) - Math.min(...cs) + 1) / 2) * cell, y: (Math.min(...rs) + (Math.max(...rs) - Math.min(...rs) + 1) / 2) * cell };
}
const homeKeys = (swimmers) => swimmers.filter((f) => f.home).map((f) => f.home.join(',')).sort();
// Fish without a home are in the strip; fish with one sit in it.
const inStrip = (st) =>
  st.swimmers
    .filter((f) => !f.home)
    .every((f) => f.x >= st.strip.x && f.x <= st.strip.x + st.strip.w && f.y >= st.strip.y && f.y <= st.strip.y + st.strip.h);
// Each fish with a home is there: hovering within ten pixels of the pocket's
// middle, and the right size for it. Returns the per-fish detail for messages.
const atTheirHomes = async (st) => {
  const cell = (await boardRect()).cell;
  const lines = st.swimmers
    .filter((f) => f.home)
    .map((f) => {
    if (f.where !== 'home') return `${f.kind}@${f.home.join('/')} ${f.where}`;
    const m = homeMid(st, f.home, cell);
    const size = (f.kind === 'big') === (f.home.length === 2);
    const near = Math.abs(f.x - m.x) < 10 && Math.abs(f.y - m.y) < 10;
    return `${f.kind}@${f.home.join('/')} ${near ? 'there' : `at ${f.x},${f.y} not ${m.x},${m.y}`}${size ? '' : ' WRONG SIZE'}`;
    });
  return { ok: lines.length > 0 && lines.every((l) => l.endsWith('there')), detail: lines.join('; ') };
};

// Every corner where piece idx fits as it is, given the other placed pieces.
function freeSpots(reef, st, idx) {
  const p = st.pieces[idx];
  const taken = new Set();
  st.pieces.forEach((q, k) => {
    if (k === idx || !q.placed) return;
    for (const [r, c] of q.cells) taken.add(reef.at(q.placed.r + r, q.placed.c + c));
  });
  const out = [];
  for (let r0 = 0; r0 < reef.nr; r0++) {
    for (let c0 = 0; c0 < reef.nc; c0++) {
      if (p.cells.every(([r, c]) => reef.at(r0 + r, c0 + c) >= 0 && !taken.has(reef.at(r0 + r, c0 + c)))) out.push([r0, c0]);
    }
  }
  return out;
}

// A free reef square where a tap cannot put the selected piece: neither its
// middle nor its corner may land there.
function blockedSquare(reef, st, idx) {
  const p = st.pieces[idx];
  const free = freeSpots(reef, st, idx).map(([r, c]) => `${r},${c}`);
  const h = Math.max(...p.cells.map((c) => c[0]));
  const w = Math.max(...p.cells.map((c) => c[1]));
  const taken = new Set();
  st.pieces.forEach((q, k) => {
    if (!q.placed) return;
    for (const [r, c] of q.cells) taken.add(reef.at(q.placed.r + r, q.placed.c + c));
  });
  for (const [r, c] of reef.cells) {
    const i = reef.at(r, c);
    if (taken.has(i)) continue;
    const mid = `${r - Math.floor(h / 2)},${c - Math.floor(w / 2)}`;
    if (!free.includes(mid) && !free.includes(`${r},${c}`)) return [r, c];
  }
  return null;
}

// The page's hole analysis, written out again from the rules to check what the
// page shows: a sealed pocket of one square is a clownfish home, a pair is a
// tang's home while one is still needed, anything else, or two sealed pockets
// that touch, is a bad shape.
function holes(deal, placed) {
  const reef = new S.Reef(deal.rows);
  const occ = new Int8Array(reef.n).fill(-1);
  placed.forEach((pl, k) => pl.cells.forEach(([r, c]) => (occ[reef.at(r, c)] = k)));
  const seen = new Uint8Array(reef.n);
  const regions = [];
  for (let s = 0; s < reef.n; s++) {
    if (occ[s] >= 0 || seen[s]) continue;
    const cells = [];
    const stack = [s];
    seen[s] = 1;
    while (stack.length) {
      const i = stack.pop();
      cells.push(i);
      for (const j of reef.nb4[i]) {
        if (occ[j] < 0 && !seen[j]) {
          seen[j] = 1;
          stack.push(j);
        }
      }
    }
    regions.push(cells);
  }
  const remaining = deal.pieces.filter((_, p) => !placed.some((pl) => pl.piece === p));
  const fits = (cells) => {
    const inSet = new Set(cells);
    for (const name of remaining) {
      for (const o of S.orientations(S.SHAPES[name])) {
        for (const i of cells) {
          for (let k = 0; k < o.length; k++) {
            const r0 = reef.cells[i][0] - o[k][0];
            const c0 = reef.cells[i][1] - o[k][1];
            if (o.every(([dr, dc]) => inSet.has(reef.at(r0 + dr, c0 + dc)))) return true;
          }
        }
      }
    }
    return false;
  };
  const sealed = regions.map((cells) => placed.length === deal.pieces.length || !fits(cells));
  const owner = new Int16Array(reef.n).fill(-1);
  regions.forEach((cells, k) => cells.forEach((i) => (owner[i] = k)));
  // a sealed pocket could be a hole if it is one square or a pair and touches no other sealed pocket
  const shape = sealed.map((s, k) => s && regions[k].length <= 2);
  sealed.forEach((s, k) => {
    if (!s) return;
    for (const i of regions[k]) {
      for (const j of reef.nb8[i]) {
        const o = owner[j];
        if (o >= 0 && o !== k && sealed[o]) shape[k] = false;
      }
    }
  });
  // and it is a home only while a fish of its size still needs one
  let bigLeft = deal.big;
  let smallLeft = deal.fish - deal.big;
  let bad = 0;
  let shared = false;
  let tooMany = false;
  const found = [];
  regions.forEach((cells, k) => {
    if (!sealed[k]) return;
    let home = false;
    if (shape[k] && cells.length === 1 && smallLeft > 0) {
      smallLeft--;
      home = true;
    } else if (shape[k] && cells.length === 2 && bigLeft > 0) {
      bigLeft--;
      home = true;
    }
    if (home) found.push({ cells: cells.slice().sort((x, y) => x - y), big: cells.length === 2 });
    else {
      if (shape[k]) tooMany = true;
      else shared = true;
      bad += cells.length;
    }
  });
  return { bad, shared, tooMany, homes: found };
}

// A first move that leaves a pocket of three or four squares: no piece fits
// there and no fish can fill it, so nothing finishes from it.
function deadFirstMove(deal) {
  const reef = new S.Reef(deal.rows);
  const shapes = deal.pieces.map((n) => S.SHAPES[n]);
  const occ = new Int8Array(reef.n);
  for (let p = 0; p < shapes.length; p++) {
    for (const o of S.orientations(shapes[p])) {
      for (const [r, c] of reef.cells) {
        for (let k = 0; k < o.length; k++) {
          const r0 = r - o[k][0];
          const c0 = c - o[k][1];
          const cells = o.map(([dr, dc]) => [r0 + dr, c0 + dc]);
          if (cells.some(([a, b]) => reef.at(a, b) < 0)) continue;
          occ.fill(-1);
          for (const [a, b] of cells) occ[reef.at(a, b)] = p;
          const seen = new Uint8Array(reef.n);
          let small = false;
          for (let s = 0; s < reef.n && !small; s++) {
            if (occ[s] >= 0 || seen[s]) continue;
            const stack = [s];
            seen[s] = 1;
            let size = 0;
            while (stack.length) {
              const i = stack.pop();
              size++;
              for (const j of reef.nb4[i]) {
                if (occ[j] < 0 && !seen[j]) {
                  seen[j] = 1;
                  stack.push(j);
                }
              }
            }
            if (size === 3 || size === 4) small = true;
          }
          if (!small) continue;
          const res = S.search(reef, shapes, { mode: 'first', state: [{ piece: p, cells }], big: deal.big });
          if (!res.solution && !res.stopped) return { piece: p, cells };
        }
      }
    }
  }
  return null;
}

// Ask the page's own worker about the current position, as the Hint button does.
const askWorker = () =>
  page.evaluate(
    () =>
      new Promise((resolve) => {
        const G = window.__reef;
        const w = new Worker('worker.js');
        w.onmessage = (e) => {
          w.terminate();
          resolve(e.data);
        };
        const state = G.pieces
          .filter((p) => p.placed)
          .map((p) => ({ piece: G.pieces.indexOf(p), cells: p.cells.map(([r, c]) => [p.placed.r + r, p.placed.c + c]) }));
        w.postMessage({ id: 1, cmd: 'solve', rows: G.deal.rows, pieces: G.deal.pieces, state, big: G.deal.big });
      })
  );
const nodeFirstMove = (st) =>
  S.search(new S.Reef(st.deal.rows), st.deal.pieces.map((n) => S.SHAPES[n]), {
    mode: 'first',
    big: st.deal.big,
    state: st.pieces
      .map((p, piece) => (p.placed ? { piece, cells: p.cells.map(([r, c]) => [p.placed.r + r, p.placed.c + c]) } : null))
      .filter(Boolean),
  }).solution?.[0];

// ---- 1. first load
await page.goto(PAGE_URL, { waitUntil: 'load' });
await waitDeal();
let st = await state();
check('reef 1 deals three fish, one of them a blue tang', st.deal.fish === 3 && st.deal.big === 1 && st.tray === st.pieces.length, st.meta);
check(
  'reef area is the pieces plus the fish, two squares per tang',
  await page.evaluate(() => {
    const G = window.__reef;
    return G.reef.n === G.pieces.reduce((a, p) => a + p.cells.length, 0) + G.deal.fish + G.deal.big;
  })
);
check("the page deals the app's own reef 1", sameDeal(st.deal, packDeal(1, 3)));
check('the status names the blue tang', /House 3 fish\. The blue tang needs two squares together\./.test(st.status), st.status);
check('the help text explains the tang', st.tangRule);
check('the stepper cannot go below three fish', st.fishDown);
await sleep(400);
st = await state();
check(
  'every fish of the reef searches the strip above the board',
  st.swimmers.length === 3 && st.swimmers.filter((f) => f.kind === 'big').length === 1 && st.swimmers.every((f) => f.where === 'school') && inStrip(st) && st.strip.y < 0,
  `${st.swimmers.length} fish, strip ${JSON.stringify(st.strip)}`
);
{
  const before = st.swimmers.map((f) => f.x + ':' + f.y);
  await sleep(700);
  st = await state();
  check('the searching fish are swimming', st.swimmers.some((f, i) => Math.abs(f.x - Number(before[i].split(':')[0])) > 2), before.join(' '));
}
await shot('01-deal');

// ---- 2. rotate and flip in the tray with the keys and buttons
const cellsOf = async (i) => (await state()).pieces[i].cells;
await page.click('#tray .piece[data-idx="0"]');
let c0 = await cellsOf(0);
await page.keyboard.press('r');
check('R rotates the selected tray piece', JSON.stringify(await cellsOf(0)) === JSON.stringify(S.rotateCW(c0)));
await page.click('#flip');
check('Flip mirrors the selected tray piece', JSON.stringify(await cellsOf(0)) === JSON.stringify(S.flipH(S.rotateCW(c0))));
for (let i = 0; i < 4; i++) await page.click('#rotate');
check('four rotations come full circle', JSON.stringify(await cellsOf(0)) === JSON.stringify(S.flipH(S.rotateCW(c0))));
await page.keyboard.press('Escape');

// ---- 3. undo, reset and hint before solving
{
  const sol0 = await solution();
  await drop(sol0[0]);
  await drop(sol0[1]);
  let st = await state();
  check('two dragged pieces land on the reef', st.tray === st.pieces.length - 2);
  await page.click('#undo');
  await sleep(150);
  st = await state();
  check('undo takes the last piece back', st.tray === st.pieces.length - 1 && st.pieces[sol0[1].piece].placed === null);
  await page.click('#reset');
  await sleep(150);
  st = await state();
  check('reset returns every piece to the tray', st.tray === st.pieces.length);
  await page.click('#hint');
  await page.waitForFunction(() => document.querySelector('.piece.hint, .cell.hintCell'), { timeout: 10000 });
  st = await state();
  check('hint highlights a piece or a square', true, st.status);
  await shot('03-hint');
  await page.keyboard.press('Escape');
}

// ---- 4. solve reef 1 by dragging, the way a player would
await gotoLevel(1);
const sol = await solution();
for (const mv of sol) {
  await drop(mv);
  st = await state();
  const got = st.pieces[mv.piece].placed;
  const [r0, c0] = [Math.min(...mv.cells.map((c) => c[0])), Math.min(...mv.cells.map((c) => c[1]))];
  if (!got || got.r !== r0 || got.c !== c0) {
    check(`piece ${mv.piece} dropped at ${r0},${c0}`, false, JSON.stringify(got));
    break;
  }
}
await page.waitForFunction(() => window.__reef.won === true, { timeout: 10000 }).catch(() => {});
st = await state();
check('the banner and the coral wait for the fish to swim home', st.won && !st.banner && st.coral === 0, `${st.status} banner ${st.banner}`);
await page.waitForFunction(() => !document.querySelector('#banner').hidden, { timeout: 10000 }).catch(() => {});
await sleep(300);
st = await state();
check(
  'placing a solver solution wins',
  st.won && st.banner && st.homes === st.deal.fish + st.deal.big,
  `${st.status} homes ${st.homes}`
);
check(
  'every fish swam home: the tang across its pair, the clownfish in single squares',
  st.swimmers.length === st.deal.fish && st.swimmers.every((f) => f.where === 'home') && (await atTheirHomes(st)).ok,
  (await atTheirHomes(st)).detail
);
check('the pieces turn into coral', st.coral === st.pieces.length);
await shot('02-won');

// ---- 4b. a tang in an upright pair of squares stands on its side, nose up
{
  // find a reef whose tang takes a vertical pair, then win it
  let found = 0;
  for (const level of [1, 2, 3, 4, 5, 6, 7]) {
    const vertical = await page.evaluate((n) => {
      const S = window.ReefSolver;
      const d = S.makeDeal(n, S.tangsFor(n <= 3 ? 3 : n <= 6 ? 4 : 5));
      const res = S.search(new S.Reef(d.rows), d.pieces.map((p) => S.SHAPES[p]), { mode: 'first', big: d.big });
      const tangs = res.solution.filter((m) => m.big);
      return tangs.some((m) => m.fish_cells[0][0] !== m.fish_cells[1][0]) ? tangs.length : 0;
    }, level);
    if (!vertical) continue;
    found = vertical;
    await gotoLevel(level);
    for (const mv of await solution()) await drop(mv);
    await page.waitForFunction(() => window.__reef.won === true, { timeout: 10000 }).catch(() => {});
    await page.waitForFunction(() => window.__reef.bannerShown === true, { timeout: 10000 }).catch(() => {});
    // a fish may still be turning when the banner shows, longer on a slow machine
    let turned, settled;
    for (let i = 0; i < 50 && !settled; i++) {
      await sleep(200);
      st = await state();
      turned = st.swimmers.filter((f) => f.kind === 'big' && f.vertical);
      const lying = st.swimmers.filter((f) => f.kind === 'big' && !f.vertical);
      settled =
        turned.length > 0 &&
        turned.every((f) => Math.abs(Math.abs(f.angle) - Math.PI / 2) < 0.5) &&
        lying.every((f) => Math.abs(f.angle) < 0.5);
    }
    check(
      'a tang in an upright pair stands on its side, nose up (reef ' + level + ')',
      settled,
      turned.map((f) => `angle ${f.angle.toFixed(2)}`).join('; ') || 'no upright tang'
    );
    break;
  }
  if (!found) check('a tang in an upright pair stands on its side, nose up', false, 'no reef among 1 to 7 has an upright tang');
}

// ---- 5. every part-played position shows the homes the rules give
for (const level of [1, 7]) {
  await gotoLevel(level);
  const deal = (await state()).deal;
  const moves = await solution();
  const placed = [];
  let good = true;
  let detail = '';
  for (let k = 0; k < moves.length - 1; k++) {
    await drop(moves[k]);
    placed.push({ piece: moves[k].piece, cells: moves[k].cells });
    const want = holes(deal, placed);
    const got = await state();
    const wantHomes = want.homes.map((h) => h.cells.join(',')).sort();
    const said = want.tooMany ? /more holes than fish/ : want.shared ? /shared hole/ : /^(?!.*hole)/;
    good =
      got.bad === want.bad &&
      said.test(got.status) &&
      JSON.stringify(homeKeys(got.swimmers)) === JSON.stringify(wantHomes);
    if (!good) {
      detail = `after ${k + 1} pieces the page shows ${got.bad} bad and fish at ${homeKeys(got.swimmers).join(' ')} ("${got.status}"); the rules give ${want.bad} bad and homes ${wantHomes.join(' ')}`;
      break;
    }
  }
  check(`reef ${level}: every part-played position gives each sealed home a fish of its size`, good, detail);
  // with the board still one piece short, the fish settle in their holes and blow bubbles
  await sleep(1700);
  st = await state();
  const housed = st.swimmers.filter((f) => f.home);
  check(
    `reef ${level}: a fish called to a sealed hole swims there and hovers in it`,
    housed.length > 0 && housed.every((f) => f.where === 'home') && (await atTheirHomes(st)).ok,
    `${housed.length} fish with homes: ` + (await atTheirHomes(st)).detail
  );
  await page.waitForFunction(() => document.querySelectorAll('.bubble').length > 0, { timeout: 5000 }).catch(() => {});
  check(`reef ${level}: a fish at home blows bubbles`, (await state()).bubbles > 0);
  // taking the last piece back reopens holes: their fish return to the strip
  await page.click('#undo');
  await sleep(1800);
  st = await state();
  const reopened = holes(deal, placed.slice(0, -1));
  check(
    `reef ${level}: reopened holes send their fish back to the strip`,
    JSON.stringify(homeKeys(st.swimmers)) === JSON.stringify(reopened.homes.map((h) => h.cells.join(',')).sort()) &&
      st.swimmers.filter((f) => !f.home).every((f) => f.where === 'school') &&
      inStrip(st),
    `page ${homeKeys(st.swimmers).join(' ')} [${st.swimmers.map((f) => f.kind + ' ' + f.where).join(', ')}] in strip ${inStrip(st)}; rules ${reopened.homes
      .map((h) => h.cells.join(','))
      .join(' ')}; strip ${JSON.stringify(st.strip)} at ${st.swimmers.map((f) => f.x + ',' + f.y).join(' ')}`
  );
  await shot(`05-part-${level}`);
}

// ---- 5b. more holes than fish is not a win: a finished board must house every fish
await gotoLevel(1);
{
  // reef 1 has two clownfish and a tang, yet its pieces can be laid to leave four single holes
  const singles = await page.evaluate(() => {
    const S = window.ReefSolver;
    const G = window.__reef;
    const res = S.search(new S.Reef(G.deal.rows), G.deal.pieces.map((n) => S.SHAPES[n]), { mode: 'first', big: 0 });
    return res.solution.filter((m) => 'piece' in m);
  });
  check('reef 1 can be covered leaving only single holes', singles.length === (await state()).pieces.length, `${singles.length} piece moves`);
  for (const mv of singles) await drop(mv);
  await sleep(1500);
  st = await state();
  const housed = st.swimmers.filter((f) => f.home);
  check(
    'a board with four single holes for two clownfish and a tang does not win',
    !st.won && !st.banner && st.bad === 2 && housed.length === 2 && housed.every((f) => f.kind === 'single'),
    `won ${st.won}, ${st.bad} red cells, ${housed.length} fish with homes, "${st.status}"`
  );
  check('it says there are more holes than fish', /more holes than fish/.test(st.status), st.status);
  await shot('08-too-many-holes');
  await page.click('#hint');
  await page.waitForFunction(() => window.__reef.hintText !== null, { timeout: 15000 });
  st = await state();
  check('Hint confirms that nothing finishes from such a board', /No way to finish/.test(st.status), st.status);
}

// ---- 6. a dead end is announced only when Hint is pressed
await gotoLevel(13);
st = await state();
check('reef 13 deals six fish with two tangs', st.deal.fish === 6 && st.deal.big === 2, st.meta);
const dead = deadFirstMove(st.deal);
if (dead) {
  await drop(dead);
  await sleep(400);
  st = await state();
  const [r0, c0] = [Math.min(...dead.cells.map((c) => c[0])), Math.min(...dead.cells.map((c) => c[1]))];
  check(
    'a dead-end move is placed and not announced',
    st.pieces[dead.piece].placed && st.pieces[dead.piece].placed.r === r0 && !/Stuck|No way|finish/.test(st.status),
    st.status
  );
  await page.click('#hint');
  await page.waitForFunction(() => window.__reef.hintText !== null, { timeout: 15000 });
  st = await state();
  check('Hint reports that nothing finishes from here', st.warn && /No way to finish from here/.test(st.status), st.status);
  await shot('04-no-way');
  await page.click('#undo');
  await sleep(150);
  st = await state();
  check('undo clears the message and the move', st.pieces[dead.piece].placed === null && !/No way/.test(st.status), st.status);
} else {
  check('a dead-end move is announced only when Hint is pressed', false, 'no dead first move found on reef 13');
}

// ---- 7. right-click takes a placed piece back
{
  const mv = (await solution())[0];
  await drop(mv);
  const b = await boardRect();
  const p = (await state()).pieces[mv.piece];
  await page.mouse.click(b.left + (p.placed.c + p.cells[0][1] + 0.5) * b.cell, b.top + (p.placed.r + p.cells[0][0] + 0.5) * b.cell, {
    button: 'right',
  });
  await sleep(200);
  st = await state();
  check('right-click returns a placed piece to the tray', st.pieces[mv.piece].placed === null && st.tray === st.pieces.length);
}

// ---- 8. a piece that does not fit waits in red, one tap from a better spot
await gotoLevel(1);
{
  const b = await boardRect();
  const tray = await page.evaluate(() => {
    const r = document.querySelector('#tray .piece[data-idx="0"]').getBoundingClientRect();
    return { left: r.left, top: r.top };
  });
  await page.mouse.move(tray.left + 12, tray.top + 12);
  await page.mouse.down();
  await page.mouse.move(tray.left + 20, tray.top + 20, { steps: 3 });
  await page.mouse.move(b.left - b.cell * 0.5, b.top + b.cell * 0.5, { steps: 4 }); // the water beside the reef
  await page.mouse.up();
  await sleep(200);
  st = await state();
  const w = Math.max(...st.pieces[0].cells.map((c) => c[1])) + 1;
  const rest = st.pieces[0].resting;
  check(
    'a drop on the water beside the reef waits there in red',
    st.pieces[0].placed === null && rest && rest.c >= -(w - 1) && rest.c <= st.deal.rows[0].length - 1 && st.red === 1 && /red piece/.test(st.status),
    `${JSON.stringify(rest)} ${st.status}`
  );
  check('a red piece can be taken back', st.takeBack === false && st.selected === 0);
  await page.click('#takeBack');
  await sleep(150);
  st = await state();
  check('take back returns the red piece to the tray', st.pieces[0].placed === null && st.pieces[0].resting === null && st.red === 0 && st.tray === st.pieces.length);
  await shot('07-red');

  // dropped well away from the reef: back to the tray
  await page.mouse.move(tray.left + 12, tray.top + 12);
  await page.mouse.down();
  await page.mouse.move(tray.left + 20, tray.top + 20, { steps: 3 });
  await page.mouse.move(b.left - 300, b.top + 5, { steps: 4 });
  await page.mouse.up();
  await sleep(200);
  st = await state();
  check('a drop away from the reef goes back to the tray', st.pieces[0].placed === null && st.pieces[0].resting === null && st.tray === st.pieces.length);

  // a tap on a square where the piece does not fit
  await selectPiece(0, '#tray');
  st = await state();
  const reef = new S.Reef(st.deal.rows);
  const blocked = blockedSquare(reef, st, 0);
  if (!blocked) {
    check('a tap on a bad square leaves the piece waiting in red', false, 'no blocked square on reef 1');
  } else {
    await clickCell(...blocked);
    st = await state();
    check(
      'a tap on a bad square leaves the piece waiting in red',
      st.pieces[0].placed === null && st.pieces[0].resting !== null && st.red === 1 && /red piece/.test(st.status) && st.selected === 0,
      st.status
    );
    const spot = freeSpots(reef, st, 0)[0];
    await clickCell(...middle(st.pieces[0].cells, spot));
    st = await state();
    check(
      'the next tap on a good square seats it',
      st.pieces[0].placed && st.pieces[0].placed.r === spot[0] && st.pieces[0].placed.c === spot[1] && st.pieces[0].resting === null && st.red === 0,
      JSON.stringify(st.pieces[0].placed)
    );

    // a placed piece moves by tap too
    const first = spot;
    await selectPiece(0, '#board');
    st = await state();
    // a tap lands on a reef square, so the new spot's middle must not be under the piece already
    const own = new Set(st.pieces[0].cells.map(([r, c]) => reef.at(first[0] + r, first[1] + c)));
    const elsewhere = freeSpots(reef, st, 0).filter(([r, c]) => r !== first[0] || c !== first[1]);
    const other =
      elsewhere.find(([r, c]) => !own.has(reef.at(...middle(st.pieces[0].cells, [r, c])))) || elsewhere[0];
    if (other) {
      await clickCell(...middle(st.pieces[0].cells, other));
      st = await state();
      check('a placed piece moves to a tapped square', st.pieces[0].placed.r === other[0] && st.pieces[0].placed.c === other[1], JSON.stringify(st.pieces[0].placed));
    } else {
      check('a placed piece moves to a tapped square', false, 'no second spot for piece 0');
    }
    await selectPiece(0, '#board');
    st = await state();
    const blocked2 = blockedSquare(reef, st, 0);
    if (blocked2) {
      await clickCell(...blocked2);
      st = await state();
      check(
        'a placed piece sent to a bad square leaves its place and waits in red',
        st.pieces[0].placed === null && st.pieces[0].resting !== null && st.red === 1,
        st.status
      );
      await page.click('#undo');
      await sleep(150);
      st = await state();
      check('undo puts it back where it was', st.pieces[0].placed && st.pieces[0].placed.r === other[0] && st.pieces[0].placed.c === other[1] && st.red === 0, JSON.stringify(st.pieces[0]));
    }
  }
}

// ---- 9. fish stepper, schedule, and the app's reefs
await gotoLevel(13);
await page.click('#fishUp');
await waitDeal();
st = await state();
check('more fish deals a seven-fish reef with three tangs', st.deal.fish === 7 && st.deal.big === 3 && st.level === 13, st.meta);
await page.click('#fishUp');
await waitDeal();
st = await state();
check('the stepper stops at eight fish', st.deal.fish === 8 && st.deal.big === 3 && st.fishUp, st.meta);
for (let i = 0; i < 5; i++) {
  await page.click('#fishDown');
  await waitDeal();
}
st = await state();
check('fewer fish deals down to three fish with one tang', st.deal.fish === 3 && st.deal.big === 1 && st.fishDown, st.meta);
await page.click('#fishDown');
await waitDeal();
st = await state();
check('the stepper cannot go below three fish', st.deal.fish === 3 && st.level === 13, st.meta);
await page.click('#next');
await waitDeal();
st = await state();
check('next reef follows the schedule again', st.level === 14 && st.deal.fish === 6 && st.deal.big === 2, `${st.level} ${st.meta}`);
for (const level of [1, 4, 7, 11, 16, 22, 60]) {
  await gotoLevel(level);
  st = await state();
  check(
    `reef ${level} deals the app's ${fishFor(level)}-fish reef`,
    st.deal.fish === fishFor(level) && sameDeal(st.deal, packDeal(level, fishFor(level))),
    st.meta
  );
}

// ---- 9b. Cheat shows the whole answer
await gotoLevel(1);
{
  const sol1 = await solution(); // the same search the page's worker runs
  const outlineList = () =>
    page.evaluate(() =>
      [...document.querySelectorAll('.outline')].map((el) => ({ idx: Number(el.dataset.idx), left: parseFloat(el.style.left), top: parseFloat(el.style.top) }))
    );
  const waitCheat = () => page.waitForFunction(() => window.__reef.cheat !== null || window.__reef.hintText !== null, { timeout: 15000 });
  await page.click('#cheat');
  await waitCheat();
  await sleep(150);
  st = await state();
  const outlines = await outlineList();
  const cell = (await boardRect()).cell;
  const where = sol1.every((mv) => {
    const [r0, c0] = [Math.min(...mv.cells.map((c) => c[0])), Math.min(...mv.cells.map((c) => c[1]))];
    return outlines.some((o) => o.idx === mv.piece && Math.abs(o.left - c0 * cell) < 1.5 && Math.abs(o.top - r0 * cell) < 1.5);
  });
  check('Cheat outlines every piece where a finish puts it', outlines.length === st.pieces.length && where, `${outlines.length} outlines for ${st.pieces.length} pieces, all in place: ${where}`);
  check(
    'and shows a hole for every fish: one square per clownfish, a pair per tang',
    st.solHoles === st.deal.fish + st.deal.big && st.solTangs === st.deal.big && st.solFish === st.deal.fish - st.deal.big,
    `${st.solHoles} hole squares, ${st.solTangs} tangs, ${st.solFish} clownfish`
  );
  check('the button is lit and the status says what to do', st.cheatOn && /Put each piece on its outline/.test(st.status), st.status);
  await shot('09-cheat');
  await page.click('#cheat');
  await sleep(120);
  st = await state();
  check('Cheat again hides the answer, the fish with it', st.outlines === 0 && st.solHoles === 0 && st.solFish === 0 && st.solTangs === 0 && !st.cheatOn, `${st.outlines} outlines, ${st.solHoles} holes, ${st.solFish + st.solTangs} fish left showing`);
  // a piece already where a finish puts it keeps its place and gets no outline
  await drop(sol1[0]);
  await page.click('#cheat');
  await waitCheat();
  await sleep(120);
  st = await state();
  const left = await outlineList();
  check(
    'a piece already in a place that belongs to a finish gets no outline',
    st.outlines === st.pieces.length - 1 && !left.some((o) => o.idx === sol1[0].piece) && st.pieces[sol1[0].piece].placed !== null,
    `${st.outlines} outlines with one piece placed`
  );
  for (const mv of sol1.slice(1)) await drop(mv);
  await page.waitForFunction(() => window.__reef.won === true, { timeout: 10000 }).catch(() => {});
  st = await state();
  check(
    'copying the outlines finishes the reef, and the answer goes away',
    st.won && st.outlines === 0 && st.solHoles === 0 && st.solFish + st.solTangs === 0 && !st.cheatOn,
    `${st.outlines} outlines, ${st.solFish + st.solTangs} answer fish left, won ${st.won}`
  );
  await gotoLevel(5);
  st = await state();
  check('a new reef starts without the answer', st.outlines === 0 && st.solHoles === 0 && st.solFish === 0 && st.solTangs === 0 && !st.cheatOn);
}

// ---- 9c. Cheat has no answer for a dead position, and says so
await gotoLevel(13);
{
  const dead = deadFirstMove((await state()).deal);
  if (dead) {
    const [r0, c0] = [Math.min(...dead.cells.map((c) => c[0])), Math.min(...dead.cells.map((c) => c[1]))];
    await dragPiece(dead.piece, r0, c0, dead.cells.map(([r, c]) => [r - r0, c - c0]));
    await sleep(200);
    await page.click('#cheat');
    await page.waitForFunction(() => window.__reef.hintText !== null && !document.querySelector('#status').textContent.includes('Working'), { timeout: 15000 });
    st = await state();
    check('Cheat draws nothing for a position nothing finishes from, and says so', st.outlines === 0 && !st.cheatOn && /Nothing finishes from here/.test(st.status), st.status);
    await page.click('#undo');
  } else {
    check('Cheat draws nothing for a position nothing finishes from, and says so', false, 'no dead first move found on reef 13');
  }
}

// ---- 10. phone width
await page.setViewport({ width: 390, height: 844, deviceScaleFactor: 2, isMobile: true, hasTouch: true });
await gotoLevel(1);
const fits = await page.evaluate(() => {
  const b = document.querySelector('#board').getBoundingClientRect();
  return { board: b.width, view: window.innerWidth, scroll: document.documentElement.scrollWidth };
});
check('board fits a phone screen', fits.board <= fits.view && fits.scroll <= fits.view + 1, JSON.stringify(fits));
await shot('06-phone');
await gotoLevel(22);
await sleep(500);
st = await state();
check(
  'eight fish fit in the strip on a phone, shrinking a little',
  st.swimmers.length === 8 && st.swimmers.filter((f) => f.kind === 'big').length === 3 && inStrip(st) && st.stripScale < 1 && st.stripScale > 0.8,
  `scale ${st.stripScale.toFixed(2)} strip ${Math.round(st.strip.w)} px`
);
await shot('06b-phone-school');

// ---- 10b. touch: tap a piece, turn it with the buttons, tap a square
await gotoLevel(1);
{
  const mv = (await solution())[0];
  const [r0, c0] = [Math.min(...mv.cells.map((c) => c[0])), Math.min(...mv.cells.map((c) => c[1]))];
  const target = mv.cells.map(([r, c]) => [r - r0, c - c0]);
  const piece = (await state()).pieces[mv.piece];
  const plan = planTurn(piece.cells, target, piece.cells[0][0], piece.cells[0][1]);
  const tr = await page.evaluate(
    (i) => {
      const r = document.querySelector(`#tray .piece[data-idx="${i}"]`).getBoundingClientRect();
      return { x: r.left + 6, y: r.top + 6 };
    },
    mv.piece
  );
  await page.touchscreen.tap(tr.x, tr.y);
  check('tapping a tray piece selects it', (await state()).selected === mv.piece);
  for (const k of plan.keys) await page.click(k === 'r' ? '#rotate' : '#flip');
  await page.evaluate(() => document.querySelector('#board').scrollIntoView({ block: 'center' }));
  await sleep(100);
  const b = await boardRect();
  const [mr, mc] = middle(target, [r0, c0]);
  await page.touchscreen.tap(b.left + (mc + 0.5) * b.cell, b.top + (mr + 0.5) * b.cell);
  await sleep(200);
  const got = (await state()).pieces[mv.piece].placed;
  check('tapping a square places the selected piece', got && got.r === r0 && got.c === c0, JSON.stringify(got));
  check('no drag ghost is left behind', (await page.evaluate(() => document.querySelectorAll('.piece.ghost').length)) === 0);
}
await page.setViewport({ width: 1100, height: 880, deviceScaleFactor: 1 });

// ---- 11. determinism, and the worker judging positions as Node does
await gotoLevel(5);
const a = JSON.stringify((await state()).deal);
await gotoLevel(6);
await gotoLevel(5);
check('reef 5 deals the same twice', a === JSON.stringify((await state()).deal) && a.length > 20);

await gotoLevel(7);
st = await state();
{
  const dead7 = deadFirstMove(st.deal);
  const mv = dead7 ? { piece: dead7.piece, cells: dead7.cells } : (await solution())[0];
  await drop(mv);
  const viaWorker = await askWorker();
  st = await state();
  check(
    'the worker answers Hint with the move Node finds, tangs included',
    JSON.stringify(viaWorker.move) === JSON.stringify(nodeFirstMove(st) ?? null),
    `${JSON.stringify(viaWorker.move)} vs ${JSON.stringify(nodeFirstMove(st) ?? null)}`
  );
  if (!dead7) check('a live position gets a move', viaWorker.result === true && viaWorker.move !== null);
  if (dead7) check('the worker and Node both find nothing finishes from a dead move', viaWorker.result === false && viaWorker.move === null && nodeFirstMove(st) === undefined);
}

check('no page or console errors', errors.length === 0, errors.join(' | '));
console.log(failed ? `\n${failed} FAILED` : '\nall UI checks passed');
await browser.close();
process.exit(failed ? 1 : 0);
