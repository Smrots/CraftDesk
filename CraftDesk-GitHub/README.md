# CraftDesk
A Lua desktop for CC: Tweaked Advanced Computers. Repository release: CraftDesk 0.3.0 and Repository 1.0.0.

## Install on an existing CraftDesk computer
In CraftOS (exit CraftDesk first), run:

```
wget https://raw.githubusercontent.com/Smrots/CraftDesk/main/craftdesk-repo.lua craftdesk-repo.lua
craftdesk-repo
```

Select CraftDesk, press I twice to confirm, then Q. Run `craftdesk` to launch the upgraded desktop. Packages > Online opens the repository. Existing `/craftdesk-apps`, `/craftdesk-data`, `/startup.lua` and `/catclock.lua` are preserved during the core upgrade. Install Cat Clock separately only if needed. Core and Cat Clock go in the root; other packages go in `/craftdesk-apps`.

R refreshes, I installs or replaces selected package, U updates installed catalogue packages only, B restores the previous copy, and Q exits. I/U/B require confirmation. Different means installed content differs from the catalogue (not necessarily older). U may replace local modifications; use individual installs if unsure. Restart running programs after updating. No unattended updates or automatic remote execution.

Each download is checked against catalogue byte size and Adler-32 and compiled without execution before installation. Adler-32 detects accidental corruption, not malicious modifications. Trust is based on HTTPS and control of this public GitHub repository. Never put GitHub credentials or private data here. The manager saves one previous file at `<filename>.cd-bak`. In the event of a crash during replacement, restore a missing file from that backup with CraftOS `copy`, e.g. `copy /craftdesk.lua.cd-bak /craftdesk.lua`. Backups and staged files are not app icons. If the repo is unavailable, use the local installer or original backups. No server tokens are needed for a public repository.

## Publishing updates
Maintain the existing paths and update `repository.json` for every change. `python3 generate_catalogue.py` recalculates byte counts and checksums; edit version and description manually first. Commit the source and catalogue together. Do not commit personal saves or settings.

Tested using Lua 5.4 syntax checks and a simulated installer filesystem/HTTP source, not yet tested on a live Minecraft server. CC:Tweaked's runtime differs from standard Lua; in-game verification remains necessary.
