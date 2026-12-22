/* solver.js: polyomino exact-cover solver and seeded dealer for the reef game.
   Loads in the page (window.ReefSolver), in a classic web worker, or in Node. */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.ReefSolver = api;
})(typeof self !== 'undefined' ? self : globalThis, function () {
  'use strict';

  // Verified pentomino offsets (row, col), plus a 2x3 block "B".
  const SHAPES = {
    F: [[0, 1], [0, 2], [1, 0], [1, 1], [2, 1]],
    I: [[0, 0], [0, 1], [0, 2], [0, 3], [0, 4]],
    L: [[0, 0], [1, 0], [2, 0], [3, 0], [3, 1]],
    N: [[0, 2], [0, 3], [1, 0], [1, 1], [1, 2]],
    P: [[0, 0], [0, 1], [1, 0], [1, 1], [2, 0]],
    T: [[0, 0], [0, 1], [0, 2], [1, 1], [2, 1]],
    U: [[0, 0], [0, 2], [1, 0], [1, 1], [1, 2]],
    V: [[0, 0], [1, 0], [2, 0], [2, 1], [2, 2]],
    W: [[0, 0], [1, 0], [1, 1], [2, 1], [2, 2]],
    X: [[0, 1], [1, 0], [1, 1], [1, 2], [2, 1]],
    Y: [[0, 1], [1, 0], [1, 1], [2, 1], [3, 1]],
    Z: [[0, 0], [0, 1], [1, 1], [2, 1], [2, 2]],
    B: [[0, 0], [0, 1], [0, 2], [1, 0], [1, 1], [1, 2]],
  };

  function norm(cells) {
    const mr = Math.min(...cells.map((c) => c[0]));
    const mc = Math.min(...cells.map((c) => c[1]));
    return cells
      .map(([r, c]) => [r - mr, c - mc])
      .sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  }
  function rotateCW(cells) {
    return norm(cells.map(([r, c]) => [c, -r]));
  }
  function flipH(cells) {
    return norm(cells.map(([r, c]) => [r, -c]));
  }
  function shapeKey(cells) {
    return cells.map((c) => c.join(',')).join(';');
  }
  function orientations(cells) {
    const seen = new Map();
    let cur = norm(cells.map((c) => c.slice()));
    for (let f = 0; f < 2; f++) {
      for (let i = 0; i < 4; i++) {
        const k = shapeKey(cur);
        if (!seen.has(k)) seen.set(k, cur);
        cur = rotateCW(cur);
      }
      cur = flipH(cur);
    }
    return [...seen.values()];
  }

  // Reef: rows of '#' (reef) and '.' (open water). Cells are indexed row-major.
  class Reef {
    constructor(rows) {
      this.nr = rows.length;
      this.nc = Math.max(...rows.map((r) => r.length));
      this.rows = rows;
      this.index = new Int16Array(this.nr * this.nc).fill(-1);
      this.cells = [];
      for (let r = 0; r < this.nr; r++) {
        for (let c = 0; c < this.nc; c++) {
          if (rows[r][c] === '#') {
            this.index[r * this.nc + c] = this.cells.length;
            this.cells.push([r, c]);
          }
        }
      }
      this.n = this.cells.length;
      this.nb4 = this.cells.map(() => []);
      this.nb8 = this.cells.map(() => []);
      const link = (i, r, c, diag) => {
        if (r < 0 || c < 0 || r >= this.nr || c >= this.nc) return;
        const j = this.index[r * this.nc + c];
        if (j >= 0) (diag ? this.nb8 : this.nb4)[i].push(j);
      };
      this.cells.forEach(([r, c], i) => {
        [[1, 0], [-1, 0], [0, 1], [0, -1]].forEach(([dr, dc]) => link(i, r + dr, c + dc, false));
        [[1, 1], [1, -1], [-1, 1], [-1, -1]].forEach(([dr, dc]) => link(i, r + dr, c + dc, true));
      });
      this.nb8 = this.nb8.map((diag, i) => diag.concat(this.nb4[i]));
    }
    at(r, c) {
      if (r < 0 || c < 0 || r >= this.nr || c >= this.nc) return -1;
      return this.index[r * this.nc + c];
    }
  }

  // Depth-first exact cover. Always resolves the lowest undecided cell, either
  // with an unused piece over it or by making it a fish hole, so every layout
  // is reached once. The coral are pieces; the fish are pieces too, ones that
  // leave holes: `big` of them need two touching squares, the rest one each.
  // rule: 'strict' (holes may not share an edge or a corner) or 'loose' (edges
  // only). mode: 'count' or 'first'. state: coral pieces already placed, as
  // [{piece, cells:[[r,c],...]}].
  function search(reef, shapes, opts) {
    opts = opts || {};
    const rule = opts.rule || 'strict';
    const mode = opts.mode || 'count';
    const cap = opts.cap == null ? Infinity : opts.cap;
    const budget = opts.budgetMs == null ? Infinity : opts.budgetMs;
    const nb = rule === 'strict' ? reef.nb8 : reef.nb4;
    const n = reef.n;
    const big = opts.big || 0;
    const oris = shapes.map(orientations);
    const areas = shapes.map((s) => s.length);
    const isHole = shapes.map(() => false);
    const kindOf = shapes.map((_, i) => 'coral' + i);
    let holeSquares = n - areas.reduce((a, b) => a + b, 0);
    if (opts.fish != null) holeSquares = opts.fish;
    if (holeSquares < 0 || 2 * big > holeSquares) throw new Error('pieces and fish do not fill the reef');
    for (let i = 0; i < holeSquares - 2 * big; i++) {
      oris.push([[[0, 0]]]);
      areas.push(1);
      isHole.push(true);
      kindOf.push('single');
    }
    for (let i = 0; i < big; i++) {
      oris.push(orientations([[0, 0], [1, 0]]));
      areas.push(2);
      isHole.push(true);
      kindOf.push('big');
    }
    const np = oris.length;
    const occ = new Int8Array(n).fill(-1); // -1 empty, -2 fish hole, >=0 coral piece id
    const used = new Uint8Array(np);
    if (opts.state) {
      for (const pl of opts.state) {
        used[pl.piece] = 1;
        for (const [r, c] of pl.cells) {
          const i = reef.at(r, c);
          if (i < 0 || occ[i] >= 0) throw new Error('invalid starting state');
          occ[i] = pl.piece;
        }
      }
    }
    const stamp = new Int32Array(n);
    const queue = new Int32Array(n);
    let stampId = 0;
    const now =
      typeof performance !== 'undefined' && performance.now
        ? () => performance.now()
        : () => Date.now();
    const deadline = budget === Infinity ? Infinity : now() + budget;
    let count = 0;
    let nodes = 0;
    let stopped = false;
    let solution = null;
    const trail = [];

    // A region no remaining piece can fit in is dead: only a single cell with
    // a one-square fish still to come can be all holes, and touching holes
    // are not allowed.
    function stranded() {
      let smallest = Infinity;
      let hasSingle = false;
      let hasBig = false;
      for (let p = 0; p < np; p++) {
        if (used[p]) continue;
        if (!isHole[p]) {
          if (areas[p] < smallest) smallest = areas[p];
        } else if (kindOf[p] === 'single') hasSingle = true;
        else hasBig = true;
      }
      stampId++;
      for (let s = 0; s < n; s++) {
        if (occ[s] !== -1 || stamp[s] === stampId) continue;
        let head = 0;
        let tail = 0;
        let size = 0;
        queue[tail++] = s;
        stamp[s] = stampId;
        while (head < tail) {
          const i = queue[head++];
          size++;
          const nbrs = reef.nb4[i];
          for (let k = 0; k < nbrs.length; k++) {
            const j = nbrs[k];
            if (occ[j] === -1 && stamp[j] !== stampId) {
              stamp[j] = stampId;
              queue[tail++] = j;
            }
          }
        }
        if (size < smallest) {
          // no coral piece fits in this pocket, so it must be all holes, and
          // holes may not touch: one single fish, or one big fish in a pair
          if (!((size === 1 && hasSingle) || (size === 2 && hasBig))) return true;
        }
      }
      return false;
    }

    // A new hole may not touch an existing one (the later one of a touching
    // pair always sees the first, so checking earlier holes is complete).
    function touchesHole(cells) {
      for (const i of cells) for (const j of nb[i]) if (occ[j] === -2) return true;
      return false;
    }

    function rec() {
      nodes++;
      if ((nodes & 2047) === 0 && now() > deadline) {
        stopped = true;
        return;
      }
      if (count >= cap) {
        stopped = true;
        return;
      }
      let low = -1;
      for (let i = 0; i < n; i++) {
        if (occ[i] === -1) {
          low = i;
          break;
        }
      }
      if (low < 0) {
        count++;
        if (mode === 'first') {
          solution = trail.map((e) => [e[0], e[1].slice()]);
          stopped = true;
        }
        return;
      }
      if (stranded()) return;
      const lr = reef.cells[low][0];
      const lc = reef.cells[low][1];
      for (let p = 0; p < np; p++) {
        if (used[p]) continue;
        // identical fish go in order (the lowest hole first), so a layout is
        // never counted once per fish
        if (isHole[p] && p > 0 && isHole[p - 1] && kindOf[p] === kindOf[p - 1] && !used[p - 1]) continue;
        for (const o of oris[p]) {
          for (let k = 0; k < o.length; k++) {
            const r0 = lr - o[k][0];
            const c0 = lc - o[k][1];
            let fits = true;
            const cells = new Array(o.length);
            for (let m = 0; m < o.length; m++) {
              const idx = reef.at(r0 + o[m][0], c0 + o[m][1]);
              if (idx < 0 || occ[idx] !== -1) {
                fits = false;
                break;
              }
              cells[m] = idx;
            }
            if (!fits) continue;
            if (isHole[p] && touchesHole(cells)) continue;
            for (let m = 0; m < cells.length; m++) occ[cells[m]] = isHole[p] ? -2 : p;
            used[p] = 1;
            trail.push(isHole[p] ? [-1 - p, cells] : [p, cells]);
            rec();
            trail.pop();
            used[p] = 0;
            for (let m = 0; m < cells.length; m++) occ[cells[m]] = -1;
            if (stopped) return;
          }
        }
      }
    }
    rec();
    return {
      count,
      nodes,
      stopped,
      complete: !stopped,
      fishTotal: holeSquares,
      solution:
        solution &&
        solution.map(([tag, cells]) =>
          tag < 0
            ? {
                fish: reef.cells[cells[0]],
                fish_cells: cells.map((i) => reef.cells[i]),
                big: kindOf[-1 - tag] === 'big',
              }
            : { piece: tag, cells: cells.map((i) => reef.cells[i]) }
        ),
    };
  }

  // ---- Seeded dealer -------------------------------------------------------
  function mulberry32(a) {
    return function () {
      a |= 0;
      a = (a + 0x6d2b79f5) | 0;
      let t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  // Grow a blobby reef of n cells inside an nr x nc window, favouring spots
  // that touch more reef so the result stays compact with the odd bay.
  function growReef(rng, n, nr, nc) {
    nr = nr || 7;
    nc = nc || 10;
    const key = (r, c) => r * 64 + c;
    const cells = new Set([key(2 + Math.floor(rng() * (nr - 4)), 2 + Math.floor(rng() * (nc - 4)))]);
    while (cells.size < n) {
      const weight = new Map();
      for (const k of cells) {
        const cr = Math.floor(k / 64);
        const cc = k % 64;
        for (const [dr, dc] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
          const r = cr + dr;
          const c = cc + dc;
          if (r < 0 || c < 0 || r >= nr || c >= nc) continue;
          const kk = key(r, c);
          if (!cells.has(kk)) weight.set(kk, (weight.get(kk) || 0) + 1);
        }
      }
      const bag = [];
      for (const [kk, w] of weight) for (let i = 0; i < w * w; i++) bag.push(kk);
      cells.add(bag[Math.floor(rng() * bag.length)]);
    }
    let r1 = nr;
    let c1 = nc;
    let r2 = 0;
    let c2 = 0;
    for (const k of cells) {
      const r = Math.floor(k / 64);
      const c = k % 64;
      r1 = Math.min(r1, r);
      c1 = Math.min(c1, c);
      r2 = Math.max(r2, r);
      c2 = Math.max(c2, c);
    }
    const rows = [];
    for (let r = r1; r <= r2; r++) {
      let s = '';
      for (let c = c1; c <= c2; c++) s += cells.has(key(r, c)) ? '#' : '.';
      rows.push(s);
    }
    return rows;
  }

  const POOL = ['L', 'N', 'P', 'U', 'V', 'Y', 'Z', 'T', 'W', 'F'];

  function pickPieces(rng) {
    const pool = POOL.slice();
    const names = [];
    const block = rng() < 0.3 ? 1 : 0;
    for (let i = 0; i < 6 - block; i++) names.push(pool.splice(Math.floor(rng() * pool.length), 1)[0]);
    if (block) names.push('B');
    return names;
  }

  // Blue tangs per reef by fish count: one or two at the start, more as fish
  // grow, so the number of separate single holes stays manageable.
  function tangsFor(fish) {
    if (fish < 2) return 0;
    if (fish >= 7) return 3;
    if (fish >= 5) return 2;
    return 1;
  }

  function difficulty(ways, exact) {
    if (!exact || ways >= 3000) return 'roomy';
    return ways >= 300 ? 'snug' : 'tight';
  }

  // A deal is fully determined by its number and fish count. Unsolvable reefs
  // are rerolled (one-fish reefs often are), so every served deal can be won.
  function makeDeal(dealNo, fish, opts) {
    opts = opts || {};
    const rule = opts.rule || 'strict';
    const seed =
      (Math.imul(dealNo >>> 0, 2654435761) ^ Math.imul(fish + 7, 40503) ^ (opts.salt || 0)) >>> 0;
    const rng = mulberry32(seed);
    const maxTries = opts.maxTries || 80;
    const cap = opts.cap || 3000;
    const big = opts.big != null ? opts.big : tangsFor(fish);
    for (let t = 0; t < maxTries; t++) {
      const pieces = pickPieces(rng);
      const area = pieces.reduce((a, nm) => a + SHAPES[nm].length, 0);
      const rows = growReef(rng, area + fish + big);
      const reef = new Reef(rows);
      const shapes = pieces.map((nm) => SHAPES[nm]);
      const probe = search(reef, shapes, { rule, mode: 'first', budgetMs: opts.probeMs || 500, big });
      if (!probe.solution) continue;
      const cnt = search(reef, shapes, { rule, mode: 'count', cap, budgetMs: opts.countMs || 500, big });
      return {
        dealNo,
        fish,
        big,
        rule,
        rows,
        pieces,
        ways: cnt.count,
        exact: !cnt.stopped,
        tries: t + 1,
        label: difficulty(cnt.count, !cnt.stopped),
      };
    }
    return null;
  }

  return { SHAPES, norm, rotateCW, flipH, orientations, Reef, search, mulberry32, growReef, makeDeal, difficulty, tangsFor };
});
