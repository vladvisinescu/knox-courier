# Knox Courier

Jira epic: [COD-200](https://piurel.atlassian.net/browse/COD-200).
Vehicle spawning: [COD-205](https://piurel.atlassian.net/browse/COD-205).

A small, separate Project Zomboid Build 42.21+ helper for single-player item
requests from Codex on the Mac to the Steam Deck. It accepts **any registered
full item type**, including loaded mods, and a separate single-vehicle spawn
action with conservative placement checks. `Base.Pillow` is only an example.
No Zom-Boy dependency, executable requests, Java agent, UI, or save-file editing.

The Mac and Steam Deck installations were retired on 2026-11-30. This repository
preserves the source and the [Project A-Life Mac adapter](archive/project-alife-mac/).

## Assembled weapons, loaded magazines and one-request starter kit (0.4.1)

Optional `give --configuration NAME` uses protocol version 4 and requires the
running `give_configured` capability. Manually restart after payload deployment.
Plain `give` and all existing vehicle/key protocols retain their behavior. These
fixed configurations require the installed Guns of Marz/Gunworks item types;
Courier itself has no hard dependency on those mods.

| Configuration | Exact `give` type | Result per quantity |
| --- | --- | --- |
| `marz_ak74` | `MarzGuns.AK74` | Full-condition rifle, AK optic mount, Elcan 2×, AK muzzle adapter, PBS-1, empty 30-round magazine and locked bolt |
| `marz_car15` | `MarzGuns.CAR15` | Full-condition rifle, four rails, Elcan 2×, MK2 foregrip, SR7 light, AimRight laser, AR muzzle adapter, NDR suppressor, empty 30-round magazine, locked bolt, deployed stock and standard integral underbarrel parts |
| `marz_545_drum` | `MarzGuns.545x39Magazine100_Drum` | 100 rounds of `SWMG.545x39_Bullet` |
| `marz_556_150` | `MarzGuns.556x45Magazine150_STANAG` | 150 rounds of `SWMG.556x45_Bullet` |
| `viewpoint_starter` | `Base.Bag_ALICEpack_Army` | One fixed 20-item kit; quantity must be 1 |

The starter kit includes both rifles, five of each loaded magazine (1,250 rounds
total), an army ALICE backpack, army and police bulletproof vests, army helmet,
black leather gloves, army boots, crowbar, and `Base.BaseballBat_Can` (wooden bat
reinforced with cans). Gear goes into inventory separately and is not equipped.
The kit exceeds the backpack's capacity; it is not packed inside that container.
Rifles arrive with empty chambers/30-round magazines; reload from the full spares.

```sh
python3 scripts/knox-courier.py give Base.Bag_ALICEpack_Army \
  --configuration viewpoint_starter --save 'Sandbox/YOUR_SAVE' --player 'First Last'
```

Configuration names are fixed data, not arbitrary part lists, function paths or
code. All registered types are checked before claiming. Factory callbacks and
assembly occur only after a durable claim; the whole kit is prepared detached
before insertion. Each firearm/loaded magazine is verified before and after
inventory insertion. Both native round counts and Gunworks `AmmoList` are set.
A successful starter receipt requires `configuration=viewpoint_starter`,
`quantity=1`, `added=20`, `configured=20`, and `rounds=1250`, bound to the archived
intent and live save/player/session. Standalone receipts use `added=quantity` and
`rounds` per magazine (or zero for the empty firearm). Partial/exception outcomes
are never retried automatically. Preparation/insertion is not transactional: a
claim survives errors, and a partial insertion is uncertain. No disk-persistence
claim is made from a live receipt.

Offline checks cover assembly/ammo state, incompatible/type failures, failed
claims, partial insertion, receipt validation and real-file process-restart
replay protection. These are not native Guns of Marz gameplay acceptance.
Deployment for this change is explicitly scoped to Viewpoint Mac; the default
Deck deployment script must not be used for a Mac-only request. The separately
bound local Mac client preserves the same mailbox validation without SSH.

### Native assembly failure and explicit reconciliation

The first native starter request `fdc215b2-3ba3-48e4-9a9c-33613d591462`
failed during detached assembly: the native `MountOn` list rejected an AK
combination present in the installed GoM scripts. No inventory insertion was
reached (`added=0`), and the user checked inventory and explicitly confirmed no
items appeared before authorizing a fix and fresh attempt. This is failure
and reconciliation evidence, not successful in-game acceptance.

Version 0.4.1 uses the fixed source-checked configuration as the compatibility
allowlist, with exact registered type, WeaponPart class, slot, required mounts,
ammo, and before/after attachment-state verification. Native `MountOn` list
membership does not gate these fixed configurations. Caller-selected arbitrary
parts remain unsupported.

`resolve-empty UUID --save MODE/SAVE --player NAME` is an explicit operator
command, permitted only AFTER the user confirms no items appeared. It accepts
only a matching version-4 `configuration_exception_do_not_replay` receipt with
`added=0`. It writes a sealed resolution record and preserves all original
claims, receipts and requests. Only that reconciled pre-insertion failure may
release the shared slot for a fresh authorized request. Original UUIDs still
inspect their old outcome; they never replay. Partial inventory insertions and
other uncertain outcomes cannot use this recovery command.

## First use

For a future installation, deploy and enable the payload as described below.
**Manually restart Project Zomboid if it was already running, then create/load
your intended new single-player save.** Check that Knox Courier is enabled when
creating it.
Global mod defaults apply to new saves; they do not change existing saves' lists.
No item request was submitted during setup.

From this repository on the Mac:

```sh
python3 scripts/knox-courier.py ready
```

This prints the observed `save` (`mode/folder`), character `player`, slot,
session and heartbeat age. It must say `ready`. The helper only runs with one
living local player, outside multiplayer. It polls every two wall-clock seconds
while gameplay ticks. Pausing/menu/exit may stop ticks; a heartbeat older than
ten seconds makes the CLI unready. Resume gameplay before requesting an item.
The configured SSH alias must be reachable; no listening server or port is added.

For a user-authorized delivery, use the exact intended save/player from `ready`:

```sh
python3 scripts/knox-courier.py give Base.Pillow \
  --save 'Sandbox/YOUR_NEW_SAVE' --player 'First Last'
python3 scripts/knox-courier.py give SomeLoadedMod.ItemName --quantity 2 \
  --save 'Sandbox/YOUR_NEW_SAVE' --player 'First Last'
python3 scripts/knox-courier.py result REQUEST_UUID
```

These are examples, not setup steps to execute automatically. Quantity defaults
to one and is limited to 1–20. CLI prints the UUID before SSH submission, waits
up to about 12 seconds for the game, then reports the receipt or pending state.
`--wait 0` submits without waiting. Exit 0 means success/ready/verified/enabled;
exit 2 means not ready, pending, unknown, uncertain or a game rejection; exit 1
means a transport/validation error. Preserve the UUID in every case.

### Translating item descriptions

Resolve human names to actual `Module.Item` identifiers before submission.
The installed Mac vanilla scripts currently live under:

```text
/Users/visinescu/Library/Application Support/Steam/steamapps/common/ProjectZomboid/Project Zomboid.app/Contents/Java/media/scripts/
```

For example, `rg -n -i 'item .*pillow'` there locates `Pillow` and
`Pillow_Crafted` in `generated/items/normal.txt`; inspect the enclosing
`module Base` declaration to establish `Base.Pillow`. Search item IDs, display
name translations, and context when the ordinary name differs from the ID.
For modded items, inspect that mod's `media/scripts/` in the Deck's local mods
or `steamapps/workshop/content/108600/` and confirm the mod is enabled in the
active save. Do not guess from a filename or assume the Mac and Deck mod sets
match. For approximate descriptions or ambiguous variants, choose the best
matching registered item without waiting for item-choice confirmation, then
report the resolved type and any meaningful difference. Readiness, target
identity, and uncertain-outcome checks still apply. The game's live script manager remains
the final item-existence check and rejects unknown types without a grant.

## Vehicle delivery

After deploying the vehicle-capable payload, manually restart/load the game.
`ready` must report a fresh heartbeat with `spawn_vehicle_key` capability.
The CLI rejects older running payloads before archiving or publishing a vehicle
request. Item requests remain compatible with the original protocol.

Resolve an exact `module` + `vehicle` declaration in installed scripts, including
templates and loaded-mod provenance. The running script manager checks the type
again. A natural-language vehicle request authorizes one resolved vehicle, using
the user's best-match preference. No unsolicited test spawn is authorized by
setup or deployment.

```sh
python3 scripts/knox-courier.py vehicle Base.CarNormal \
  --save 'Sandbox/YOUR_SAVE' --player 'First Last'
python3 scripts/knox-courier.py result REQUEST_UUID
```

The player must be outdoors at ground level, outside a vehicle. Placement
searches up to 80 nearby candidates within 16 tiles on either axis, using only
loaded squares. A conservative footprint includes scaled vehicle extents,
collision boxes/spheres and offsets, plus a clearance tile. Every footprint
square must have outdoor solid ground, be free of solid obstacles, water,
walls/fences/doors, moving objects and intersecting vehicles. Footprint radius
is capped at 8 tiles; unsupported or oversized geometry is rejected. Open
parking areas work better than cramped roads. The engine also checks placement.

There are no user-supplied coordinates, scripts, quantity or tuning overrides.
The vanilla `addVehicleDebug` API chooses skin and applies its own initial part
condition/rust and fuel behavior. Courier adds one matching key to your inventory
using `vehicle:createVehicleKey()`, verifies its key ID against the vehicle, and
adds that exact item instance. It does not refuel, repair, hotwire or unlock the
vehicle, or guarantee the vehicle can be driven immediately.

A permanent claim records type and planned coordinates before the one engine
call. A later gameplay poll checks the returned object in the live cell's
vehicle set, its script and location. Only a successful match produces
`state=success`, `spawned=1`, vehicle ID, SQL ID and coordinates. An object return
alone is insufficient: this engine API may return an unregistered object after
rejecting placement. A throw, nil, failed registration, lost confirmation or
interrupted receipt remains uncertain and cannot be automatically retried.
While registration is pending, `result` may report a claim without a receipt;
inspect that same UUID again, never submit another UUID to retry it.

New vehicle requests use protocol version 3 (`action=spawn_vehicle`, `vehicle=...`),
sharing the same slot, target/session/expiry checks and evidence directories
with version-1 item requests. Success verifies live creation, not disk
persistence, collision behavior while driving or native crash recovery.

Success for version 3 additionally requires `keyadded=1`, `keyid` and `keytype`.
If key creation/addition fails after a vehicle exists, the receipt is uncertain
with `spawned=1`: never spawn another vehicle or automatically retry the key.
Legacy version-2 requests and receipts keep their original no-key meaning.
The new CLI requires the matching-key capability before publishing; it cannot
silently deliver only a car through the older running payload.

For an explicitly requested matching key to an existing courier vehicle:

```sh
python3 scripts/knox-courier.py key SUCCESSFUL_SPAWN_UUID \
  --save 'Sandbox/YOUR_SAVE' --player 'First Last'
```

This separate version-3 `vehicle_key` action resolves the exact type and
persistent SQL ID from the successful spawn receipt. The game requires that
loaded vehicle, not another vehicle of the same model. If its runtime ID changed
after reload, it searches only loaded squares within 32 tiles on each axis of
the recorded spawn. No vehicle is spawned by this command. Success requires
`spawned=0`, `keyadded=1` and matching source/vehicle/key evidence. All claim,
receipt, shared-slot and no-blind-retry safeguards apply. A generic `Base.CarKey`
item does not guarantee the correct lock ID.

See [vehicle validation](docs/vehicle-validation.md) for API evidence and the
remaining native acceptance steps.

## How delivery works

Only `common/` and `42/` are mod payload. Python runs on the Mac and transiently
over SSH on the Deck for fixed file operations. It does not evaluate requests
as Python or Lua and installs no daemon. Deployment uses the known Proton root:

```text
/home/deck/.local/share/Steam/steamapps/compatdata/108600/pfx/drive_c/users/steamuser/Zomboid
```

Under its `Lua/KnoxCourier/` directory:

| File | Purpose |
| --- | --- |
| `config.txt` | Explicit opt-in: `version=1`, `enabled=true`, `end=1` |
| `status.txt` | Game-observed identity/session and heartbeat |
| `request.txt` | One published request, replaced atomically over SSH |
| `requests/UUID.txt` | Immutable submission intent archive |
| `claims/UUID.txt` | Permanent evidence written before inventory changes |
| `receipts/UUID.txt` | Success, rejection, partial or uncertain outcome |
| `submit.lock` | Serializes concurrent CLI submissions |

The wire format is bounded key/value lines, terminated by `end=1`. It includes
protocol version, UUID, the fixed `give` action, full type, quantity, save,
character, player slot, active-session token, and expiration. Values are data;
newlines and arbitrary fields are rejected. A request expires after 30 seconds.
The game validates all fields and checks the registered item, closes and reads
back a permanent claim, calls `inventory:AddItem(fullType)` once per item, then
writes and reads back the receipt. No packets or console commands are injected.

### Outcomes and interruptions

- `success` / `added_to_live_inventory`: the engine returned an item for each
  requested addition. It confirms live inventory only, not a disk save.
- `error`: validation rejected the request, or a delivery stopped partway.
  Inspect `reason` and `added`; a partial delivery must not be retried blindly.
- `pending`: submission evidence exists but no completed game receipt yet.
- `uncertain`: a claim exists without a completed receipt, a previous attempt
  was interrupted, or an inventory call threw. `added` is only the number of
  confirmed returns before the failure; another item may have been added.
- `unknown`, malformed files, SSH errors/timeouts: insufficient evidence.
  Inspect the same UUID; do not manufacture a new request to retry the intent.

Duplicates never deliberately repeat a claimed operation. Even an incomplete
claim/receipt blocks replay. Unresolved/uncertain/partial requests block the
single slot. Reusing `--id` with the same intent inspects only. A failed SSH
submission may still have arrived; the printed UUID lets you check that case.
A transport interruption between intent archive and publication remains pending
and is not automatically republished.

This is **not crash-proof exactly-once delivery**: the filesystem claim and the
game's saved inventory are not one atomic transaction, and the Lua file API does
not expose fsync. A crash can lose game progress independently of mailbox files.
Do not delete claims/receipts, restore old mailboxes, or clear the slot to force a
retry. For recovery, stop issuing deliveries, inspect the UUID and actual
inventory with the user, preserve the evidence, and decide explicitly whether
to retire the slot (move only `request.txt` aside) or authorize a new delivery.
Retiring a slot never reverses or proves the previous inventory change.

To disable future deliveries, set `enabled=false` in the mailbox config (keep
`version=1` and `end=1`) or disable Knox Courier in the game's mod list and
restart/load manually. No request is accepted while the config is disabled.

## Development / redeployment

Requires Python 3.9+, SSH, rsync and local Homebrew Lua for tests. No pip packages.

```sh
/opt/homebrew/bin/lua tests/courier_spec.lua
/opt/homebrew/bin/lua tests/vehicle_spec.lua
python3 -m unittest discover -s tests -p 'test_*.py' -v
./scripts/deploy-steamdeck.sh
python3 scripts/knox-courier.py enable-global
```

Compile each `*.lua` with `/opt/homebrew/bin/luac -p` as well. The deploy wrapper
runs the CLI's destination preflight and SHA-256 verification. Only its two exact
payload directories are synchronized; docs/tests/tools stay on the Mac.
`enable-global` preserves other mods and backs up changed configuration files.
It does not enable the helper in any existing save.

See [validation](docs/validation.md) for completed checks and pending acceptance.
