# Coral Reef

A small puzzle game in the spirit of the wooden "a puzzle a day" calendar
puzzle. Cover a reef with coral pieces so that the squares left uncovered are
exactly the holes its fish need.

Play it at <https://coral-reef.gramarye-os.app>, or get the Android app from the
[releases](https://github.com/gramarye-apps/coral-reef/releases).

It comes in two versions that play by the same rules and deal the same reefs:

- a **web page**: plain HTML, CSS and JavaScript, with no build step;
- an **Android app** made with Godot 4.8.

<img src="docs/reef-web.png" alt="The web page at the start of reef 1: a reef of squares, three fish searching the strip above it, and coral pieces in the tray below" width="880">

## The puzzle

Each reef is a blobby grid. You get six coral pieces to lay on it. The squares
you leave uncovered become the holes the fish live in:

- **Clownfish** need one square each.
- **Blue tangs** need two touching squares.
- No two holes may touch, not even at a corner, because every fish needs a
  home of its own.

The reef and its pieces are cut so that the holes match the fish exactly. The
pieces can almost always be laid to leave only single holes, with no pair for a
tang: that is not a win. A pocket that cannot be a home shows red: it is too
big for any fish, it touches another hole, or no fish is left to fill it.

The number of fish sets the difficulty. More fish means more to hold in your
head at once. Reefs 1 to 3 have three fish, then four, five, six and seven, and
eight from reef 22 on. A tang counts as one fish: there is one on reefs of three
or four fish, two on reefs of five or six, and three from seven on.

Every reef number with a given fish count is always the same deal, and every
deal can be finished.

## Play it

The web page is static files. Serve the folder over HTTP, because a browser
will not start the solver from a `file://` address, and open it:

```
python3 tools/serve.py 8771
# http://127.0.0.1:8771/
```

`tools/serve.py` is Python's built-in static server with
`Cache-Control: no-cache`, so a browser always picks up an edit. Any static
server works; `python3 -m http.server` may keep showing a copy from before an
edit.

- Drag a piece onto the reef, or tap a piece and then tap a square.
- `R` rotates and `F` flips, also while dragging. Right-click or Backspace
  takes a piece back, `Ctrl+Z` undoes, `Esc` cancels.
- A piece already on the reef also moves by tap.
- A piece dropped where it does not fit waits there in red. The next tap on a
  good square seats it.
- **Hint** shows one move that belongs to a finish. **Cheat** shows the whole
  answer from the current position, as outlines to copy. Neither is announced
  on its own after a move.

<img src="docs/reef-web-cheat.png" alt="The web page with Cheat showing: a dashed outline where every piece goes, and each fish in the hole it will take" width="880">

The fish are animated: the ones without a home search the strip above the
board, and when a hole is sealed a fish swims across and settles in it. When
the reef is finished the pieces turn into coral.

The page needs Web Workers and Pointer Events, and it runs in Chrome 95. On a
slow phone, dealing a reef takes a few seconds.

To put the page online, copy these files to any web server: `index.html`,
`game.js`, `style.css`, `solver.js` and `worker.js`. Nothing else is needed,
and nothing else from this folder should be published.

## Build the Android app

The app is a Godot 4.8 project in `godot/`. Building it needs:

- Godot 4.8 with its Android export templates (4.8.stable) installed.
- JDK 17 or newer and an Android SDK with the packages `cmdline-tools;latest`,
  `platform-tools`, `build-tools;36.1.0` and `platforms;android-36`, with
  their paths and a debug keystore set in Godot's editor settings.

From the repository root:

```
godot --headless --path godot --import
godot --headless --path godot --export-debug "Android" build/coral-reef-debug.apk
```

The result is `godot/build/coral-reef-debug.apk`: a debug build signed with Godot's
debug key, package `com.gramaryeos.coralreef`, for 64-bit ARM phones on Android 7.0 or
newer. Install it with `adb install -r -t godot/build/coral-reef-debug.apk`, or open
it on the phone. A 32-bit phone, or one older than Android 7.0, cannot run it;
the web page works there.

### Releases

GitHub Actions tests every push and builds a test APK, kept as an artifact of
the run. It has its own package name, so it installs beside the released app.

To publish a version, set `version/name` and `version/code` in
`godot/export_presets.cfg` (1.2.3 has the code 10203), commit, and push a tag
of the same version:

```
git tag v1.2.3
git push origin v1.2.3
```

The build signs the APK and attaches it to a GitHub release. To try a signed
APK first, run the Build workflow by hand; it stops short of the release.

The release certificate has this SHA-256 fingerprint:

```
8615cbfede4d6dd9965f9a9e3a2c566328bbfeabe2d6615b812a97a3a5f2dff1
```

The key is in the `release` environment's secrets, `ANDROID_KEYSTORE_BASE64`
and `ANDROID_KEYSTORE_PASSWORD`. A fork needs a key of its own.

The APK contains the Godot engine, which is MIT-licensed as well. Each release
carries Godot's licence texts in `LICENSES.txt`, next to the APK.

### Using the app

- Tap a piece to select it, then tap a square or drag to place it.
- A second quick tap on a piece turns it, and holding a finger still on it for
  half a second flips it. Rotate and Flip are also buttons in the tray's
  bottom-right corner.
- There are no Undo, Reset or Take back buttons. Drag a piece off the reef to
  return it to the tray, and tap ◀ then ▶ to start a reef again.
- Hint and Cheat are at the top right.

<img src="docs/reef-phone.png" alt="The Android app at the start of reef 1" width="250"> <img src="docs/reef-phone-won.png" alt="The Android app with reef 22 finished: the pieces have turned into coral and every fish is home" width="250">

## How it works

`solver.js` is an exact-cover search. The coral are pieces, and the fish are
pieces too: ones that leave holes. `big` of them cover two touching squares and
the rest one each, and two hole pieces may never touch. The same file runs in
the page, in a Web Worker and in Node. `godot/solver.gd` is the same search in
GDScript.

The dealer is seeded. A reef number and a fish count give the same reef and
pieces every time, on the page and in the app. It grows a blobby reef, checks
that it can be finished, and tries again until it can.

The app does not deal on the phone. `godot/deals.json` holds 2,400 deals ready
made (300 reefs with 1 to 8 fish each), built from the same dealer, and the
on-device solver only answers Hint and Cheat.

## Development

| Path | What it is |
|---|---|
| `index.html`, `game.js`, `style.css` | The web page |
| `solver.js` | Exact-cover solver and seeded dealer |
| `worker.js` | Runs the solver and dealer off the page's main thread |
| `godot/` | The Android app (Godot 4.8 project) |
| `godot/deals.json` | The app's deal pack |
| `godot/tests/` | Headless tests for the app, and tools for driving it on a phone |
| `tools/` | `make-deals.mjs`, `serve.py`, `escheck.cjs` |
| `test/` | Solver and browser tests for the web page |
| `docs/NOTES.md` | Design and layout notes, and how to test on a phone |

### Tests

```
npm install
npm test
```

`npm test` needs Node.js 18 or newer and Google Chrome. It runs
`test/solver.test.mjs`, which checks layout counts against reference numbers,
and then `test/ui.test.mjs`, which drives the page in headless Chrome:
dragging, tapping, the fish, Hint, Cheat and wins. The browser test looks for
Chrome at `/usr/bin/google-chrome`; set `CHROME` to use another. It starts
`tools/serve.py` itself if no server answers at `http://127.0.0.1:8771/`.

The app's tests need Godot:

```
godot --headless --path godot --script res://tests/solver_test.gd
godot --headless --path godot --script res://tests/game_test.gd
```

### Regenerating the deal pack

```
node tools/make-deals.mjs 300 all
```

This takes several minutes and rewrites `godot/deals.json`. Do it only when the
dealer in `solver.js` changes; the browser test compares the page's deals with
the pack.

### Conventions

- The page's scripts are plain ES2020, so they keep running in Chrome 95, the
  last Chrome for Android 5. `npm run escheck` checks that.
- The app lays itself out for a canvas 720 pixels wide and as tall as the
  phone's screen allows, with touch targets at least 84 canvas pixels (48 dp).
  `godot/tests/phone_layout.gd` prints where the controls fall on a given
  canvas.

## Licence

MIT. Anyone may use, copy, change and share this software, including for
sale, as long as its copyright notice and this permission notice stay with it.
The full text is in the [LICENSE](LICENSE) file.
