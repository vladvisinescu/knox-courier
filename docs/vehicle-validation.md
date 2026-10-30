# COD-205 — vehicle delivery validation, 2026-10-30

## Subsequent native acceptance and 0.3.0 matching keys

After the original implementation handoff below, the user explicitly tested
indoor rejection and then confirmed a successful visible Volkswagen T2 spawn.
The clean rejection was `e3a6c0ac-906b-4135-b740-ebbf9e8c1baf`, with
`stand_outdoors_on_ground_outside_vehicle`, `spawned=0`. The successful request
was `cfd23447-b1a3-4a30-9093-fe2a6bb8d02f`: `Base.CVUIVWT2`, runtime ID 253,
SQL ID 5, coordinates 7353/5993/0, Mason Peyton in
`Sandbox/2026-10-30_00-10-21`. Its receipt confirmed live world registration;
the user then confirmed it worked. Driving and disk persistence were not tested.

The user subsequently requested a matching inventory key on future vehicle
deliveries and a key for that existing T2. Version 0.3.0 implements both:

- New version-3 vehicle requests require `spawn_vehicle_key` capability and
  add one key from `vehicle:createVehicleKey()` after world confirmation.
  Its `getKeyId()` must match the vehicle; the exact instance is added to the
  character inventory. Success requires `keyadded=1`, key ID and full key type.
- The `key SPAWN_UUID` CLI publishes a version-3 `vehicle_key` request only
  after verifying a successful same-save/character spawn receipt. Lua matches
  the loaded vehicle by SQL ID and exact script. A bounded search of loaded
  squares near the recorded location can recover a changed runtime ID.
  Key-only success has `spawned=0`; it never spawns another vehicle.
- Original version-2 spawn intents/receipts keep their no-key meaning. Claims
  cover both steps of a new delivery. A key failure after a vehicle exists is
  uncertain with `spawned=1`; neither step is automatically repeated, including
  after failed receipt writes or loss of the in-memory pending object.
- API evidence: vanilla `server/Vehicles/VehicleCommands.lua` getKey and
  `client/DebugUIs/Scenarios/Trailer3Scenario_Arrival.lua` use
  `createVehicleKey()` followed by `inventory:AddItem(key)`. Installed engine
  bytecode confirms the factory copies the vehicle key ID and sets vehicle
  naming/color. `Base.CarKey` is displayed as **Vehicle Key** in EN translation.
- Validation: all 26 item Lua, 58 vehicle/key Lua and 24 Python tests pass,
  along with all Lua/Python syntax checks and Bash wrapper syntax. Real-file
  key-only round trips verify zero vehicle creation and no duplicate grant on
  a second process. Payload deployment returned `verified`, 4 files, SHA-256.

After the user manually restarted/loaded and authorized delivery with “Go”,
fresh readiness confirmed Mason Peyton in the same save with `vehicle_key`
capability. Key request `872db4bc-1322-4807-a7de-9f4fc6e6f115` returned success:
`matching_key_added_to_inventory`, `spawned=0`, `keyadded=1`, `Base.CarKey`,
key ID 72098431, source spawn `cfd23447-b1a3-4a30-9093-fe2a6bb8d02f`.
The existing T2 retained SQL ID 5 at 7353/5993/0 while its runtime ID changed
from 253 to 254. This natively confirms the key-only lookup across a manual
reload and engine-returned matching inventory key addition without another
vehicle spawn. The user then confirmed the key worked ("It worked great
thanks"). This accepts the requested key delivery; it is not evidence of a
deliberately tested driving session or key disk persistence.

The user then explicitly requested another T2. Bundled request
`3f7edf50-ef71-4cc0-84ca-43467e563b9d` returned
`state=success`, `reason=spawned_in_live_world_with_key`, `spawned=1`,
`keyadded=1`: `Base.CVUIVWT2`, runtime ID 252, SQL ID 6 at 7371/5991/0,
with `Base.CarKey` key ID 68124551 added to Mason Peyton's inventory in the
same save. This verifies the new-vehicle-plus-key path against native engine
returns; the user has not separately confirmed this second van's appearance.

Accepted scope is the indoor preflight rejection, first T2 creation and visible
placement, matching-key delivery confirmed by the user, persistent-identity
lookup across manual reload, and one bundled spawn/key success receipt. Driving,
key persistence, crash recovery and general vehicle/mod coverage remain outside
this acceptance. No automatic game lifecycle action or unsolicited spawn was
performed. Receipt contents above were observed during the authorized deliveries;
a later push-time SSH reread timed out and supplied no new evidence.

## Original 0.2.0 implementation handoff (historical)

Knox Courier 0.2.0 implementation, local checks and checksum-verified Deck
deployment are complete.
**Native vehicle creation, visible placement and usability remain unaccepted.**
No vehicle request was submitted, no game was launched/restarted/stopped, and no
save was edited. The user must manually restart/load the updated payload and
request a vehicle before native acceptance can proceed.

Jira: [COD-205](https://piurel.atlassian.net/browse/COD-205), under
[COD-200](https://piurel.atlassian.net/browse/COD-200).

## API inspection

Inspected the installed game's vanilla Lua and read engine class bytecode;
no custom Java runtime code or agent was added. Mac source root:
`/Users/visinescu/Library/Application Support/Steam/steamapps/common/ProjectZomboid/Project Zomboid.app/Contents/Java/`.

- `media/lua/server/Vehicles/ProfessionVehicles.lua` uses
  `addVehicleDebug(pick, direction, nil, square)` for vanilla profession spawns.
- `LuaManager$GlobalObject.addVehicleDebug(String, IsoDirections, Integer,
  IsoGridSquare)` sets the actual target square/chunk, checks engine placement,
  calls `addToWorld` and registers the vehicle with VehiclesDB2 on the accepted
  path. It returns the object even after rejected placement. It applies its own
  `setGeneralPartCondition(1.3, 10)` and zero rust; Courier adds no further tuning.
  The nominal N heading has a small engine-added random angle variation.
- The simpler `addVehicle(String,int,int,int)` associates the vehicle with the
  player's square/chunk in this build. It was avoided for nearby placement in a
  potentially different chunk.
- `VehicleScript.Loaded` applies model scale to geometry; the placement helper
  must not multiply scale again. Extents, center-of-mass/extents offsets and
  extra collision boxes/spheres contribute to a conservative clearance radius.
- `IsoGridSquare.getVehicleContainer` actually tests vehicle-square
  intersections in nearby chunks, despite its name. Every candidate footprint
  checks it, alongside loaded/outdoor/solid ground, water/edge barriers,
  `isFree(false)` and moving-object checks.
- `BaseVehicle.createPhysics` adds to the cell's deferred vehicle set. A later
  courier poll verifies `getCell():getVehicles():contains(vehicle)`, the exact
  script and nearby coordinates before sealing success. IDs are recorded as
  evidence; SQL registration is not proof of a flushed disk save.

The following installed engine class SHA-256 hashes were read on both Mac and
Deck over SSH and matched exactly:

```text
80ecbd3bd702db2f992db6cba7cb09c32d775fa6f2a3297e0460874ff5ba20c7  zombie/Lua/LuaManager$GlobalObject.class
45acc776dcd9aed2d625ecbb8213dc4e169137d4f17c933c2ce9ede288565d8c  zombie/scripting/objects/VehicleScript.class
217ca54caea4e4cedb533c5898ffa4455f7733f1f086277d290a7ae22b4767d4  zombie/scripting/objects/VehicleScript$PhysicsShape.class
e8192f87d88da607abe0293228c84efbd822ed4ac0a331102c030bc3eeaba467  zombie/iso/IsoGridSquare.class
e7ade19e1e6f66450bef2bd37e52b2afccc7377c4e4571d0fa39435ecdb55661  zombie/vehicles/BaseVehicle.class
```

This verifies API-source correspondence, not Kahlua/native acceptance.

## Completed checks

- All 6 Lua sources pass `/opt/homebrew/bin/luac -p`; Python compilation and
  Bash deployment-wrapper syntax pass.
- Existing 26 Lua courier checks pass unchanged.
- 39 vehicle Lua checks pass: deferred world confirmation, unregistered object,
  throw/nil/wrong-type outcomes, claim/receipt interruption, replay protection,
  target/session/expiry/quantity gates, unsupported geometry, footprint rejection
  for unloaded/missing-chunk/interior/no-floor/solid/person/vehicle/water and
  wall/fence/door cases, alternate placement and additional collision offsets.
- All 18 Python tests pass, including capability checks before publication,
  cross-action duplicate protection, validation, receipt identity/location/count
  checks, shared-slot blocking and a real-file Python → fake Lua world → receipt
  round trip with a second process proving no duplicate factory call.
- `./scripts/deploy-steamdeck.sh` completed fixed-prefix preflight and full
  SHA-256 manifest verification: `state=verified`, 4 payload files. Only `common/`
  and `42/` synchronized; configuration, mailbox evidence and saves preserved.
- Post-deployment `ready` observed the old session for Mason Peyton in
  `Sandbox/2026-10-30_00-10-21`, with a stale heartbeat and no vehicle capability.
  No request was submitted to that running session.

Deployed payload hashes:

```text
8b291dec1cbdd6cda6316b1310b0f85f297078b25861d2bd0eb69e6bbc1aa9f1  common/media/lua/client/KnoxCourier.lua
bb13b7714dfaaf630f0174af95f9a9829605f9ff133f9d099774ec4cdd47d02f  common/media/lua/client/KnoxCourierVehicle.lua
2d42932e8e06652414bc9599137579639841b2cba4f27f1bcf7eb1f3eadaecaa  common/media/lua/shared/KnoxCourierProtocol.lua
48822414dedf11e117a1708d456326b182fc933cb3c4ad18d2caf43ee0551584  42/mod.info
```

## Native acceptance still required

1. User manually restarts/loads the updated mod and stands outside a vehicle on
   open outdoor ground. Observe fresh `ready` and `spawn_vehicle` capability;
   verify intended save/player rather than reusing historical identity.
2. User requests a vehicle. Resolve the installed exact script and submit one
   vehicle request, recording its UUID before transport. No unsolicited test
   spawn and no game lifecycle control.
3. Inspect the same UUID until receipt evidence resolves. Only success with
   `spawned=1`, matching type and vehicle IDs/location confirms live creation.
   Never issue another UUID to retry an uncertain spawn.
4. User verifies visible placement and tries entry/driving as appropriate.
   Defaults do not guarantee keys/fuel/drivability. Native item regression,
   modded/oversized vehicles, moving-world hazards and disk persistence/reload/
   crash behavior require separate deliberate acceptance.

The footprint is deliberately conservative, not an exhaustive collision mesh
solver or a guarantee against moving hazards. Cramped areas and unsupported
geometry reject before claiming. The engine may still reject the spawn; an
unconfirmed returned object is uncertain and blocks automatic replay.
