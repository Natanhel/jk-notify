# jk-notify — High-Level Design

A compact, always-on macOS app that watches Jenkins jobs through the **`jk`** CLI and
notifies you the moment a job finishes — with a *"Ting!"*, a floating status window, and a
live view of the running step.

> Status: design draft. Built TDD. UI styling to be produced via Claude design.
> Last grounded against `jk version 0.0.15`.

---

## 1. Goal & Requirements

| # | Requirement | What it means concretely |
|---|-------------|--------------------------|
| R1 | **Always On (over windows)** | A small status window that can be pinned to float above every other app's windows; the app stays resident in the menu bar and keeps polling even when the window is closed. |
| R2 | **Listen to a Jenkins job** | Pick a job (and optionally a specific build) and track its live status. |
| R3 | **Notify when done** | When a watched run transitions from *running → finished*, fire a notification. |
| R4 | **"Ting!"** | Play a sound on completion (distinct sound for success vs. failure, optional). |
| R5 | **Multiple jobs** | Watch many jobs at once, across multiple Jenkins clusters, concurrently. |
| R6 | **View the step** | See what the run is currently doing (progress % + ETA + tail of console log). |
| R7 | **Use `jk` for everything** | All Jenkins access — auth, cluster registration (contexts), job/run queries — goes through the `jk` CLI. The app stores **no credentials** and talks to **no** Jenkins HTTP API directly. |
| NF1 | **Compact & correct** | Minimal code, one language, no heavyweight runtime; a pure testable core. |
| NF2 | **TDD** | Core logic (parsing, watch state machine, notification triggering) is unit-tested before/alongside implementation. |

---

## 2. Why delegate to `jk` (the central design decision)

`jk` already solves the hard parts — authentication, TLS/CA/proxy options, and **context
(cluster) registration** — and persists them. The app is a *thin GUI over `jk`*:

```
jk context ls          → list registered Jenkins clusters (* = active)
jk auth status         → who am I / which cluster
jk auth login <url> …  → register a new cluster (token-based)
jk job ls [folder]     → browse jobs (returns name,url,color)
jk search --job-glob   → discover jobs by pattern across folders
jk run ls <job>        → recent runs of a job (latest build number, status, result)
jk run view <job> <n>  → full detail of one run (status, result, duration, ETA)
jk log <job> <n>       → console log (tail → "current step")
```

Consequences:
- **No secret handling in the app.** Big correctness + security win.
- Adding a cluster = the app invokes `jk auth login` (or tells the user to). "Registration of
  Jenkins cluster" is satisfied for free.
- The app is portable to any Jenkins `jk` supports.

---

## 3. The `jk` data contract (captured from live output)

All commands are run with `--json` and decoded with `Codable`. Real shapes:

**`jk job ls --json`** (browse jobs / folders)
```json
[{"name":"MyTest","url":"https://…/job/MyTest/","color":"blue"}]
```
`color`: `"blue"`=last build OK, `"red"`=failed, `"…_anime"`=building, `""`=folder/no builds.

**`jk run ls <job> --limit 1 --json`** (find the latest build number & status)
```json
{"schemaVersion":"1.0","items":[{
  "id":"MyTest/183","number":183,"status":"completed","result":"SUCCESS",
  "durationMs":86537,"startTime":"2024-10-28T10:46:22Z",
  "branch":"…/master","commit":"9d0b423…","url":"https://…/183/","queueId":42}]}
```

**`jk run view <job> <n> --json`** (the per-watch poll)
```json
{"id":"MyTest/183","number":183,"jobPath":"MyTest","url":"https://…/183/",
 "status":"completed","result":"SUCCESS",
 "startTime":"2024-10-28T10:46:22Z","durationMs":86537,"estimatedDurationMs":86537,
 "scm":{"branch":"…/master","commit":"9d0b423…","repo":"https://…/repo.git"},
 "causes":[{"type":"user","userName":"Danny Pivnik","description":"Started by user …"}],
 "queue":{"id":42},"displayName":"MyTest #183"}
```

**Completion signal.** A run is *finished* when `status == "completed"` (equivalently, `result`
is populated). While running, `result` is absent/empty and `durationMs` < `estimatedDurationMs`.

**Exit codes** (used for error mapping; with `--exit-status` they also encode the result):
`0 SUCCESS · 1 general · 2 validation · 3 not-found · 4 auth · 5 perm · 6 connectivity ·
7 timeout · 8 unsupported` and result codes `10 UNSTABLE · 11 FAILURE · 12 ABORTED ·
13 NOT_BUILT · 14 RUNNING`.

---

## 4. Architecture

```
┌──────────────────────────────────────────────────────────────────┐
│  SwiftUI (thin view layer)                                         │
│  ┌────────────────┐   ┌──────────────────────────────────────┐    │
│  │ MenuBarExtra   │   │ Floating Status Window ("Always On")  │    │
│  │ • Always-On    │   │ • watched jobs list (live status)     │    │
│  │   toggle       │   │ • per-job step view (progress+log)    │    │
│  │ • aggregate ●  │   │ • add-watch (search/pick job+cluster) │    │
│  └────────────────┘   └──────────────────────────────────────┘    │
└───────────────▲───────────────────────────▲───────────────────────┘
                │ observes (@Published / AsyncStream)
┌───────────────┴───────────────────────────┴───────────────────────┐
│  CORE  (pure Swift, no UI — the TDD surface)                       │
│                                                                    │
│  WatchEngine        — set of Watches; polls each on an interval;   │
│                       detects running→finished; emits events;      │
│                       per-watch backoff on errors.                 │
│  Notifier           — on FinishedEvent: play sound + post          │
│                       notification + flash window.                 │
│  WatchStore         — persists the watch list (Application Support)│
│  Models             — Context, Job, Run, RunStatus, BuildResult    │
│                                                                    │
│        ┌─────────────────────────────────────────────┐            │
│        │ JKClient (protocol)                          │            │
│        │  contexts() · authStatus() · search() ·      │            │
│        │  listRuns(job) · viewRun(job,n) · logTail()  │            │
│        └───────────────▲─────────────────▲────────────┘            │
└────────────────────────┼─────────────────┼────────────────────────┘
              real impl   │                 │  test impl
        ┌─────────────────┴───┐    ┌────────┴───────────────────┐
        │ JKProcessClient     │    │ FakeJKClient (fixtures /    │
        │ spawns `jk … --json`│    │ scripted sequences)         │
        └─────────┬───────────┘    └─────────────────────────────┘
                  │ Process / argv
            ┌─────▼─────┐
            │  jk CLI   │  (owns auth + contexts + Jenkins access)
            └───────────┘
```

### Components

- **`JKClient` (protocol).** The seam that makes the core testable. Methods are `async` and
  return decoded models or throw a typed `JKError` (mapped from exit codes). `JKProcessClient`
  is the only piece that touches `Process`/argv; `FakeJKClient` returns fixtures for tests.
- **`WatchEngine`.** Owns `[Watch]`. Each tick, for each watch it (a) resolves the latest build
  via `run ls --limit 1` if the watch tracks "latest", then (b) calls `run view <job> <n>`.
  It diffs the previous `RunStatus` against the new one; on `running → finished` it emits a
  `FinishedEvent(watch, result)`. Pure, deterministic, fully unit-tested.
- **`Notifier`.** Subscribes to `FinishedEvent`. Plays the *"Ting"* (`NSSound`; success/fail
  variants), posts a `UNUserNotificationCenter` banner (best-effort), and signals the window to
  surface/flash. Sound choice and "which results notify" are settings.
- **`WatchStore`.** Persists the watch list as JSON in `~/Library/Application Support/jk-notify/`.
  Clusters are **not** persisted — they're read live from `jk context ls`.
- **UI (SwiftUI).** `MenuBarExtra` hosts the Always-On toggle and an aggregate status dot;
  the floating window lists watches and renders the step view. Logic-light by design.

---

## 5. Watch engine — the state machine (primary TDD target)

```
        add watch
           │
           ▼
   ┌───────────────┐  poll ok, result empty   ┌───────────────┐
   │   PENDING     │ ───────────────────────▶ │    RUNNING    │
   │ (resolving #) │                          │  (track step) │
   └───────┬───────┘                          └───────┬───────┘
           │ poll error                               │ poll: result present
           ▼                                          ▼
   ┌───────────────┐  backoff, retry          ┌───────────────┐
   │    ERROR      │ ◀──────────────────────  │   FINISHED    │──▶ emit FinishedEvent (once)
   │ (show, retry) │                          │ SUCCESS/FAIL… │    play Ting + notify
   └───────────────┘                          └───────────────┘
```

Invariants the tests pin down:
- **Fire exactly once** per completion (no duplicate Tings across ticks).
- **Edge-triggered**: only `running → finished` emits; a watch *added onto an already-finished*
  build does **not** notify (it's shown as historical), unless explicitly "re-armed".
- **Result mapping**: `SUCCESS → ok`, `FAILURE/UNSTABLE/ABORTED/NOT_BUILT → not-ok`, distinct
  sounds/icons.
- **Backoff**: connectivity/auth errors (exit 6/4) don't spin; interval grows then recovers.
- **Concurrency**: N watches poll independently; one slow/failing watch never blocks others.
- **"Latest" tracking**: when a *new* build number appears for a "latest" watch, it re-arms.

---

## 6. "View the step" (R6)

`jk run view --json` has **no** pipeline-stage list, so v1 derives a useful step view from data
we *do* have, kept compact:

1. **Progress + ETA** from `durationMs` vs `estimatedDurationMs` → a progress bar and
   "~2m left". (When over estimate, show "running long".)
2. **Live log tail** via `jk log <job> <n>` (last ~20 lines, polled) — the tail line is almost
   always the current step/stage. Tap to open full log.
3. **Open in Jenkins** deep-link using the run `url`.

*Future enhancement:* true stage breakdown via Jenkins `wfapi`/Blue Ocean if `jk` later exposes
stages, or a direct read behind the `JKClient` seam.

---

## 7. "Always On" behavior (R1)

- **Float over all apps**: the status window's `NSWindow.level` is raised to `.floating` (and
  joins all Spaces) when Always-On is enabled; normal level when off.
- **Menu-bar resident**: app runs as an agent (`LSUIElement`) so it lives in the menu bar with
  no Dock icon; the `MenuBarExtra` icon shows an aggregate dot (spinner if any running, ✓/✗
  counts) and hosts the Always-On toggle, quick watch list, and Quit.
- **Launch at login** (optional) via `SMAppService`.
- Polling continues while the window is closed — closing the window ≠ stop watching.

---

## 8. Technology stack

**Decided: native SwiftUI app, built with Swift Package Manager.** Best fit for every
requirement — `NSWindow.level` (always-on-top), `MenuBarExtra` (menu bar), `NSSound` (Ting),
`UNUserNotificationCenter` (notifications) are all first-class and need no third-party runtime.
A pure-Swift core gives fast `swift test` TDD. One language, smallest footprint = "compact."

*Environment note:* the machine has the Swift 6.1 toolchain (Command Line Tools) but **not full
Xcode**. We therefore build the `.app` bundle with SPM + a small bundling step (hand-authored
`Info.plist` for `LSUIElement`/usage strings), runnable from the terminal. Caveat: Notification
Center delivery is reliable only for a code-signed bundle; until signing is set up, the
*primary* notify path is the floating window + `NSSound` (both work unsigned), with Notification
Center as a best-effort bonus.

**Alternative considered — Tauri (Rust core + system WebView):** lets a Claude-designed
HTML/CSS UI render directly, also supports tray + always-on-top + notifications. Rejected
because it adds a Rust+JS toolchain and a webview for what is natively trivial, working against
"compact."

---

## 9. TDD plan (NF2)

Test-first, against the `JKClient` seam with captured-JSON fixtures (e.g. `MyTest/183` above):

| Suite | Asserts |
|-------|---------|
| `ModelDecodingTests` | `run ls` / `run view` / `job ls` fixtures decode; missing `result` ⇒ running. |
| `JKErrorMappingTests` | exit 4→auth, 6→connectivity, 3→notFound, etc. |
| `WatchEngineTests` | running→finished fires once; already-finished add is silent; latest re-arm; backoff on error; N concurrent watches isolated. |
| `NotifierTests` | success vs. failure → correct sound id & notify decision; respects "mute" / "only failures" settings. |
| `WatchStoreTests` | round-trip persistence; corrupt file tolerated. |

UI is kept thin enough that it needs little testing; a couple of view-model smoke tests only.
`FakeJKClient` drives scripted poll sequences so timing/transitions are deterministic.

---

## 10. Milestones

1. **M0 — Skeleton + CI of tests.** SPM package, `JKClient` protocol, models, fixtures, red→green `ModelDecodingTests`.
2. **M1 — Watch engine.** `WatchEngine` + `WatchStore`, full `WatchEngineTests`. CLI/headless harness to prove it (print "DONE: MyTest #183 SUCCESS").
3. **M2 — Notifier.** Ting + Notification Center, wired to engine.
4. **M3 — UI shell.** MenuBarExtra, floating Always-On window, watch list, add-watch (via `jk search`/`context ls`). *(UI layout produced with Claude design + UI/UX review.)*
5. **M4 — Step view.** Progress/ETA + log tail.
6. **M5 — Polish.** Launch-at-login, settings, sounds per result, app bundling/signing.

---

## 11. Open questions

1. ~~Stack confirmation~~ — **Decided: native SwiftUI + SPM.**
2. **Notifications without code-signing** — accept window+sound as primary now, add signed Notification Center later? (assumed yes)
3. **Add-cluster UX** — invoke `jk auth login` from the app (needs a token prompt) vs. just surface `jk context ls` and ask the user to register via CLI? (v1 assumes: list contexts from `jk`, link out to CLI for new logins)
4. **Default poll interval** — 5s proposed; per-watch override?
