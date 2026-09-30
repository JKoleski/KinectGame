# Multiplayer foundation

Status: standalone and tested, not wired into the game. Nothing in the running
game creates a roster yet, and the bridges still send one body. This page says
what exists, what is missing, and the order to connect it.

## What exists

`input/multiplayer/player_slot.gd` (`PlayerSlot`) is one seat. It holds:

- a fixed index, an Okabe-Ito colour and a `P1`..`P6` label
- the bound bridge body id and that body's latest `PlayerInputState`
- status `EMPTY`, `ACTIVE` or `LOST`, plus `joined_ms`, `last_seen_ms`,
  `lost_since_ms`, `left_ms` and a `rebind_count`
- its own `hand_motion_filter.gd` per joint through `filter_point()`, reset on
  join, leave and whenever the slot moves to a new body id
- an optional `AccessibilityProfile`. `resolve_profile(shared)` returns the
  slot's own profile or the shared one. `normalize_joint(id, shared)` uses the
  same shoulder-relative maths as `AccessibilityManager.normalize_joint`.

`input/multiplayer/player_roster.gd` (`PlayerRoster`) turns a list of bodies
into stable slots. Call `update(bodies, now_ms)` once per frame with every
tracked `PlayerInputState` and any monotonic clock. It reads no autoload, no
socket and no wall time, so tests drive it frame by frame.

Each frame it:

1. Keeps every slot whose body id is still present. Both SDKs keep an id
   through a cross, so crossing players never swap seats.
2. Lets a slot whose id vanished take the nearest unclaimed body within
   `reacquire_radius_m` (0.45 m on the floor plane) of where it was last seen.
   Kinect issues a new id after a full occlusion, and this keeps the seat.
   Nearest pairs are matched first, so two players lost together get sorted
   back correctly.
3. Holds a missing slot as `LOST` for `leave_grace_ms` (1500 ms, the same as
   the bridge `BodyLock`), then frees it.
4. Treats every other body as a join candidate. With `require_join_gesture`
   the player holds a sensor-tracked hand at least 5 cm above the head for
   `join_hold_ms` (600 ms). Inferred hands never count. The joiner takes the
   lowest free slot. When the roster is full the candidate waits and joins the
   moment a seat frees.

Signals fire after the frame resolves: `player_joined`, `player_left`,
`slot_changed(slot, old_body_id)`, `player_lost` and `player_restored`.
`get_join_progress()` returns body id to 0..1 for a join ring.
`set_max_players()` clamps to 1..6 and evicts the highest seats first.

`tests/test_multiplayer.gd` covers joining, gesture reset, ignored bodies,
crossing, occlusion with a new id, two simultaneous losses, grace and leave,
rejoin, a far newcomer, the player cap, resizing, profile fallback and filter
isolation. Run it with:

    Godot --headless --path . -s tests/test_multiplayer.gd

## What the bridges send today

One body. All three bridges collect every tracked body as a candidate, pass
them through `BodyLock` in `bridge/Shared/BridgeCore.cs`, and emit a single
`body` packet for the locked id.

- Kinect v2 (`KinectV2Bridge/Program.cs`) reads all 6 bodies from
  `GetAndRefreshBodyData` and maps each 64-bit `TrackingId` to a small `bid`.
  The data for six players is already in the process.
- Kinect v1 (`KinectV1Bridge/Program.cs`) copies all skeletons. The SDK tracks
  joints for 2 of them and only positions for the rest. Two players is the
  real v1 limit.
- SimBridge simulates one player and an optional intruder with `bid` 2.

The game side follows one body too. `KinectBridgeAdapter.SharedReceiver`
stores one `body_id` and one joint dictionary. It drops any `body` packet whose
`ts` is not newer than the last one, so extra bodies sent as plain `body`
packets in the same frame would be discarded.

## Bridge and protocol changes needed

These stay compatible with the v1 wire format because the game already ignores
packet kinds it does not know.

1. Add a `--multi` flag to each bridge. The locked body keeps going out as
   today's `body` packet, so single-player builds see no change.
2. After it, send one `mbody` packet per tracked body, including the locked
   one, with the same `ts`:
   `{"t":"mbody","ts":...,"bid":3,"i":0,"n":2,"j":{...}}`. `i` and `n` let the
   game know when a frame is complete. One packet per body keeps each datagram
   under the 1200 byte limit, which six bodies in one packet would break.
3. Add `"bodies": 6` (v2) or `"bodies": 2` (v1) to `hello` so the game can
   cap `max_players` from the device.
4. Silhouettes are per player. Kinect v2 body-index pixels and Kinect v1 depth
   player index already say which body each pixel belongs to. A multi mask
   would send a `bid` per mask, or 3 bits per pixel for one combined mask.
5. SimBridge needs a `--players N` option with scripted crossing and
   occlusion, so the roster can be tested end to end without a sensor.
6. Document the packet in `docs/PROTOCOL.md` when the bridges ship it.

## Game integration points

- **Receiver.** Give `SharedReceiver` a per-frame table of `mbody` states
  keyed by `ts`, and a `get_all_player_states() -> Array[PlayerInputState]` on
  `KinectBridgeAdapter`. The mouse adapter can return its one state so the
  roster works on a desk. Interpolation and inferred-joint blending keep one
  set of previous joints today. They need a per-body record, or one player's
  history will blend into another's.
- **InputManager.** Own one `PlayerRoster`. Feed it each frame after polling.
  Keep the current single `_state` as "slot 0, or the locked body when no
  roster is active", so menus and the existing Energy Slice keep working
  untouched. Expose `get_roster()` and forward the roster signals.
- **Calibration.** `AccessibilityManager` holds one profile and records
  calibration from its last seen state. For per-player calibration it needs a
  `normalize_joint_with(state, id, profile)` that takes the profile as an
  argument, and calibration capture that reads a chosen slot's state. Saving
  profiles per player needs an identity that survives a session, which the
  sensor does not give. A "who is playing" picker at join time is the simple
  answer.
- **Filters.** `PlayerSlot.filter_point` replaces the single cursor filter per
  player. Smoothing strength comes from the resolved profile.
- **UI.** One cursor per active slot in the slot colour with its label drawn
  next to it, since colour alone is not enough. A join ring from
  `get_join_progress()` over each waiting body. A "step back in" prompt on
  `player_lost`. Dwell targets must record which slot is dwelling, so two
  players cannot finish one hold together.
- **Accessibility.** Raising a hand above the head is hard for some players.
  Before shipping, add a second join route: a seated "hold both hands out" pose,
  or a join button the first player or a helper can press for someone else.

## Energy Slice ideas

- Co-op: shared score and one shared city battery. Each player's cuts count
  with their own colour so the recap shows who helped where.
- Split lanes: the playfield splits left and right by slot. Items spawn per
  lane so a player with a small reach is never out-competed for targets.
- Versus: same spawns, separate scores. Keep it opt-in, since the game's
  audience also includes players who move very differently from each other.

## Known limits

- Re-acquire uses position only. A newcomer who steps into a lost player's
  spot inside the grace period takes that seat. Shorter grace or requiring
  the join gesture for rebinding after a long loss would tighten this.
- The roster keeps the caller's `PlayerInputState` objects rather than copying
  them, which is fine while adapters build a fresh state each frame.
- `PlayerSlot.normalize_joint` duplicates the maths in `AccessibilityManager`.
  When that manager gains a profile-taking variant, the slot should call it.
