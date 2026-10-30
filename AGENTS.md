# Knox Courier

Small standalone Build 42 single-player helper. No Zom-Boy dependency. The user
explicitly permits Java if useful, but this MVP needs only supported Lua APIs
and SSH file transport. Keep requests data-only: no executable game commands,
Java agent, UI automation, save editing, or automatic game lifecycle control.
Do not create/publish a remote repository or Workshop item without asking.

## Chat item delivery

### Natural-language shorthand

Treat “spawn me a …”, “spawn me …”, “give me …”, and equivalent item requests
in this project as instructions to deliver items to the user's active Steam
Deck single-player character through Knox Courier. For example, “spawn me a
pillow” means resolve the item type and submit one `Base.Pillow` through the
CLI. Infer the requested quantity, defaulting to one when unspecified. The
request itself authorizes that delivery; do not ask whether the user means
Knox Courier or request redundant permission. Follow the readiness, target,
item-resolution and receipt checks below before reporting an outcome. This
shorthand covers inventory items and, through the dedicated vehicle command
below, vehicles. Zombies and other world spawns remain unsupported.

The user wants ANY item (vanilla or loaded mod), not just pillows. The first
real Deck delivery of one `Base.Pillow` succeeded, and the user confirmed it
appeared in inventory without errors. That is historical acceptance, not proof
of current readiness or authorization for unsolicited test grants.

1. Run `python3 /Users/visinescu/Zomboid/mods/KnoxCourier/scripts/knox-courier.py ready`.
   Require fresh `state=ready`; inspect `save` and `player`. The user requested
   global enablement and confirmed `Sandbox/2026-10-28_00-59-23_T2_Test_20261029`,
   character Ervin Hollingsworth, as the intended target for the first delivery.
   Its T2 test-save name alone is not grounds to reject that confirmed target.
   Always inspect the live identity; do not assume this historical save is still
   active. Use current chat context to establish the intended target. Resolve
   genuinely ambiguous target intent with the user; once established for the
   session, use it without repeated asks.
2. Resolve the description to an exact registered full item type. Look in the
   installed game's `media/scripts/` and the relevant installed mod's scripts;
   inspect module and item declarations, not just display names. See README.
   Do not assume a Mac-only mod is loaded on the Deck. When the description is
   approximate or multiple item variants are plausible, use the best matching
   registered item without waiting for item-choice confirmation. Report the
   resolved type and any meaningful difference from the requested description.
   In particular, `Base.BaseballBat_Can` is a wooden bat with cans, not a metal
   bat; `Base.BaseballBat_Metal` is the metal bat. Do not describe the former
   as a metal bat when making a best-match choice.
   This preference does not waive readiness, target-identity or uncertain-outcome
   checks. The running game checks
   `getScriptManager():FindItem(fullType)` before any grant.
3. Use CLI `give FULL.TYPE --quantity N --save 'MODE/SAVE' --player 'First Last'`
   with the exact intended identity observed above. Quantity is 1..20, default 1.
   Do not silently split large requests into multiple deliveries.
4. Record the UUID printed BEFORE submission. CLI waits briefly for a receipt.
   Only `state=success` and `added=N` confirm live inventory addition. Report the
   resolved full type and count. This does not confirm persistence to disk.
5. For pending, timeout, fault or uncertain: use `result UUID`. NEVER issue a new
   UUID to retry the same intent automatically. Reusing an existing UUID inspects
   evidence only and never republishes. An uncertain/partial slot stays blocked.
   Reconcile with the user before any recovery; preserve all evidence. A fresh
   unrelated request is not a way to bypass uncertainty.

CLI paths and SSH destinations are fixed to `steamdeck` and the known Proton
108600 prefix. Never use `/home/deck/Zomboid`. Do not change SSH configuration.
No Mac game MCP or native automation is needed for this Deck helper.

## Chat vehicle delivery (COD-205)

Treat a user request for a vehicle as authorization for one vehicle through
Knox Courier. Resolve the best matching exact `Module.Vehicle` declaration in
the installed vanilla/mod scripts and report the chosen type. Never send a
vehicle identifier through `give`. Do not grant an unsolicited acceptance-test
vehicle merely to finish development.

1. Run `ready` and verify the intended live save/player as for items. Require
   fresh `state=ready` and `capabilities` containing `spawn_vehicle_key`. An older
   running payload needs the user to manually restart/load after deployment;
   never restart the game automatically.
2. Submit `vehicle FULL.TYPE --save 'MODE/SAVE' --player 'First Last'`.
   Exactly one vehicle per request; no quantity, arbitrary coordinates,
   executable payload, repair or fuel overrides. Each new vehicle request also
   creates one matching `Base.CarKey` from the actual vehicle and adds it to the
   character inventory. The character must
   stand outdoors on ground level, outside a vehicle. The game checks its live
   vehicle script and searches nearby loaded, clear ground before claiming.
3. Record the UUID printed before submission. Only `state=success`, `spawned=1`,
   `keyadded=1`, a matching key ID and vehicle identity/location confirm the
   complete delivery. Report type and coordinates. Fuel and drivability still
   use engine defaults, and receipts do not certify disk persistence.
4. Use `result UUID` for pending/uncertain/error/transport interruptions. Never
   retry with a new UUID, delete evidence or clear a slot automatically. Items
   and vehicles share the same guarded slot. A claimed spawn may exist even if
   it did not produce a success receipt. Reconcile any uncertainty with the user.

Conservative placement can reject cramped areas, large vehicles or unsupported
collision geometry. Ask the user to move to open ground after a clean preflight
rejection; a new attempt requires a new user request, not an automatic respawn.

### Key for an existing courier vehicle

For an explicitly requested key to a previously delivered vehicle, use
`key SPAWN_UUID --save 'MODE/SAVE' --player 'First Last'`. Require fresh
`vehicle_key` capability. The source must be a successful vehicle receipt for
the same save/character. The game checks its persistent SQL ID and exact script
against the loaded vehicle; a bounded nearby lookup can recover a changed
runtime ID after reload. This command never spawns a vehicle. Only success with
`spawned=0`, `keyadded=1`, matching `source`/SQL ID and the actual key ID confirms
delivery. No generic `give Base.CarKey` substitute, automatic retries or key
recovery after an uncertain bundled delivery.

The requested existing T2 key belongs to spawn UUID
`cfd23447-b1a3-4a30-9093-fe2a6bb8d02f` (`Base.CVUIVWT2`, SQL ID 5). Its key
was delivered successfully by request `872db4bc-1322-4807-a7de-9f4fc6e6f115`:
`spawned=0`, `keyadded=1`, `Base.CarKey`, key ID 72098431. The reloaded vehicle
runtime ID was 254; persistent SQL ID 5 matched. Do not deliver another key for
this completed intent. Inspect that key request UUID if more evidence is needed.

## Validation and deployment

Run all Lua syntax checks with `/opt/homebrew/bin/luac -p`, then:

```sh
/opt/homebrew/bin/lua tests/courier_spec.lua
/opt/homebrew/bin/lua tests/vehicle_spec.lua
python3 -m unittest discover -s tests -p 'test_*.py' -v
bash -n scripts/deploy-steamdeck.sh
```

Run `./scripts/deploy-steamdeck.sh` after payload changes. It preflights the
known Steam manifest and Proton tree, rsyncs ONLY `common/` and `42/`, scopes
`--delete` to those two KnoxCourier destinations, and checks a complete SHA-256
manifest including unexpected files. `enable-global` backs up the Proton global
mod list before inserting this mod and writes the opt-in mailbox configuration.
It does not modify existing saves or their mod lists.

Global enablement applies to new saves; existing saves have their own mod lists.
Tell the user when a manual restart/load is required. Never launch, stop, or
restart the game without that specific authorization. Local fakes and SSH
verification are distinct from actual Proton/Kahlua in-game acceptance.
