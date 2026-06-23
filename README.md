# jk-notify

A compact macOS **menu-bar app that watches Jenkins jobs and *tings* the moment they finish** — built on top of the [`jk`](https://github.com/avivsinai/jenkins-cli) CLI, so it uses your existing Jenkins auth and contexts and stores no credentials of its own.

A quiet instrument panel: silent and out of the way until a build finishes, then it tells you — by shape and sound — whether you can relax or need to look.

### ⬇ [Download the latest build (jk-notify.dmg)](https://git.taboolasyndication.com/projects/SREDEV/repos/jk-notifier/raw/dist/jk-notify.dmg?at=refs/heads/main)

A prebuilt, drag-to-Applications disk image lives in the repo at [`dist/jk-notify.dmg`](dist/jk-notify.dmg). It's unsigned, so on first launch **right-click → Open** (see [Install](#install)).

---

## Preview

![The always-on panel: api-tests finishes and tings while deploy-web runs](media/panel.gif)

The always-on panel, pinned above your other windows — live status, build number, and timing. 
Watch `api-tests` go from running → **Passed** with the *"Ting"* the instant it finishes, while `deploy-web` spins and `release-cut` waits in the queue.

![Searching a cluster's jobs](media/search.png) &nbsp; ![Settings — opacity, opaque-on-hover, sound](media/settings.png)

Search is instant (each cluster is indexed once and cached). Settings cover opacity, opaque-on-hover, refresh rate, and the completion sound.

---

## Features

- **Always-On floating panel** — pin a small window above every other app; lives in the menu bar.
- **Watch many jobs across clusters** — live status, build number, and which cluster each is on.
- **"Ting!" on finish** — a sound (selectable system sound) + a Notification Center banner + the panel surfaces. Distinct tone for failures.
- **Live progress for running jobs** — spinning indicator, `elapsed / ~estimate`, a % progress bar, and the estimated time remaining.
- **Click to drill in** — expand a row to see the tail of the console log; open the run in Jenkins.
- **Fast, accurate job search** — type to find a job across the whole cluster (folders included). The cluster's job tree is crawled once, **persisted to disk**, and filtered in memory — instant.
- **"Ran by me" filter** — show only jobs whose latest run you triggered.
- **Settings** — window opacity (with optional *fully opaque while hovering*), refresh interval, sound on/off + which sound, "only notify on failures", float-on-launch.
- **Shape-first, color-blind-safe status** — check / octagon / triangle / bolt, not color alone.

---

## Requirements

- **macOS 14 (Sonoma) or newer.**
- The **`jk` CLI** installed and on `PATH`:
  ```
  brew install avivsinai/tap/jk
  ```
- At least one Jenkins context authenticated:
  ```
  jk auth login https://your-jenkins.example.com --username you --token <API_TOKEN>
  ```
  jk-notify reads your contexts from `jk` — it never stores credentials.

---

## Install

1. Download and open **[`jk-notify.dmg`](dist/jk-notify.dmg)** (or build it yourself with `./build.sh dmg`).
2. Drag **jk-notify** into **Applications**.
3. Launch it. Because the app isn't code-signed/notarized, macOS Gatekeeper will warn on first launch — **right-click the app → Open** (once), or run:
   ```
   xattr -dr com.apple.quarantine /Applications/jk-notify.app
   ```

It runs as a menu-bar item (no Dock icon). Click the menu-bar icon for the dropdown, or use the floating panel.

---

## Usage

- **Menu-bar icon** — a solid bell with a small status dot: **red** = a job failed · **amber** = can't reach Jenkins · **blue** = a job is running · **green** = all good · no dot = nothing watched. One failing job tints the dot, never the whole icon.
- **Add a job**: panel `＋` or menu **Add job… (⌘N)** → pick a cluster, type to search, pick a job.
- **Always On**: the pin button (or the menu toggle) floats the panel above all apps.
- **Expand a row** to see the console-log tail and an "Open in Jenkins" link.
- **Remove a job**: the `×` on its row (or right-click → Stop watching).
- **Settings**: menu **Settings… (⌘,)**.

State is remembered between launches (watched jobs, last-known statuses, and the job index), so the app shows your jobs **instantly** on startup and refreshes in the background.

---

## Building from source

```
./build.sh test    # run the unit tests
./build.sh app     # compile + bundle build/jk-notify.app
./build.sh run     # build + launch
./build.sh dmg     # build + package build/jk-notify.dmg
```

> **Note:** `build.sh` drives `swiftc` directly (and works around a stale-`module.modulemap` bug in some Command Line Tools installs). A valid `Package.swift` is included for when SwiftPM/Xcode is healthy; the unit tests run via a small built-in harness (`./build.sh test`) since the XCTest bundle runner needs Xcode.

The data path is grounded in real `jk --json` output; design lives in `DESIGN.md`.

---

## How it works

- **`JKNotifyCore`** (pure, unit-tested): models decoded from `jk` JSON, the `JKClient` seam, the running→finished `WatchEngine` state machine, job search/crawl/index, and persistence (watches, snapshots, job index, settings).
- **`JKNotifyApp`** (the shell): `JKProcessClient` shells out to `jk … --json`; an `@MainActor` poll loop (concurrent); a floating `NSPanel` + menu-bar `NSStatusItem`; SwiftUI views with a custom icon set.

All Jenkins access is delegated to `jk` — the app speaks no Jenkins HTTP itself and stores no credentials.
