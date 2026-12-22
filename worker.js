// worker.js: deals reefs and runs the solver off the main thread so the page
// never stalls. Same rules as the Android app, so the same reef number and
// fish count deal the same reef on both.
importScripts('solver.js');

self.onmessage = (e) => {
  const { id, cmd } = e.data;
  try {
    if (cmd === 'deal') {
      // one blue tang on reefs of three or four fish, two on five or six,
      // three from seven on (solver.js tangsFor)
      const deal = self.ReefSolver.makeDeal(e.data.dealNo, e.data.fish, { rule: e.data.rule });
      self.postMessage({ id, deal });
    } else if (cmd === 'solve') {
      const S = self.ReefSolver;
      const reef = new S.Reef(e.data.rows);
      const shapes = e.data.pieces.map((n) => S.SHAPES[n]);
      const res = S.search(reef, shapes, {
        mode: 'first',
        state: e.data.state || [],
        rule: e.data.rule || 'strict',
        big: e.data.big || 0, // tangs still to house, so a finish is judged with them
        budgetMs: e.data.budgetMs || 2000,
      });
      // result: true (a finish exists), false (stuck), 'unknown' (out of time).
      // move is the first step for Hint; solution holds every step for Cheat.
      const result = res.solution ? true : res.stopped ? 'unknown' : false;
      self.postMessage({ id, result, move: res.solution ? res.solution[0] : null, solution: res.solution || null });
    }
  } catch (err) {
    self.postMessage({ id, error: String((err && err.stack) || err) });
  }
};
