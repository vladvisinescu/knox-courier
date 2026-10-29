# COD-205 — vehicle delivery validation, 2026-10-30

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
