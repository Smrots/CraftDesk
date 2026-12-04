# CraftDesk Storage 1.0.0

A read-only, wireless inventory manager for CC:Tweaked. A storage server scans attached and wired inventories, aggregates item quantities, and serves authenticated, encrypted snapshots to a graphical client. No external backend or companion runtime is needed.

## Requirements and compatibility

- Two CC:Tweaked computers (advanced colour computer for the graphical client; desktop terminal at least 25 x 14).
- Wireless modem or Ender modem on each computer. Both must be loaded and in communication range; ordinary wireless modems cannot cross dimensions.
- Wired modem on the server, networking cables and one activated wired modem per remote inventory. Directly attached compatible inventories also work. Right-click the flat inventory modems to enable the peripheral connection.
- Validated in a creative world in FTB Evolution 2 with Sophisticated Storage barrels, including netherite stack upgrades. Neither Sophisticated Storage nor Mystical Agriculture is mandatory for basic inventory monitoring. Other inventories must expose the CC:Tweaked inventory API. Do not expose overlapping views of the same inventory (counts may duplicate).
- Pocket computer layout is not validated in-game.

## Install from the CraftDesk repository

On both computers, open the repository manager (`craftdesk-repo` in CraftOS, or Packages > Online in CraftDesk). Refresh the catalogue, select **CraftDesk Storage**, press I twice to install, then Q. The package is installed as `/craftdesk-apps/storage.lua`. The storage server need not run the CraftDesk desktop.

Open Storage from the desktop or run `/craftdesk-apps/storage` in CraftOS. The launcher displays the local computer ID and offers client/server, pairing, revocation and cryptographic self-test options. Only role-specific files are extracted into `/craftdesk-data/storage/1.0.0`; no HTTP request is needed after installation.

## First-time pairing

Run `id` on each computer. Examples below use server ID 0 and client ID 1; substitute the actual IDs.

1. Generate a fresh random 32-byte key as 64 hexadecimal digits on a trusted real computer, for example `openssl rand -hex 32`. Never use a memorable password, publish the key or share it over Rednet.
2. On the server, select **Register client (server)**, enter ID 1 and paste the key into the masked prompt. Alternatively run `/craftdesk-apps/storage pair-server 1`.
3. On the client, select **Pair with server (client)**, enter ID 0 and paste the same key. Alternatively run `/craftdesk-apps/storage pair-client 0`.
4. Start the server with menu option 2 or `/craftdesk-apps/storage server`. Leave it running.
5. Open the client with menu option 1 or `/craftdesk-apps/storage client 0`. If only one server is paired, the launcher selects it automatically. With several paired servers it prompts for an ID.

Pair additional clients with a different random key for each device. Stop the server before registering or revoking devices; restart it afterward. To revoke client 1, select option 6 or run `/craftdesk-apps/storage revoke-server 1` on the server. On that client, use option 5 or `/craftdesk-apps/storage revoke-client 0`. Generate a **new** key if re-pairing.

## Upgrade from development builds

Stop the old Storage programs before running the package. Existing pairing/counter files are shared with v0.3/v0.4 and are not replaced or reset, so you need not re-pair. Never run the old and new applications simultaneously on the same computer. The component version strings (server 0.3.0, client 0.4.0) are intentionally retained; 1.0.0 refers to the packaged release. If you customized the old recipe file, copy that file into the new runtime directory before starting the server (or replace only the new recipe file while stopped). Do not copy any security state from another world or backup.

## Using the client

| Control | Action |
| --- | --- |
| Inventory / Craftable or Tab | Switch views |
| Search or / | Filter names or Minecraft item IDs |
| S / Sort | Cycle alphabetical or quantity sorting |
| Mouse wheel, arrows, Page Up/Down, Home/End | Scroll |
| R / Enter or Refresh | Update now (outside search) |
| A / Auto | Toggle automatic refresh (30 seconds by default) |
| Q / X | Exit (outside search) |

Optional client timeout and refresh interval: `/craftdesk-apps/storage client 0 20 15` (seconds). Set refresh to 0 for manual operation. Server cache default: 2 seconds; change it with `/craftdesk-apps/storage server 5`. Refreshing/offline states retain the last authenticated snapshot and mark its age. PARTIAL means some inventory reads failed. Friendly names come from item IDs, not localization or NBT; variants with the same ID are aggregated.

To run on boot, after testing add a call such as `shell.run("/craftdesk-apps/storage.lua", "server")` to the server startup script, without overwriting any existing boot logic.

## Essence recipes

Defaults are the FTB Evolution 2 Mystical Agriculture recipes. Stored is physical stock; Craftable is additional complete batches; Potential is their sum. Zero-batch conversions are omitted. No items are moved or crafted.

| Input | Cost | Output |
| --- | ---: | --- |
| Iron essence | 8 | 6 iron ingots |
| Gold essence | 8 | 4 gold ingots |
| Diamond essence | 9 | 1 diamond |
| Netherite essence | 8 | 1 netherite ingot |

Stop the server and edit `/craftdesk-data/storage/1.0.0/storage_recipes.lua` after first launch. Use exact item IDs; each input and output must be unique, cost/yield positive integers, no chained recipes. Verify ratios in JEI for your own pack/version. The launcher preserves an existing recipe file. Future versioned runtime directories may require copying your custom recipe file manually.

## Manual installation without CraftDesk

Download the four Lua source files from this directory. Keep the server, security and recipes together on the server; client and security together on the client. Pair with `storage_server pair 1` and `storage_client pair 0`, then run `storage_server` and `storage_client 0`. The same keys and limitations apply.

## Security and operational limits

The application uses ChaCha20 encryption, HMAC-SHA256 authentication, per-device/direction keys, persisted replay counters, allowlisted devices and request rate limiting. The custom framing and implementation are experimental and have **not** been independently audited. The wireless medium and traffic metadata remain observable; software cannot prevent modem flooding, protect accessible local files or secure the whole Minecraft server. Do not use it for real-world secrets. Protect the physical computers and cabling using available server permissions. Inventory access is read-only.

- Keys and append-only counters live in `/.craftdesk_storage_server` or `/.craftdesk_storage_client`. Never publish, truncate or reset these files. They grow with requests; monitor free disk space.
- Following rollback, cloning, lost/corrupt state or revocation, revoke the affected pairing at both ends and use a fresh random key. Never restore an old key and counter combination or reuse a pairing key.
- Keep one active Storage instance per computer. The server requires at least one paired client.
- A response has a 64 KiB plaintext limit; no paging protocol yet. Large networks and low server TPS can affect latency and performance.
- Self-test checks known-answer vectors, not the complete security properties. Select menu option 7 or use `/craftdesk-apps/storage selftest`.

## Changelog

### 1.0.0
- First packaged CraftDesk repository release: server/client setup menu, automatic selection of a single paired server, explicit pairing/revocation shortcuts, local installation with preserved recipe and pairing state.
- Retains the four gameplay-tested component sources unchanged.
- User-reported in-game tests: stack upgrades, aggregation, dynamic disconnect/reconnect, repeated requests, essence calculations, authorized/unauthorized devices, incorrect keys, persistence, multiple clients, revocation, graphical controls, search, automatic refresh and connection recovery.
- New launcher: Lua syntax and simulated filesystem/dispatch tests passed. Package-manager installation and launcher still require in-game smoke testing before merging. Large inventory scale and pocket computers remain unverified.

### Development milestones
- 0.1.0: inventory scan, aggregation, wireless requests and caching.
- 0.2.0: configurable whole-batch essence conversions.
- 0.3.0: authenticated encryption, replay counters and device management.
- 0.4.0: graphical client, search, sorting, paging, refresh and stale-state indicators.

## Maintainer workflow

After source or launcher changes run `python3 storage/build_package.py`, then update catalogue version/description and run `python3 generate_catalogue.py` and `python3 verify_catalogue.py` (Lua 5.4 required by the latter). Commit source, generated package and catalogue together. Never commit keys or counter files.
