# Validation — 2026-10-29

Historical setup record below. Subsequent live item acceptance included a
user-confirmed pillow and successful bat/crowbar receipts; see Jira COD-203.
Vehicle implementation/deployment and its still-pending native acceptance are
recorded separately in [vehicle-validation.md](vehicle-validation.md).

Implementation, local validation, deployment and global configuration are
complete. **Actual in-game Proton/Kahlua acceptance is pending a manual game
load and a subsequently authorized item request.** No item request was submitted.
No game was launched, stopped or restarted. No existing save was changed.

## Completed

- Inspected the initially empty project and read the requested shared mod
  instructions, Zom-Boy instructions and reference deployment script. Zom-Boy
  was read-only reference material and was not modified.
- Inspected current Mac vanilla `ModOptions.lua` file-reader/writer usage,
  `generated/items/normal.txt` (`module Base`, `item Pillow`), vanilla
  `getWorld():getWorld()`, `getCore():getGameMode()`, `getTimestampMs()`,
  `getNumActivePlayers()` and live script-manager lookup examples. Confirmed
  Zom-Boy's existing `inventory:AddItem(fullType)` pattern.
- Inspected installed engine class method references: `getFileReader` and
  `getFileWriter` resolve below `LuaManager.getLuaCacheDir()`, which resolves
  below the user-data root's `Lua/`. Both use UTF-8. The writer wraps
  `PrintWriter`; read-back checks protect against its suppressed write errors.
  This was inspection only; no custom Java code or agent was created or run.
- Compared the relevant installed Mac and Deck engine class SHA-256 hashes.
  Both matched exactly:

```text
80ecbd3bd702db2f992db6cba7cb09c32d775fa6f2a3297e0460874ff5ba20c7  zombie/Lua/LuaManager$GlobalObject.class
dcaad0082ca27a15550c7d0a6e14b3aeb71f634a14f32123dec620df180c646d  zombie/Lua/LuaManager.class
```

- All **four Lua files** compiled with Homebrew `luac -p`.
- **26 Lua checks passed**: item delivery, arbitrary registered mod types,
  quantity bounds, target/session mismatches, expiration, unknown items,
  duplicate receipts, incomplete claims/receipts, failed claim writes, receipt
  failure after mutation, partial/nil/throwing AddItem calls, multiplayer/death/
  split-screen gates, explicit opt-in, polling, and the actual tick path.
- **12 Python tests passed**: configuration backups/idempotence, fresh/stale
  readiness, no-republication duplicate semantics, intent mismatch, blocked
  pending slot, uncertainty, receipt-identity mismatch, input validation,
  symlink rejection, torn heartbeat and checksum failure. Includes a real-file
  Python → local Lua harness → receipt round trip and a second process proving
  no duplicate grant. The harness uses fake game objects; it is not native PZ.
- Python syntax compilation and Bash deployment-wrapper syntax checks passed.
- SSH preflight verified app manifest 108600 and the exact expected Proton
  user-data root. Steam configuration maps app 108600 to `proton_experimental`.
- Synchronized only `common/` and `42/` into Proton `mods/KnoxCourier`, using
  rsync deletion scoped to those exact payload subdirectories. Full SHA-256
  manifest verification passed for all three payload files, including checks
  for unexpected destination files. No repository-only tools/tests/docs copied.
- Per user clarification, enabled globally for a future new save. Backed up
  `mods/default.txt` before adding exactly one `mod = KnoxCourier,` entry;
  preserved every other mod entry. Wrote explicit opt-in configuration at
  `Lua/KnoxCourier/config.txt`. Existing save-specific mod lists are untouched.
- Final mailbox inspection found **only config.txt**: no request, claim,
  receipt, status or inventory operation. CLI `ready` returned `unready` with
  `no_game_heartbeat_manual_load_needed`, as expected before a game load.
- No remote repository or Workshop item was created or published.

Global configuration backup (Deck path):

```text
/home/deck/.local/share/Steam/steamapps/compatdata/108600/pfx/drive_c/users/steamuser/Zomboid/mods/default.txt.knoxcourier-1793313928478487907.bak
```

Final deployed payload hashes:

```text
f088140a1056ab84a1e9d6ab0b44d124867d4faacd1bb9109a9847f29e0cdb23  42/mod.info
89b83041a3bbe251ea90136ab3e20fd269bbc7b3adc2f3563aa112a339a0f77c  common/media/lua/client/KnoxCourier.lua
2f971f4defabc282cba7973ec68ff3006475007d84ac94ce1445253ac5d561ce  common/media/lua/shared/KnoxCourierProtocol.lua
```

## Pending in-game acceptance

1. User manually restarts PZ if necessary and creates/loads the intended new
   single-player save with Knox Courier enabled. Resume gameplay for polling.
2. `ready` must show a fresh heartbeat with that exact save and living character.
   This tests the actual Proton Lua filesystem bridge and runtime APIs.
3. Only after the user asks for a delivery, submit one resolved item request.
   Confirm `success`, matching identity/full type/count, and the visible item.
4. Inspect the same UUID again; it must not grant again. Native restart/crash
   behavior, modded-item factories and save persistence remain unaccepted until
   deliberately tested. Local crash simulations are not native crash evidence.

Live success means engine-returned inventory addition. It never certifies that
an inventory save completed, nor crash-proof exactly-once delivery. Do not grant
a setup/test item merely to finish this acceptance list.
