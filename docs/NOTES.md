# Coral Reef: design and layout notes

The background that does not fit in the README: how deals are made, the
numbers the solver is checked against, the layout rules of the app, and the
tools for testing it on a phone.

## Rules of the deal

- A finished reef must house every fish. `reef cells - coral area = fish +
  tangs`, and a tang counts two squares.
- `tangsFor` in `solver.js` fixes the tangs by fish count: none at one fish,
  one at two to four, two at five or six, three from seven on. The rest are
  clownfish, so an eight-fish reef has five separate holes to keep apart.
- A reef number plus its fish count fully determines the deal. The dealer
  grows a blobby reef from a seeded generator (six pieces: pentominoes, or
  five pentominoes and a 2x3 block in 30 percent of the reefs) and tries again
  until the reef can be finished.
- Few fish first, because more fish means more to hold in the head at once:
  reefs 1 to 3 have three fish, then four, five, six and seven, and eight from
  reef 22 on. The fish stepper overrides the schedule for the current reef,
  from three to eight.
- A hole is a home only while a fish of its size still needs one. A sealed
  pocket of one square takes a clownfish and a pair takes a tang, each while
  one is still searching; a pocket with no fish left is as red as one that
  touches another hole or is too big for any fish. Without this rule the
  pieces of almost every reef could be laid to leave single holes only and
  still count as a win.
- Difficulty is the number of valid layouts, counted up to 3,000 or until the
  count runs out of time: the top band is "roomy", then "snug" from 300, and
  "tight" below. Tangs make a reef looser. On eight random reefs per configuration the median layout count was
  312 with three clownfish and 694 once one of them is a tang, and 749 with
  four against 2,798 with a tang. So most reefs of four or more fish read
  "roomy reef · 3000+ ways" on the page and "roomy · 3000+ ways" in the app.

## The solver

`solver.js` and `godot/solver.gd` are the same depth-first exact cover. It
always resolves the lowest undecided cell, either with an unused piece over it
or by making it a hole, so every layout is reached exactly once. A pocket that
no remaining piece can fit in must be all holes, which prunes early.
`opts.big` is the number of tangs; `opts.state` holds pieces already placed.

`test/solver.test.mjs` pins these layouts. They caught an error in the first
prototype, which only anchored pieces on reef cells and so missed placements
on irregular reefs:

| Reef | Pieces | Rule | Layouts |
|---|---|---|---|
| 7x5 | L N P U V Y | corners | 30,528 |
| 7x5 | L N P U V Y | edges | 50,468 |
| 7x5 | L N U V Y Z | corners | 4,332 |
| 39-cell organic reef | L N P U V Y Z | corners | 12,385 |
| 7x5 | L N P U V Y | one big fish and three small, corners | 93,832 |

"Rule" is `strict` (holes may not share an edge or a corner, the game's rule)
or `loose` (edges only).

## The web page

- Everything is static. `worker.js` deals and solves off the main thread; the
  page asks it for one move (Hint) or a whole solution (Cheat).
- The status line, in order of urgency: a win; holes with no fish left
  ("There are more holes than fish"); a shared hole; a red piece; the message
  Hint or Cheat wrote; the count of fish still needing a home.
- A piece dropped on a bad spot waits there in red (`resting`) instead of
  springing back, and the next tap on a good square seats it. Undo snapshots
  the resting pieces too.
- Every fish is a swimmer drawn in a layer of its own over the reef. It
  searches the strip until a sealed pocket of its size calls it, swims there
  on a curved path, hovers, and swims back if the hole reopens. A tang turns
  upright in a vertical pair.
- Cheat draws an outline (`.outline`) for every piece that is not already in a
  place belonging to a finish, and marks each hole the answer leaves
  (`.solHole`) with its fish. It is cleared when the reef changes or is won.
- The scripts are kept to ES2020 for Chrome 95.

## Layout of the app

- Everything is computed for the canvas, 720 wide, which the game root takes
  from `layout_size` so tests can set it to a phone's. One canvas pixel is
  1.5 screen pixels on a 1080-wide panel.
- Buttons are 84 canvas pixels tall (48 dp) with a 30 pixel font.
- Rows are pinned from the top, so the board never moves while pieces come and
  go. The tray, with its Rotate and Flip dock, is pinned to the bottom edge
  on reefs of every size. The status line keeps a two-line height (82) for the
  same reason.
- The tray shows pieces at the board's own scale in fixed square slots, one
  per piece, so turning or placing one moves nothing else. Its bottom-right
  corner stays free for the dock.
- The caption under the reef number changes from reef to reef, so its box is
  pinned to the width of the longest text it can show. Otherwise the buttons
  beside it slide out from under a thumb. The caption says "roomy · 3000+ ways"
  rather than "roomy reef · 3000+ ways" to leave room for the Cheat button.
- The school strip is 104 canvas pixels tall and holds the fish in two offset
  rows, split so that the fuller row has the most room. Each fish owns a lane
  box as long as itself with its tail, so no two fish ever touch; the width a
  row has to spare is its fish's room to swim. A tang is 68 pixels long in the
  strip and 1.72 cells on the reef. The whole school shrinks only where a row
  cannot hold its fish at full size.
- A searching fish's tail wags to and fro by at most a quarter radian, further
  the faster it swims, so it stays within a few pixels of the fish's own
  outline and does not reach the row below.
- On a tall screen the reef and the tray share one unit. On a short one the
  reef gives up two pixels at a time until the tray fits with pieces of at
  least 40; only on a very short canvas (960 tall, a 4:3 tablet) do both
  shrink further. From 960 tall up, the tray and its dock stay on screen on
  every reef checked.
- The package needs a 64-bit ARM processor and Android 7.0: it holds only
  `arm64-v8a` libraries and Godot 4.8 sets `minSdkVersion` 24. A 32-bit phone
  on Android 5.1 refuses it with `INSTALL_FAILED_NO_MATCHING_ABIS`.

## Testing the app on a phone over adb

```
adb install -r -t godot/build/coral-reef-debug.apk
adb shell monkey -p com.gramaryeos.coralreef -c android.intent.category.LAUNCHER 1
```

The tools are in `godot/tests/` and run from the repository root with
`godot --headless --path godot --script res://tests/<name> -- <arguments>`.

- `phone_plan.gd -- <reef> <canvas height> [tangs]` solves a reef and replays
  the solution through the game's own tap and drag logic on a replica laid out
  at the phone's canvas, printing every tap in canvas coordinates. The optional
  tang count forces a solution with that many pairs; `0` lays every piece and
  leaves single holes only, which must not win.
- `phone_plan2.gd` and `plan_replay.gd` do the same for other kinds of plan.
- `phone_layout.gd -- <canvas height> <reef>...` prints where the buttons, the
  strip and the dock fall on each reef.
- `png_stats.gd -- [--region x0,y0,x1,y1] [--blobs] <image.png>...` turns a
  screenshot into colour counts and boxes. `--blobs` counts the fish of a
  region; when fish overlap, divide the tang and orange pixel totals by one
  fish's share instead.
- `screen_text.py` prints the text on an Android screen, in any language, from
  `adb shell uiautomator dump /sdcard/window_dump.xml` piped through
  `adb exec-out cat /sdcard/window_dump.xml`.

What makes a session on a real device reliable:

- Redirect adb's stdin (`</dev/null`) inside loops. adb reads stdin and
  swallows the rest of a plan after the first tap.
- Confirm from the app's own state that a tap landed, not from the number of
  taps sent: `adb shell run-as com.gramaryeos.coralreef cat files/reef.cfg` prints the
  reef the phone is really on.
- Measure button positions on every screen you drive. A caption that grows
  from one screen to the next pushes the button beside it out from under a
  fixed coordinate.
- Wait about eight frames after loading a level before reading a control's
  position. The dock moves until the status text has settled.
- Do not use `adb reverse` on an Android 5.1 phone: it breaks the adb
  connection.
- Read what a package requires with `aapt2 dump badging <apk>` (in the
  Android SDK's build-tools).
