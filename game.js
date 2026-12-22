/* game.js: Reef. Drag coral onto a seeded reef so every fish gets its own hole. */
(function () {
  'use strict';
  const S = self.ReefSolver;
  const $ = (sel) => document.querySelector(sel);
  // Few fish first, but never fewer than three (with one fish this is the
  // calendar puzzle again), rising to eight: more fish is more to hold in the
  // head at once. The same schedule as the Android app.
  const FISH_MIN = 3;
  const FISH_MAX = 8;
  const FISH_FOR = (level) =>
    level <= 3 ? 3 : level <= 6 ? 4 : level <= 10 ? 5 : level <= 15 ? 6 : level <= 21 ? 7 : 8;
  // Emoji lengths of the fish in the strip, and how a finished reef plays out.
  const FISH_SIZE = { single: 34, big: 44 };
  const CORAL_START = 1.3; // seconds after the win before the first piece blooms
  const CORAL_STAGGER = 0.12;
  const BANNER_DELAY = 2.6; // the fish settle and the coral blooms before the banner
  const COLORS = ['#f6a55c', '#e8604c', '#b983ff', '#2aa198', '#f2cf63', '#ff7eb6', '#8e7cc3', '#7cc6a4'];
  const KEY_LEVEL = 'reef.level';
  const KEY_BEST = 'reef.best';
  const TRAY = 24;
  const DRAG_SLOP = 6;

  const G = {
    level: 1,
    fishOverride: null,
    deal: null,
    reef: null,
    pieces: [],
    history: [],
    selected: -1,
    won: false,
    shared: false,
    tooMany: false, // sealed holes with no fish left to fill them
    cheat: null, // the whole answer from here, drawn as outlines and holes while set
    hintCells: null,
    hintText: null,
    hintWarn: false,
    homed: 0,
    school: [], // one swimmer per fish, searching, travelling or at home
    strip: { x: 0, y: 0, w: 0, h: 0 }, // the strip, in board pixels (above the board)
    stripScale: 1,
    fishLayer: null,
    wonAt: 0,
    bannerShown: false,
    token: 0,
    cellEls: [],
    layer: null,
  };
  let CELL = 48;
  let press = null; // a pointer that went down on a piece (click or drag)
  let ghost = null;
  let suppressClick = false; // a drag ending on the board must not count as a tap

  // ---- solver worker ----
  const worker = new Worker('worker.js');
  let seq = 0;
  const waiting = new Map();
  worker.onmessage = (e) => {
    const done = waiting.get(e.data.id);
    if (!done) return;
    waiting.delete(e.data.id);
    done(e.data);
  };
  worker.onerror = (e) => setStatus('The solver hit an error: ' + e.message, 'warn');
  const ask = (msg) =>
    new Promise((resolve) => {
      const id = ++seq;
      waiting.set(id, resolve);
      worker.postMessage(Object.assign({ id }, msg));
    });

  // ---- geometry ----
  const dims = (cells) => ({
    h: Math.max(...cells.map((c) => c[0])) + 1,
    w: Math.max(...cells.map((c) => c[1])) + 1,
  });
  function occIndex() {
    const occ = new Int8Array(G.reef.n).fill(-1);
    G.pieces.forEach((p, idx) => {
      if (!p.placed) return;
      for (const [r, c] of p.cells) occ[G.reef.at(p.placed.r + r, p.placed.c + c)] = idx;
    });
    return occ;
  }
  // Can piece idx, with these relative cells, go with its corner at (r0, c0)?
  function canPlace(idx, cells, r0, c0) {
    const occ = occIndex();
    for (const [r, c] of cells) {
      const i = G.reef.at(r0 + r, c0 + c);
      if (i < 0 || (occ[i] >= 0 && occ[i] !== idx)) return false;
    }
    return true;
  }
  // Fish in this reef: the deal's count, whatever the size of each one. Blue
  // tangs (the deal's big count) need two touching squares; the rest are
  // one-square clownfish.
  const fishTotal = () => (G.deal && G.deal.fish) || 0;
  const bigCount = () => (G.deal && G.deal.big) || 0;
  // Keep a waiting piece touching the reef, however far off it was dropped.
  function clampRest(p, r, c) {
    const { h, w } = dims(p.cells);
    return {
      r: Math.max(-(h - 1), Math.min(G.reef.nr - 1, r)),
      c: Math.max(-(w - 1), Math.min(G.reef.nc - 1, c)),
    };
  }

  // ---- rendering ----
  function pieceEl(piece, idx, unit) {
    const el = document.createElement('div');
    el.className = 'piece';
    el.dataset.idx = idx;
    const { h, w } = dims(piece.cells);
    el.style.gridTemplateColumns = `repeat(${w}, ${unit}px)`;
    el.style.gridTemplateRows = `repeat(${h}, ${unit}px)`;
    el.style.setProperty('--unit', unit + 'px');
    for (let r = 0; r < h; r++) {
      for (let c = 0; c < w; c++) {
        const u = document.createElement('i');
        u.className = 'u';
        if (piece.cells.some(([a, b]) => a === r && b === c)) u.style.background = piece.color;
        el.appendChild(u);
      }
    }
    return el;
  }

  // The outline Cheat draws where a piece has to go: the piece's colour,
  // see-through, with a dashed rim on every square.
  function outlineEl(piece, idx, cells) {
    const el = pieceEl({ cells, color: piece.color }, idx, CELL);
    el.className = 'outline';
    el.querySelectorAll('.u').forEach((u) => {
      if (u.style.background) u.style.background += '66'; // about 40 percent
    });
    return el;
  }

  function fitBoard() {
    const width = Math.min(window.innerWidth, 860) - 40;
    CELL = Math.max(26, Math.min(54, Math.floor(width / G.reef.nc)));
  }

  function buildBoard() {
    const reef = G.reef;
    const board = $('#board');
    board.innerHTML = '';
    for (const el of [board, board.parentElement.parentElement]) {
      // the cell size on the board and on #sea above it, whose strip is sized from it
      el.style.setProperty('--cols', reef.nc);
      el.style.setProperty('--rows', reef.nr);
      el.style.setProperty('--cell', CELL + 'px');
    }
    G.cellEls = reef.cells.map(() => null);
    for (let r = 0; r < reef.nr; r++) {
      for (let c = 0; c < reef.nc; c++) {
        const i = reef.at(r, c);
        if (i < 0) continue;
        const el = document.createElement('div');
        el.className = 'cell';
        el.dataset.i = i;
        el.style.left = c * CELL + 'px';
        el.style.top = r * CELL + 'px';
        board.appendChild(el);
        G.cellEls[i] = el;
      }
    }
    G.layer = document.createElement('div');
    board.appendChild(G.layer);
    G.fishLayer = document.createElement('div');
    G.fishLayer.id = 'fishLayer';
    G.fishLayer.setAttribute('aria-hidden', 'true');
    board.appendChild(G.fishLayer);
    for (const f of G.school) G.fishLayer.appendChild(f.el);
    layoutSchool();
  }

  function render() {
    G.layer.innerHTML = '';
    const tray = $('#tray');
    tray.innerHTML = '';
    const waiting = [];
    G.pieces.forEach((p, idx) => {
      const at = p.placed || p.resting;
      const el = pieceEl(p, idx, at ? CELL : TRAY);
      if (idx === G.selected) el.classList.add('sel');
      if (p.placed && p.coral) el.classList.add('coral');
      if (at) {
        el.style.left = at.c * CELL + 'px';
        el.style.top = at.r * CELL + 'px';
        if (!p.placed) {
          el.classList.add('resting'); // dropped on a bad spot: it waits there in red
          waiting.push(el);
        } else {
          G.layer.appendChild(el);
        }
      } else {
        tray.appendChild(el);
      }
    });
    for (const el of waiting) G.layer.appendChild(el); // red pieces lie over placed ones
    if (G.cheat) {
      // the answer lies under the pieces: an outline for every piece not already in place
      for (const mv of G.cheat) {
        if (!('piece' in mv)) continue;
        const p = G.pieces[mv.piece];
        const [r0, c0] = [Math.min(...mv.cells.map((c) => c[0])), Math.min(...mv.cells.map((c) => c[1]))];
        const target = mv.cells.map(([r, c]) => [r - r0, c - c0]);
        if (p.placed && p.placed.r === r0 && p.placed.c === c0 && S.norm(p.cells).join() === S.norm(target).join()) continue;
        const el = outlineEl(p, mv.piece, target);
        el.style.left = c0 * CELL + 'px';
        el.style.top = r0 * CELL + 'px';
        G.layer.insertBefore(el, G.layer.firstChild);
      }
    }
    updateCells();
    updateButtons();
  }

  function updateCells() {
    const a = analyse();
    G.shared = a.shared && !G.won;
    G.tooMany = a.tooMany && !G.won;
    G.homed = a.homes.length;
    G.cellEls.forEach((el, i) => {
      el.className = 'cell';
      el.querySelectorAll('.solFish').forEach((f) => f.remove()); // the fish Cheat shows go when the answer does
      if (G.hintCells && G.hintCells.has(i)) el.classList.add('hintCell');
    });
    for (const reg of a.regions) {
      for (const i of reg.cells) {
        const el = G.cellEls[i];
        if (G.won) el.classList.add('home');
        else if (a.bad.has(i)) el.classList.add('bad');
        else if (reg.home) el.classList.add('claimed');
        else el.classList.add('open');
      }
    }
    syncFish(a.homes); // the fish themselves are drawn in their own layer
    // the holes Cheat shows: brighter, each with the fish that will take it
    if (G.cheat && !G.won) {
      for (const mv of G.cheat) {
        if (!('fish' in mv)) continue;
        const cells = mv.fish_cells.map(([r, c]) => G.reef.at(r, c)).sort((x, y) => x - y);
        cells.forEach((i) => G.cellEls[i].classList.add('solHole'));
        const [first, second] = cells;
        const upright = second !== undefined && G.reef.cells[second][0] !== G.reef.cells[first][0];
        const f = document.createElement('span');
        f.className = 'solFish' + (mv.big ? ' big' : '');
        f.textContent = mv.big ? '🐟' : '🐠';
        if (mv.big) f.style[upright ? 'height' : 'width'] = 'calc(var(--cell) * 2)';
        G.cellEls[first].appendChild(f);
      }
    }
    G.winNow = a.win;
  }

  // Classify the uncovered reef cells: which pockets no loose piece can reach
  // (they are holes from now on), and whether any holes would touch.
  function fitsInside(cells, remaining) {
    const reef = G.reef;
    const inSet = new Set(cells);
    for (const p of remaining) {
      for (const o of S.orientations(p.cells)) {
        for (const i of cells) {
          const [r, c] = reef.cells[i];
          for (let k = 0; k < o.length; k++) {
            const r0 = r - o[k][0];
            const c0 = c - o[k][1];
            let ok = true;
            for (const [dr, dc] of o) {
              const j = reef.at(r0 + dr, c0 + dc);
              if (j < 0 || !inSet.has(j)) {
                ok = false;
                break;
              }
            }
            if (ok) return true;
          }
        }
      }
    }
    return false;
  }

  function analyse() {
    const reef = G.reef;
    const occ = occIndex();
    const seen = new Uint8Array(reef.n);
    const regions = [];
    for (let i = 0; i < reef.n; i++) {
      if (occ[i] >= 0 || seen[i]) continue;
      const cells = [];
      const stack = [i];
      seen[i] = 1;
      while (stack.length) {
        const c = stack.pop();
        cells.push(c);
        for (const j of reef.nb4[c]) {
          if (occ[j] < 0 && !seen[j]) {
            seen[j] = 1;
            stack.push(j);
          }
        }
      }
      regions.push(cells);
    }
    const remaining = G.pieces.filter((p) => !p.placed);
    const allPlaced = remaining.length === 0;
    const sealed = regions.map((cells) => ({ cells, sealed: allPlaced || !fitsInside(cells, remaining) }));
    const owner = new Int16Array(reef.n).fill(-1);
    sealed.forEach((reg, k) => reg.cells.forEach((i) => (owner[i] = k)));
    // Which sealed pockets could be a hole at all: one square or a pair, and
    // touching no other sealed pocket (holes may not touch, even at a corner).
    for (const reg of sealed) {
      reg.shape = reg.sealed && reg.cells.length <= 2;
      reg.home = false;
    }
    for (const reg of sealed) {
      if (!reg.sealed) continue;
      for (const i of reg.cells) {
        for (const j of reef.nb8[i]) {
          const k = owner[j];
          if (k >= 0 && owner[reg.cells[0]] !== k && sealed[k].sealed) reg.shape = false;
        }
      }
    }
    // A pocket is a home only while a fish of its size still needs one, so a
    // finished board houses every fish. A hole with no fish left to fill it is
    // as bad as a touching one: covering the reef with single squares alone
    // must not count as a win while a tang is still waiting for a pair.
    let bigLeft = bigCount();
    let smallLeft = fishTotal() - bigCount();
    const bad = new Set();
    let shared = false;
    let tooMany = false;
    const homes = [];
    for (const reg of sealed) {
      if (!reg.sealed) continue;
      if (reg.shape && reg.cells.length === 1 && smallLeft > 0) {
        smallLeft--;
        reg.home = true;
      } else if (reg.shape && reg.cells.length === 2 && bigLeft > 0) {
        bigLeft--;
        reg.home = true;
      }
      if (reg.home) {
        homes.push({ cells: reg.cells.slice().sort((x, y) => x - y), big: reg.cells.length === 2 });
      } else {
        if (reg.shape) tooMany = true; // a fine hole, but no fish left to fill it
        else shared = true; // too big for one fish, or touching another hole
        reg.cells.forEach((i) => bad.add(i));
      }
    }
    const win = allPlaced && bad.size === 0 && homes.length === fishTotal();
    return { regions: sealed, allPlaced, bad, shared, tooMany, win, homes };
  }

  // ---- the fish ----
  // Every fish of the reef is a swimmer drawn in a layer over the reef: it
  // searches the strip above the board until a hole of its size is sealed,
  // swims there along a curved path, hovers in it blowing bubbles, and swims
  // back if the hole reopens. Positions are in board pixels, so the strip,
  // which sits above the board, has negative y.
  const moveToward = (v, target, step) => (v < target ? Math.min(target, v + step) : Math.max(target, v - step));

  function newSwimmer(kind, seed) {
    const el = document.createElement('span');
    el.className = 'swimmer ' + kind;
    el.textContent = kind === 'big' ? '🐟' : '🐠';
    return {
      kind,
      seed,
      el,
      where: 'school', // 'school' | 'travel' | 'home'
      home: null, // the sealed pocket it is going to or lives in
      back: false, // travelling back to the strip
      x: 0,
      y: 0,
      from: null,
      ctrl: null,
      to: null,
      t: 0,
      dur: 0.75,
      delay: 0,
      settle: 0,
      facing: 1, // 1 swims right, -1 left
      speed: 0.4, // 0 still .. 1 darting
      lean: 0,
      wag: seed * 6.283,
      clock: seed * 3,
      mood: 'cruise',
      timer: 0.3 + seed,
      lane: [0, 0],
      baseY: 0,
    };
  }

  function makeSchool() {
    G.school = [];
    const total = fishTotal();
    const big = bigCount();
    for (let i = 0; i < big; i++) G.school.push(newSwimmer('big', 0.1 + i * 0.77));
    for (let i = 0; i < total - big; i++) G.school.push(newSwimmer('single', 0.2 + (i + big) * 0.77));
    for (const f of G.school) G.fishLayer.appendChild(f.el);
    layoutSchool();
  }

  // Where the strip sits relative to the board.
  function layoutSchool() {
    if (!G.reef || !G.fishLayer) return;
    const s = $('#school').getBoundingClientRect();
    const b = $('#board').getBoundingClientRect();
    G.strip = { x: s.left - b.left, y: s.top - b.top, w: s.width, h: s.height };
    layoutLanes();
  }

  // The fish still searching share the strip in lanes as wide as the room
  // each one needs; the whole school shrinks only when the strip is crowded.
  function layoutLanes() {
    const strip = G.strip;
    const searching = G.school.filter((f) => f.where === 'school');
    const room = (f) => FISH_SIZE[f.kind] + 8;
    let need = 0;
    for (const f of searching) need += room(f);
    G.stripScale = Math.min(1, (strip.w - 8) / Math.max(1, need));
    let x = strip.x;
    for (const f of searching) {
      const size = FISH_SIZE[f.kind] * G.stripScale;
      const laneW = (strip.w * room(f)) / Math.max(1, need);
      const x0 = x + 4 + size / 2;
      f.lane = [x0, Math.max(x0, x + laneW - 4 - size / 2)];
      x += laneW;
      f.baseY = strip.y + strip.h / 2 + Math.sin(f.seed * 7) * 6;
      f.x = Math.min(Math.max(f.x, f.lane[0]), f.lane[1]);
      f.y = f.baseY;
    }
  }

  // The middle of a sealed pocket, and whether a tang there stands upright.
  function homeCentre(cells) {
    const rs = cells.map((i) => G.reef.cells[i][0]);
    const cs = cells.map((i) => G.reef.cells[i][1]);
    const r0 = Math.min(...rs);
    const c0 = Math.min(...cs);
    return {
      x: (c0 + (Math.max(...cs) - c0 + 1) / 2) * CELL,
      y: (r0 + (Math.max(...rs) - r0 + 1) / 2) * CELL,
      upright: Math.max(...rs) > r0,
    };
  }

  // Swim to a point along a curved path.
  function goTo(f, target, dur) {
    f.from = { x: f.x, y: f.y };
    f.to = target;
    f.t = 0;
    f.dur = dur;
    f.where = 'travel';
    const dx = target.x - f.x;
    const dy = target.y - f.y;
    const len = Math.hypot(dx, dy) || 1;
    const lift = Math.min(70, len * 0.35) * (CELL / 48);
    f.ctrl = { x: (f.x + target.x) / 2 + (dy / len) * lift, y: (f.y + target.y) / 2 - (dx / len) * lift };
  }

  // After every change to the reef: a newly sealed home calls a searching fish
  // of its size, and a fish whose home vanished turns back to the strip.
  function syncFish(homes) {
    const key = (cells) => cells.join(',');
    const now = new Map(homes.map((h) => [key(h.cells), h]));
    for (const f of G.school) {
      if (f.home && !now.has(key(f.home.cells))) {
        f.home = null;
        f.back = true;
        f.delay = 0;
        goTo(f, { x: G.strip.x + Math.random() * G.strip.w, y: G.strip.y + G.strip.h / 2 }, 0.6);
      }
    }
    let stagger = 0;
    for (const [k, h] of now) {
      if (G.school.some((f) => f.home && key(f.home.cells) === k)) continue;
      const f = G.school.find(
        (f) => !f.home && (f.kind === 'big') === h.big && (f.where === 'school' || (f.where === 'travel' && f.back))
      );
      if (!f) continue;
      f.home = h;
      f.back = false;
      f.delay = stagger;
      stagger += 0.09;
      goTo(f, homeCentre(h.cells), 0.75);
    }
  }

  function rest(f) {
    f.mood = 'hover';
    f.timer = 0.3 + Math.random() * 0.5;
    f.speed = 0.1;
  }

  function pickMood(f) {
    const r = Math.random();
    if (r < 0.18) {
      f.mood = 'hover';
      f.timer = 0.4 + Math.random() * 0.5;
    } else if (r < 0.32) {
      f.mood = 'peek'; // look up at the reef
      f.timer = 0.6 + Math.random() * 0.6;
    } else if (r < 0.42) {
      f.mood = 'dart';
      f.timer = 0.2 + Math.random() * 0.12;
    } else {
      f.mood = 'cruise';
      f.timer = 0.8 + Math.random() * 1.2;
    }
  }

  // Search the lane: cruise, hover and glance around, dart, or peek up at the reef.
  function updateSchool(f, dt, sc) {
    f.timer -= dt;
    if (f.timer <= 0) pickMood(f);
    if (f.mood === 'hover') {
      f.speed = moveToward(f.speed, 0.12, dt * 3);
      f.lean = moveToward(f.lean, 0, dt * 2);
    } else if (f.mood === 'peek') {
      f.speed = moveToward(f.speed, 0.15, dt * 3);
      f.lean = moveToward(f.lean, -0.3 * f.facing, dt * 3);
    } else if (f.mood === 'dart') {
      f.speed = 1;
    } else {
      f.speed = moveToward(f.speed, 0.45, dt * 2);
      f.lean = moveToward(f.lean, 0, dt * 2);
    }
    f.x += f.facing * (16 + 120 * f.speed) * sc * dt;
    f.y = f.baseY + Math.sin(f.clock * 1.7 + f.seed * 6) * 3;
    if (f.x < f.lane[0]) {
      f.x = f.lane[0];
      f.facing = 1;
      rest(f);
    } else if (f.x > f.lane[1]) {
      f.x = f.lane[1];
      f.facing = -1;
      rest(f);
    }
    f.wag += dt * (3 + 14 * f.speed);
  }

  function updateTravel(f, dt) {
    if (f.delay > 0) {
      f.delay -= dt;
      f.wag += dt * 8;
      return;
    }
    f.t += dt / f.dur;
    const u = Math.min(1, f.t);
    const ax = f.from.x + (f.ctrl.x - f.from.x) * u;
    const ay = f.from.y + (f.ctrl.y - f.from.y) * u;
    const bx = f.ctrl.x + (f.to.x - f.ctrl.x) * u;
    const by = f.ctrl.y + (f.to.y - f.ctrl.y) * u;
    const px = ax + (bx - ax) * u;
    const py = ay + (by - ay) * u;
    const vx = px - f.x;
    const vy = py - f.y;
    f.x = px;
    f.y = py;
    if (Math.abs(vx) > 0.5) f.facing = Math.sign(vx);
    f.speed = 1;
    f.lean = Math.max(-0.45, Math.min(0.45, (vy / Math.max(1, Math.abs(vx))) * 0.5)) * f.facing;
    f.wag += dt * 18;
    if (f.t >= 1) {
      f.where = f.back ? 'school' : 'home';
      if (f.back) f.timer = 0.6;
      else {
        f.settle = 0.5;
        f.speed = 0.8;
      }
      f.lean = 0;
    }
  }

  // Hover in the hole and look around. A tang in an upright pair of squares
  // turns on its side to fit.
  function updateHome(f, dt) {
    f.settle = Math.max(0, f.settle - dt);
    f.speed = moveToward(f.speed, f.settle > 0 ? 0.8 : 0.22, dt * 2);
    const c = homeCentre(f.home.cells);
    const reach = (f.kind === 'big' ? 1.6 : 3.0) * (CELL / 48);
    const r = reach + reach * Math.sin(f.clock * 0.9 + f.seed * 5);
    f.x = c.x + Math.cos(f.clock * 1.3 + f.seed * 9) * r;
    f.y = c.y + Math.sin(f.clock * 2.1 + f.seed * 4) * r * 0.6;
    if (c.upright) f.lean = moveToward(f.lean, (Math.PI / 2) * -f.facing, dt * 6);
    else f.lean = Math.sin(f.clock * 1.1 + f.seed) * 0.08;
    if (Math.random() < dt * 0.25) {
      f.facing = -f.facing;
      f.speed = 0.6;
    }
    f.wag += dt * (3 + 12 * f.speed);
  }

  function drawFish(f) {
    const base = FISH_SIZE[f.kind];
    // its length in the strip, the size of its hole at home, blended on the way
    const homeScale = f.kind === 'big' ? (CELL * 1.08) / base : (CELL * 0.74) / base;
    let s = G.stripScale;
    if (f.where === 'home') s = homeScale;
    else if (f.where === 'travel') {
      const u = Math.min(1, Math.max(0, f.t));
      const e = u * u * (3 - 2 * u);
      s = f.back ? homeScale + (G.stripScale - homeScale) * e : G.stripScale + (homeScale - G.stripScale) * e;
    }
    const stretch = 1 + 0.1 * f.speed;
    const swing = Math.sin(f.wag * 2.2) * 0.1 * (0.3 + f.speed); // the tail wag, as a swing of the body
    // (a tang at home in an upright pair already carries its quarter turn in f.lean, see updateHome)
    f.angle = f.lean + swing;
    f.el.style.transform =
      `translate(calc(${f.x.toFixed(1)}px - 0.5em), calc(${f.y.toFixed(1)}px - 0.5em)) rotate(${f.angle.toFixed(3)}rad)` +
      ` scale(${(-f.facing * stretch * s).toFixed(3)}, ${(s / Math.sqrt(stretch)).toFixed(3)})`;
  }

  let nextBubble = 1.5;
  // Every so often a fish at home blows a bubble.
  function blowBubbles(dt) {
    nextBubble -= dt;
    if (nextBubble > 0) return;
    nextBubble = 0.5 + Math.random() * 0.9;
    const home = G.school.filter((f) => f.where === 'home');
    if (!home.length) return;
    const f = home[(Math.random() * home.length) | 0];
    const b = document.createElement('span');
    b.className = 'bubble';
    const size = 5 + Math.random() * 5;
    b.style.cssText = `width:${size}px;height:${size}px;left:${f.x + f.facing * 10}px;top:${f.y - 14}px;animation-duration:${(0.9 + Math.random() * 0.5).toFixed(2)}s`;
    G.fishLayer.appendChild(b);
    setTimeout(() => b.remove(), 1500);
  }

  // A finished reef: the fish swim home first, then the pieces bloom into
  // coral one after another, and only then does the banner show.
  function finishReef(now) {
    if (!G.won || !G.wonAt) return;
    const t = now - G.wonAt;
    G.pieces.forEach((p, idx) => {
      if (p.placed && !p.coral && t >= CORAL_START + idx * CORAL_STAGGER) {
        p.coral = true;
        const el = G.layer.querySelector(`.piece[data-idx="${idx}"]`);
        if (el) el.classList.add('coral');
      }
    });
    if (!G.bannerShown && t >= BANNER_DELAY) {
      G.bannerShown = true;
      showBanner(`Reef ${G.level} complete · ${fishTotal()} fish at home`);
    }
  }

  let raf = 0;
  let lastTick = 0;
  function tick(now) {
    raf = 0;
    if (!G.reef) return;
    const dt = lastTick ? Math.min(0.05, (now - lastTick) / 1000) : 0.016;
    lastTick = now;
    const sc = Math.min(1.5, G.strip.w / 500); // swim speeds, by the room there is
    layoutLanes();
    for (const f of G.school) {
      f.clock += dt;
      // The fish are the game's own look, asked for by the player, so they swim
      // whatever the system's reduced-motion setting says.
      if (f.where === 'school') updateSchool(f, dt, sc);
      else if (f.where === 'travel') updateTravel(f, dt);
      else updateHome(f, dt);
      drawFish(f);
    }
    blowBubbles(dt);
    finishReef(now / 1000);
    raf = requestAnimationFrame(tick);
  }
  function startFish() {
    if (raf) return;
    lastTick = 0;
    raf = requestAnimationFrame(tick);
  }

  // ---- status, buttons, banner ----
  function setStatus(text, kind) {
    const el = $('#status');
    el.textContent = text;
    el.className = kind || '';
  }
  function updateStatus() {
    const left = G.pieces.filter((p) => !p.placed).length;
    const waiting = G.pieces.some((p) => !p.placed && p.resting);
    const loose = fishTotal() - G.homed;
    if (G.won) {
      setStatus(`Reef ${G.level} complete! All ${fishTotal()} fish are home.`, 'good');
    } else if (G.tooMany) {
      setStatus('There are more holes than fish. Cover one of the red holes.', 'warn');
    } else if (G.shared) {
      setStatus('Those cells would be one shared hole. Fish need separate holes.', 'warn');
    } else if (waiting) {
      setStatus('A red piece does not fit where it is. Tap a square to move it there, or drag it.');
    } else if (G.hintText) {
      setStatus(G.hintText, G.hintWarn ? 'warn' : ''); // keep the message that hint() wrote
    } else if (G.cheat) {
      setStatus('Copy the outlines: each piece goes on its own outline, and the fish take the holes that are left.');
    } else if (!G.deal) {
      setStatus('That reef could not be dealt. Try another number.', 'warn');
    } else if (left === G.pieces.length) {
      const tangs = bigCount();
      const tang =
        tangs > 1 ? 'Blue tangs need two squares together. ' : tangs ? 'The blue tang needs two squares together. ' : '';
      setStatus(`House ${fishTotal()} fish. ${tang}Drag coral onto the reef, or tap a piece and then tap a square.`);
    } else {
      setStatus(`${left} piece${left === 1 ? '' : 's'} left · ${loose} fish still need${loose === 1 ? 's' : ''} a home`);
    }
  }
  function updateButtons() {
    const idx = press && press.moved ? press.idx : G.selected;
    const p = G.pieces[idx];
    $('#rotate').disabled = $('#flip').disabled = !p || G.won;
    $('#takeBack').disabled = !p || (!p.placed && !p.resting) || G.won;
    $('#undo').disabled = G.history.length === 0 || G.won;
    $('#reset').disabled = G.won || G.pieces.every((q) => !q.placed && !q.resting);
    $('#hint').disabled = G.won || !G.deal;
    $('#cheat').disabled = G.won || !G.deal;
    $('#cheat').classList.toggle('active', Boolean(G.cheat)); // lit while the answer is showing
    $('#fishDown').disabled = !G.deal || currentFish() <= FISH_MIN;
    $('#fishUp').disabled = !G.deal || currentFish() >= FISH_MAX;
  }
  function showBanner(text) {
    $('#banner .bannerText').textContent = text;
    $('#banner').hidden = false;
  }

  // ---- moves ----
  function pushHistory() {
    const snap = (at) => at && { r: at.r, c: at.c };
    G.history.push(G.pieces.map((p) => ({ placed: snap(p.placed), resting: snap(p.resting) })));
  }
  function clearHint() {
    if (!G.hintCells && !G.hintText) return;
    G.hintCells = null;
    G.hintText = null;
    G.hintWarn = false;
    G.layer.querySelectorAll('.hint').forEach((el) => el.classList.remove('hint'));
    $('#tray').querySelectorAll('.hint').forEach((el) => el.classList.remove('hint'));
  }
  function afterMove() {
    clearHint();
    G.moveToken = (G.moveToken || 0) + 1;
    render();
    if (G.winNow && !G.won) {
      G.won = true;
      G.selected = -1;
      try {
        const best = Number(localStorage.getItem(KEY_BEST) || 1);
        if (G.level >= best) localStorage.setItem(KEY_BEST, String(G.level + 1));
      } catch (err) {
        /* storage unavailable */
      }
      G.cheat = null; // the answer has been played
      G.wonAt = performance.now() / 1000; // finishReef() brings the coral, then the banner
      render();
      finishReef(G.wonAt);
    }
    updateStatus();
  }
  function undo() {
    if (!G.history.length || G.won) return;
    const snap = G.history.pop();
    G.pieces.forEach((p, i) => {
      p.placed = snap[i].placed && { r: snap[i].placed.r, c: snap[i].placed.c };
      p.resting = snap[i].resting && { r: snap[i].resting.r, c: snap[i].resting.c };
    });
    G.selected = -1;
    afterMove();
  }
  function reset() {
    if (G.won) return;
    pushHistory();
    G.pieces.forEach((p) => {
      p.placed = null;
      p.resting = null;
    });
    G.selected = -1;
    afterMove();
  }
  function takeBack(idx) {
    const p = G.pieces[idx];
    if (!p || (!p.placed && !p.resting) || G.won) return;
    pushHistory();
    p.placed = null;
    p.resting = null;
    afterMove();
  }
  function shake(el) {
    el.classList.remove('shake');
    void el.offsetWidth;
    el.classList.add('shake');
  }
  // Rotate or flip a piece. In the tray it just turns; on the reef it turns in
  // place if the new orientation still fits.
  function turn(idx, fn) {
    const p = G.pieces[idx];
    if (!p || G.won) return;
    const next = fn(p.cells);
    if (press && press.moved && press.idx === idx) return; // handled by the drag keys
    if (!p.placed) {
      p.cells = next;
      render();
      return;
    }
    const { h, w } = dims(p.cells);
    const nh = dims(next).h;
    const nw = dims(next).w;
    const { r, c } = p.placed;
    const spots = [
      [r, c],
      [r - Math.floor((nh - h) / 2), c - Math.floor((nw - w) / 2)],
      [r - (nh - h), c - (nw - w)],
    ];
    for (const [rr, cc] of spots) {
      if (canPlace(idx, next, rr, cc)) {
        pushHistory();
        p.cells = next;
        p.placed = { r: rr, c: cc };
        afterMove();
        return;
      }
    }
    const el = G.layer.querySelector(`.piece[data-idx="${idx}"]`);
    if (el) shake(el);
  }

  // ---- pointer input ----
  document.addEventListener(
    'pointerdown',
    (e) => {
      if (e.button === 2 || press) return;
      const pieceEl = e.target.closest('.piece');
      if (!pieceEl || G.won) return;
      const idx = Number(pieceEl.dataset.idx);
      const p = G.pieces[idx];
      const rect = pieceEl.getBoundingClientRect();
      const unit = rect.width / dims(p.cells).w;
      press = {
        idx,
        x: e.clientX,
        y: e.clientY,
        gc: Math.max(0, Math.min(dims(p.cells).w - 1, Math.floor((e.clientX - rect.left) / unit))),
        gr: Math.max(0, Math.min(dims(p.cells).h - 1, Math.floor((e.clientY - rect.top) / unit))),
        origin: p.placed,
        resting: p.resting,
        moved: false,
        valid: false,
      };
      window.addEventListener('pointermove', onMove);
      window.addEventListener('pointerup', onUp);
      window.addEventListener('pointercancel', onCancel);
      e.preventDefault();
    },
    { passive: false }
  );

  function onMove(e) {
    if (!press) return;
    if (!press.moved) {
      if (Math.hypot(e.clientX - press.x, e.clientY - press.y) < DRAG_SLOP) return;
      beginDrag();
    }
    updateGhost(e);
  }
  function beginDrag() {
    const p = G.pieces[press.idx];
    pushHistory();
    p.placed = null;
    p.resting = null;
    G.selected = -1;
    clearHint();
    render();
    ghost = pieceEl(p, press.idx, CELL);
    ghost.classList.add('ghost');
    G.layer.appendChild(ghost);
    press.moved = true;
  }
  function updateGhost(e) {
    const p = G.pieces[press.idx];
    const rect = $('#board').getBoundingClientRect();
    const px = e.clientX - rect.left;
    const py = e.clientY - rect.top;
    press.r0 = Math.round((py - (press.gr + 0.5) * CELL) / CELL);
    press.c0 = Math.round((px - (press.gc + 0.5) * CELL) / CELL);
    const near = px > -CELL && py > -CELL && px < rect.width + CELL && py < rect.height + CELL;
    press.near = near;
    press.valid = near && canPlace(press.idx, p.cells, press.r0, press.c0);
    ghost.style.left = press.c0 * CELL + 'px';
    ghost.style.top = press.r0 * CELL + 'px';
    ghost.classList.toggle('bad', !press.valid);
  }
  function rebuildGhost() {
    const p = G.pieces[press.idx];
    const fresh = pieceEl(p, press.idx, CELL);
    fresh.classList.add('ghost');
    fresh.classList.toggle('bad', !press.valid);
    fresh.style.left = ghost.style.left;
    fresh.style.top = ghost.style.top;
    ghost.replaceWith(fresh);
    ghost = fresh;
  }
  function endPress() {
    window.removeEventListener('pointermove', onMove);
    window.removeEventListener('pointerup', onUp);
    window.removeEventListener('pointercancel', onCancel);
    press = null;
    if (ghost) {
      ghost.remove();
      ghost = null;
    }
    updateButtons();
  }
  function onUp(e) {
    if (!press) return;
    if (!press.moved) {
      // a tap: select or deselect the piece
      const idx = press.idx;
      endPress();
      G.selected = G.selected === idx ? -1 : idx;
      clearHint();
      render();
      updateStatus();
      return;
    }
    updateGhost(e);
    const p = G.pieces[press.idx];
    if (press.valid) {
      p.placed = { r: press.r0, c: press.c0 };
      p.resting = null;
      G.selected = -1;
    } else if (press.near) {
      p.placed = null; // a bad spot over the reef: it waits there in red until it fits
      p.resting = clampRest(p, press.r0, press.c0);
      G.selected = press.idx;
    } else {
      p.placed = null; // dropped away from the reef: back to the tray
      p.resting = null;
      G.selected = press.idx;
    }
    endPress();
    suppressClick = true;
    setTimeout(() => (suppressClick = false), 0);
    afterMove();
  }
  function onCancel() {
    if (!press) return;
    if (press.moved) {
      G.pieces[press.idx].placed = press.origin;
      G.pieces[press.idx].resting = press.resting;
      G.history.pop();
    }
    endPress();
    suppressClick = true;
    setTimeout(() => (suppressClick = false), 0);
    render();
    updateStatus();
  }

  // Tap a reef square: pick the piece on it, or move the selected piece so its
  // middle lands there, whether it is in the tray, waiting in red, or already
  // on the reef. A spot that does not fit leaves it waiting there in red.
  $('#board').addEventListener('click', (e) => {
    const cellEl = e.target.closest('.cell');
    if (!cellEl || G.won || suppressClick) return;
    const i = Number(cellEl.dataset.i);
    const occ = occIndex();
    let placed = false;
    if (occ[i] >= 0) {
      G.selected = occ[i];
    } else {
      const p = G.pieces[G.selected];
      if (!p) {
        G.selected = -1;
      } else {
        const [r, c] = G.reef.cells[i];
        const { h, w } = dims(p.cells);
        const spots = [
          [r - Math.floor((h - 1) / 2), c - Math.floor((w - 1) / 2)],
          [r, c],
        ];
        pushHistory();
        p.placed = null;
        for (const [rr, cc] of spots) {
          if (canPlace(G.selected, p.cells, rr, cc)) {
            p.placed = { r: rr, c: cc };
            p.resting = null;
            placed = true;
            break;
          }
        }
        if (placed) G.selected = -1;
        else p.resting = clampRest(p, spots[0][0], spots[0][1]); // one tap from a better spot
      }
    }
    afterMove();
  });

  document.addEventListener('contextmenu', (e) => {
    const pieceEl = e.target.closest('.piece');
    if (!pieceEl || G.won) return;
    e.preventDefault();
    takeBack(Number(pieceEl.dataset.idx));
  });

  window.addEventListener('keydown', (e) => {
    if (e.target.tagName === 'INPUT') return;
    const k = e.key.toLowerCase();
    const idx = press && press.moved ? press.idx : G.selected;
    if (k === 'r' || k === 'f') {
      e.preventDefault();
      const p = G.pieces[idx];
      if (!p) return;
      if (press && press.moved) {
        const { h, w } = dims(p.cells);
        if (k === 'r') {
          const oldRow = press.gr;
          press.gr = press.gc;
          press.gc = h - 1 - oldRow;
        } else {
          press.gc = w - 1 - press.gc;
        }
        p.cells = k === 'r' ? S.rotateCW(p.cells) : S.flipH(p.cells);
        rebuildGhost();
      } else {
        turn(idx, k === 'r' ? S.rotateCW : S.flipH);
      }
    } else if (k === 'escape') {
      if (press && press.moved) onCancel();
      else {
        G.selected = -1;
        clearHint();
        render();
        updateStatus();
      }
    } else if (k === 'z' && (e.ctrlKey || e.metaKey)) {
      e.preventDefault();
      undo();
    } else if (k === 'backspace' || k === 'delete') {
      e.preventDefault();
      takeBack(G.selected);
    }
  });

  // ---- hint ----
  // The solver is asked for a move only when Hint is pressed: a position with
  // no finish is never announced on its own after a move.
  async function hint() {
    if (G.won || !G.deal) return;
    clearHint();
    render();
    setStatus('Thinking of a good move…');
    const token = G.token;
    const moveToken = G.moveToken;
    const state = G.pieces
      .filter((p) => p.placed)
      .map((p) => ({ piece: G.pieces.indexOf(p), cells: p.cells.map(([r, c]) => [p.placed.r + r, p.placed.c + c]) }));
    const res = await ask({ cmd: 'solve', rows: G.deal.rows, pieces: G.deal.pieces, state, big: bigCount() });
    if (token !== G.token || moveToken !== G.moveToken || G.won) return;
    if (!res.move) {
      if (res.result === 'unknown') G.hintText = 'Still looking. Try again in a moment.';
      else {
        G.hintText = 'No way to finish from here. Undo a move or reset.';
        G.hintWarn = true;
      }
      setStatus(G.hintText, G.hintWarn ? 'warn' : '');
      return;
    }
    if ('fish' in res.move) {
      G.hintCells = new Set((res.move.fish_cells || [res.move.fish]).map(([r, c]) => G.reef.at(r, c)));
      G.hintText = res.move.big
        ? 'Leave those two glowing squares open for the blue tang.'
        : 'Leave that glowing square open: a fish will move in.';
    } else {
      const idx = res.move.piece;
      const p = G.pieces[idx];
      G.hintCells = new Set(res.move.cells.map(([r, c]) => G.reef.at(r, c)));
      G.selected = p.placed ? idx : -1;
      G.hintText = p.placed ? 'That piece is in the right place. Build around it.' : 'Try the glowing piece.';
    }
    setStatus(G.hintText);
    render();
    const el = (res.move.piece != null && G.pieces[res.move.piece].placed ? G.layer : $('#tray')).querySelector(
      `.piece[data-idx="${res.move.piece}"]`
    );
    if (el && res.move.piece != null) el.classList.add('hint');
  }

  // ---- cheat ----
  // Cheat shows the whole answer from the current position: an outline where
  // every piece goes and the holes the fish will take, so a player who is
  // lost can see what finishing looks like and copy it. Pieces already in a
  // place that belongs to a finish keep theirs. It stays until Cheat is
  // pressed again, the reef changes or the reef is finished.
  async function cheat() {
    if (G.won || !G.deal) return;
    if (G.cheat) {
      G.cheat = null;
      clearHint();
      render();
      updateStatus();
      return;
    }
    const token = G.token;
    const moveToken = G.moveToken;
    clearHint();
    render();
    setStatus('Working out an answer…');
    const state = G.pieces
      .filter((p) => p.placed)
      .map((p) => ({ piece: G.pieces.indexOf(p), cells: p.cells.map(([r, c]) => [p.placed.r + r, p.placed.c + c]) }));
    const res = await ask({ cmd: 'solve', rows: G.deal.rows, pieces: G.deal.pieces, state, big: bigCount() });
    if (token !== G.token || moveToken !== G.moveToken || G.won) return; // the player moved on
    if (!res.solution) {
      if (res.result === 'unknown') G.hintText = 'Still working. Try Cheat again in a moment.';
      else {
        G.hintText = 'Nothing finishes from here. Press Reset, then Cheat again.';
        G.hintWarn = true;
      }
      setStatus(G.hintText, G.hintWarn ? 'warn' : '');
      return;
    }
    G.cheat = res.solution;
    G.hintText = 'Put each piece on its outline. The fish take the holes that are left: a clownfish one square, the blue tang two.';
    setStatus(G.hintText);
    render();
  }

  // ---- dealing ----
  async function loadLevel(n, keepFish) {
    n = Math.max(1, Math.min(999999, Math.floor(Number(n)) || 1));
    G.level = n;
    $('#level').value = n;
    try {
      localStorage.setItem(KEY_LEVEL, String(n));
    } catch (err) {
      /* storage unavailable */
    }
    if (!keepFish) G.fishOverride = null;
    const fish = Math.max(FISH_MIN, Math.min(FISH_MAX, G.fishOverride || FISH_FOR(n)));
    const token = ++G.token;
    G.moveToken = 0;
    G.won = false;
    G.wonAt = 0;
    G.bannerShown = false;
    G.shared = false;
    G.tooMany = false;
    G.cheat = null;
    G.hintCells = null;
    G.hintText = null;
    G.hintWarn = false;
    G.selected = -1;
    G.history = [];
    G.school = []; // the board is cleared next, and the fish with it
    $('#banner').hidden = true;
    $('#fishCount').textContent = String(fish);
    $('#meta').textContent = 'dealing…';
    $('#board').innerHTML = '';
    $('#tray').innerHTML = '';
    updateButtons();
    const res = await ask({ cmd: 'deal', dealNo: n, fish, rule: 'strict' });
    if (token !== G.token) return;
    if (!res.deal) {
      $('#meta').textContent = 'no deal';
      setStatus('That reef could not be dealt. Try another number.', 'warn');
      return;
    }
    G.deal = res.deal;
    G.reef = new S.Reef(res.deal.rows);
    G.pieces = res.deal.pieces.map((name, i) => ({
      name,
      cells: S.SHAPES[name].map((c) => c.slice()),
      placed: null,
      resting: null, // where a piece dropped on a bad spot waits, shown red
      coral: false, // blooms on a finished reef
      color: COLORS[i % COLORS.length],
    }));
    fitBoard();
    buildBoard();
    makeSchool();
    render();
    afterMove();
    startFish();
    $('#meta').textContent = `${res.deal.label} reef · ${res.deal.exact ? 'about ' : ''}${res.deal.ways}${res.deal.exact ? '' : '+'} ways`;
    $('#tangRule').hidden = !bigCount();
  }

  function currentFish() {
    return G.fishOverride || FISH_FOR(G.level);
  }

  $('#prev').addEventListener('click', () => loadLevel(G.level - 1));
  $('#next').addEventListener('click', () => loadLevel(G.level + 1));
  $('#nextDeal').addEventListener('click', () => loadLevel(G.level + 1));
  $('#level').addEventListener('change', (e) => loadLevel(e.target.value));
  $('#fishDown').addEventListener('click', () => {
    G.fishOverride = Math.max(FISH_MIN, currentFish() - 1);
    loadLevel(G.level, true);
  });
  $('#fishUp').addEventListener('click', () => {
    G.fishOverride = Math.min(FISH_MAX, currentFish() + 1);
    loadLevel(G.level, true);
  });
  $('#undo').addEventListener('click', undo);
  $('#reset').addEventListener('click', reset);
  $('#hint').addEventListener('click', hint);
  $('#cheat').addEventListener('click', cheat);
  $('#rotate').addEventListener('click', () => turn(G.selected, S.rotateCW));
  $('#flip').addEventListener('click', () => turn(G.selected, S.flipH));
  $('#takeBack').addEventListener('click', () => takeBack(G.selected));
  window.addEventListener('resize', () => {
    if (!G.reef) return;
    const old = CELL;
    fitBoard();
    layoutSchool(); // the strip follows the window width even when the cells do not change
    if (CELL === old) return;
    buildBoard();
    render();
  });

  $('#ruleText').textContent = 'no two holes may share an edge or a corner.';
  self.__reef = G; // handle for tests and debugging in the console
  loadLevel(Number(localStorage.getItem(KEY_LEVEL)) || 1);
})();
