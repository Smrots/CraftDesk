# CraftDesk
A Lua desktop for CC: Tweaked Advanced Computers. Repository release: CraftDesk 0.4.0 and Repository 1.0.1.

## Install on an existing CraftDesk computer
In CraftOS (exit CraftDesk first), run:

```
wget https://raw.githubusercontent.com/Smrots/CraftDesk/main/craftdesk-repo.lua craftdesk-repo.lua
craftdesk-repo
```

Select CraftDesk, press I twice to confirm, then Q. Run `craftdesk` to launch the upgraded desktop. Packages > Online opens the repository. Existing `/craftdesk-apps`, `/craftdesk-data`, `/startup.lua` and `/catclock.lua` are preserved during the core upgrade. Install Cat Clock separately only if needed. Core and Cat Clock go in the root; other packages go in `/craftdesk-apps`.

R refreshes, I installs or replaces selected package, U updates installed catalogue packages only, B restores the previous copy, and Q exits. I/U/B require confirmation. Different means installed content differs from the catalogue (not necessarily older). U may replace local modifications; use individual installs if unsure. Restart running programs after updating. No unattended updates or automatic remote execution.

Each download is checked against catalogue byte size and Adler-32 and compiled without execution before installation. Adler-32 detects accidental corruption, not malicious modifications. Trust is based on HTTPS and control of this public GitHub repository. Never put GitHub credentials or private data here. The manager saves one previous file at `<filename>.cd-bak`. In the event of a crash during replacement, restore a missing file from that backup with CraftOS `copy`, e.g. `copy /craftdesk.lua.cd-bak /craftdesk.lua`. Backups and staged files are not app icons. If the repo is unavailable, use the local installer or original backups. No server tokens are needed for a public repository.

## Package compatibility

Most CraftDesk applications are designed for compatible CC:Tweaked installations, but some need particular peripherals, server permissions or external services.

### CatDairy 1.1.0 — mod-specific automation

- **Tested modpack:** FTB Evolution 2 (live multiplayer server).
- **Required mods:** CC:Tweaked and Pantry for Blockheads.
- **Required equipment:** Advanced Turtle, Artisan Press from Pantry for Blockheads, one cow, one reusable empty bucket and an inventory barrel. A Sophisticated Storage barrel was used in the tested setup.
- **Layout:** On first launch, face the turtle toward the press; the cow must be to its left and the barrel directly opposite the press.
- **Compatibility:** CatDairy expects the cheese item `pantryforblockheads:cheese` and a press that supports inventory listing, milk insertion and output extraction through CC:Tweaked. Other modpacks with compatible versions of these mods may work but have not been verified. It is not a standalone CC:Tweaked-only application.

No movement fuel is required. To start on boot, run CatDairy from the turtle's `startup.lua` using its actual installed path (the repository installer uses `/craftdesk-apps/catdairy.lua`).

## Publishing updates
Maintain the existing paths and update `repository.json` for every change. `python3 generate_catalogue.py` recalculates byte counts and checksums; edit version and description manually first. Commit the source and catalogue together. Do not commit personal saves or settings.

The original core and installer were validated using Lua 5.4 syntax checks and a simulated installer filesystem/HTTP source. CC:Tweaked's runtime differs from standard Lua; live compatibility depends on the package and installation. CatDairy and CatMusic 0.1.1 have been reported working in-game on FTB Evolution 2.

## December refinements
- Waypoints: edit, search, optional GPS (requires working CC GPS hosts), and recoverable saves; the dimension is still entered manually.
- StockWatch: T toggles combined/per-device view, F filters item IDs, L labels a peripheral, M sets a low-stock threshold, +/- adjusts refresh seconds. Settings persist locally. Totals count each visible inventory; overlapping storage interfaces can double-count.
- PowerWatch: successive stored-energy samples show estimated net FE/s and time to full/empty, assuming a constant rate.
- Projects: G switches or creates a named project group; existing tasks migrate to General, E edits a task.
- CatMusic: saves session queue, current track, volume and repeat mode locally. L on Queue saves the current track and queued tracks as a named playlist (blank name uses an in-game timestamp) in Saved; [ and ] reorder queued tracks. Playback resumes from the beginning, not a saved timestamp. Requires a speaker, HTTP and the existing third-party conversion endpoint (no user-hosted companion required). The external service may become unavailable.
- CatDairy: optional timeout argument in seconds (default 120); reports a stalled press without submitting extra milk or abandoning a potentially processing batch.
- Repository: Recover means a previous copy exists but the installed file is missing. Use B to restore; refresh after manual file edits.

## New standalone packages
- CatControl: six local redstone sides, live input/output levels, named controls, explicit output changes, one-second pulses that restore the previous level on normal exit. Latched outputs stay set after exit; abrupt shutdown cannot guarantee pulse restoration.
- CatCraft: one editable material checklist with exact item IDs and inventory scan comparison. It assumes stack sizes of 64 for estimates; overlapping inventory views may double-count. No crafting or item movement.
- CatPaint: 16x12 local pixel art with all 16 colours, eraser, flood fill, undo, and NFP import/export in /craftdesk-data. Minimum 22x18 display.
- CatLink: direct text messages and peer discovery over an attached CC:Tweaked modem. Broadcast or targeted computer IDs; messages are unencrypted, unauthenticated and delivery is unconfirmed. No external service. Both peers need to run CatLink; range and chunk loading apply.
- CatInvaders: keyboard-operated retro shooter with waves, destructible shields, lives, local high score and buffered rows. Minimum 30x18 display. A change to valid playfield dimensions restarts the game.

All five new packages require only CC:Tweaked and an appropriate colour terminal; CatLink needs a modem and CatCraft needs accessible inventory peripherals for stock scanning. No additional mods or external services are required.

Run `python3 verify_catalogue.py` with Lua 5.4 installed to check the package catalogue and Lua syntax before publishing. This is not a substitute for CC:Tweaked runtime tests.

CatLink 1.0.1 opens in offline mode if no modem is available. Attach a modem or press R to retry discovery. Network errors are displayed without exiting the application.

## CraftDesk Storage 1.0.0

A read-only inventory server and graphical wireless client. Install **CraftDesk Storage** on both computers via the repository; launch Storage from the desktop or run `/craftdesk-apps/storage`. Pair devices with unique random keys, then run the server and client from the setup menu. Existing development pairings are retained. Basic operation requires CC:Tweaked-compatible inventories and modems; optional essence recipes target Mystical Agriculture in FTB Evolution 2. Sophisticated Storage stack upgrades were tested in-game. The custom encryption protocol is experimental and unaudited; no external runtime service is required.

See the [Storage installation guide, security limitations and changelog](storage/README.md). For maintainer changes to Storage, run `python3 storage/build_package.py` before regenerating the catalogue.
