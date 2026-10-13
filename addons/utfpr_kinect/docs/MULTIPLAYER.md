# Multiplayer foundation

Status: the receiver and UTFKctInputManager are wired behind an opt-in switch (F11,
`--multiplayer`, or `set_multiplayer_enabled`). It is off by default, and with
it off nothing changes for single-player play. Players take seats in the Play
together lobby, reached from Energy Slice's title screen. Seated players each
get their own menu cursor. Energy Slice gameplay still follows one player, the
lowest seat.
This page says what exists, what is missing, and the order to connect it.

## Play together lobby

`addons/utfpr_kinect/ui/lobby.tscn` with `addons/utfpr_kinect/ui/lobby.gd` (`UTFKctPlayLobby`). Energy Slice's title
card has a Play together button that calls `SceneManager.open_lobby()`. The
lobby itself never changes scenes. Start and Back close the lobby session and
emit `closed(start)`, and `SceneManager.connect_screen()` sends both back to
Energy Slice.

The lobby asks for one seat at a time, always the lowest free one: "Player 1,
raise your hand", then "Player 2, ..." up to the seats the sensor allows
(6 on Kinect v2, 2 on v1, 1 with the mouse). The roster seats a player who
holds a raised hand for 600 ms. Two players raising at once both get seats and
the prompt moves past them. A seat whose player walks away stays reserved for
the roster's 1.5 s grace time and shows "Come back". After that the seat is
free and the prompt returns to it, so if Player 1 leaves the lobby asks for
Player 1 again.

Each seat has a card with the slot colour, a `P1` badge, "Player 1" and a
state word (free, joined, come back). The badge text carries identity, so no
one has to tell colours apart. The seat being asked for has a yellow border
and the prompt repeats its badge.

Every prompt is spoken through the `UTFKctHost.play_instruction()` hook with
the words on screen (`lobby_intro`, `lobby_raise_p1`..`p6`,
`lobby_joined_p1`..`p6`, `lobby_ready`, `lobby_full`).
`UTFKctHost.NARRATION_KEYS` maps each id to the key the lobby shows. A host
sets the hook to speak them; Energy Slice's `AudioManager` does.
Its narration queue never interrupts, so the lobby calls
`UTFKctHost.stop_instruction()` before
a newer announcement. The voice never asks for a seat that is already gone.
A new player hears "Hello, Player 1!", the Start hint once, then the next
prompt.

Start (primary tile) is enabled once one seat is taken; any seated player can
hold it. Back (nav tile) and Escape leave. No tile sits in the top 15% of the
screen; the header grows on screens taller than 16:9 to keep it that way.

States the screen handles:

- **Sensor starting.** While no source is active, or the bridge supervisor is
  `probing`, `starting` or `stopping`, the prompt says the camera is getting
  ready and nothing is spoken. Turning multiplayer on restarts a bridge the
  game launched, so this shows for a moment on entry.
- **Mouse.** The mouse tracks one body, so the lobby has one seat. Holding the
  left mouse button raises the synthetic body's left hand above its head, and
  the normal `raise_hand` hold seats Player 1. The pointing hand never counts
  as raised, wherever the pointer is. The hint says so. It shows only when the
  roster reads the mouse (`get_roster_source()`), not while the mouse
  overrides a Kinect.
- **Full.** No prompt badge; the line says everyone is here and to hold Start.

The session (`UTFKctInputManager.open_lobby_session` / `close_lobby_session`):

- Opening turns multiplayer on for this run only, remembers the previous
  value, and opens the join gate.
- Start closes the gate, keeps the seats and multiplayer, and opens Energy
  Slice.
- Back closes the gate, frees every seat, restores the previous multiplayer
  value, and opens Energy Slice.
- Leaving the scene any other way while the session is open counts as Start.
- The lobby never writes the bridge config file. Seats never survive a restart.
  Reopening the lobby keeps the current seats and greets nobody twice.

Joins only happen while the lobby is open. With multiplayer turned on through
F11 or `--multiplayer`, seated players still keep, re-find and lose their
seats anywhere, but a new body can only join in the lobby, or with
`--accept-joins` for development.

## Per-player pointers

Menus loop over `UTFKctInputManager.get_pointer_ids()`. Without seated players that
is `[&"left", &"right"]`, the single-player hands. With at least one seat
taken it is each seated player's pointers in slot order, and spectators get
none. `get_hand_ids()` stays `[left, right]` for gameplay and calibration.
During Energy Slice play only the lead player's pointer can press pause, since
the other players have no cursor on screen then.

There are two cursor modes. The `acc_cursors` settings tile (shown only with
multiplayer on) switches them and saves the choice as `[multiplayer]
cursor_mode`. `--cursor-mode=follow|both_hands` overrides it for one run and is
never saved.

- `follow` (default): one pointer per player (`&"p1"`..`&"p6"`). It follows
  one hand and switches only after that hand has been unable to point for
  0.4 s while the other can.
- `both_hands`: two pointers per player (`&"pN_left"`, `&"pN_right"`).

Seat pointers draw in the slot colour with a `P1` badge (`addons/utfpr_kinect/ui/cursor.gd`).
Energy Slice adds those cursors over its menus while players are seated and
removes them when a round starts, so they never cover targets. UTFKctDwellTile's
rules apply unchanged: the first pointer to charge a tile owns it, others only
highlight it, and another pointer takes over when the owner leaves.

The lowest occupied seat is the lead. While players are seated the lead's body
feeds the single-player pipeline, so Energy Slice and every `get_hand_*` call
follow the lead. When the lead leaves, the next seat becomes lead.

## What exists

`addons/utfpr_kinect/core/multiplayer/player_slot.gd` (`UTFKctPlayerSlot`) is one seat. It holds:

- a fixed index, an Okabe-Ito colour and a `P1`..`P6` label
- the bound bridge body id and that body's latest `UTFKctPlayerInputState`
- status `EMPTY`, `ACTIVE` or `LOST`, plus `joined_ms`, `last_seen_ms`,
  `lost_since_ms`, `left_ms` and a `rebind_count`
- its own `hand_motion_filter.gd` per joint through `filter_point()`, reset on
  join, leave and whenever the slot moves to a new body id
- an optional `UTFKctAccessibilityProfile`. `resolve_profile(shared)` returns the
  slot's own profile or the shared one. `normalize_joint(id, shared)` calls
  `UTFKctAccessibilityProfile.normalize_joint` on that profile, the same code
  `UTFKctAccessibilityManager.normalize_joint` runs.

`addons/utfpr_kinect/core/multiplayer/player_roster.gd` (`UTFKctPlayerRoster`) turns a list of bodies
into stable slots. Call `update(bodies, now_ms)` once per frame with every
tracked `UTFKctPlayerInputState` and any monotonic clock. It reads no autoload, no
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

    Godot --headless --path . -s res://addons/utfpr_kinect/tests/test_multiplayer.gd

## What the bridges send today

By default, one body. All three bridges collect every tracked body as a
candidate, pass them through `BodyLock` in `addons/utfpr_kinect/bridge/Shared/BridgeCore.cs`, and
emit a single `body` packet for the locked id.

With `--multi`, every body. After the locked body's `body` packet (and its
silhouette), each bridge sends one `mbody` packet per tracked body, the locked
one included, all with the body packet's `ts`. A frame with nobody tracked
carries a single `{"t":"mbody","ts":...,"n":0}` marker. `BridgeCore.cs` builds
these packets for all three bridges, and `addons/utfpr_kinect/docs/PROTOCOL.md` specifies them.
Frame timestamps now strictly increase, so two frames never share a `ts`.

- Kinect v2 (`KinectV2Bridge/Program.cs`) reads all 6 bodies from
  `GetAndRefreshBodyData` and maps each 64-bit `TrackingId` to a small `bid`.
  With `--multi` it sends up to 6 `mbody` packets per frame. `hello.bodies`
  is 6.
- Kinect v1 (`KinectV1Bridge/Program.cs`) copies all skeletons. The SDK tracks
  joints for 2 of them and only positions for the rest, so `--multi` sends at
  most 2 `mbody` packets. Two players is the real v1 limit. `hello.bodies` is 2.
- SimBridge simulates one player and an optional intruder with `bid` 2 by
  default. `--players N` (1 to 6) runs a scripted roster instead: a raised
  hand, two players crossing with their ids kept, an occlusion and an exit
  that both return under new bids. `addons/utfpr_kinect/bridge/README.md` lists the timings.
  `hello.bodies` is N.
- Silhouettes stay single-body. The mask still describes the locked body.

Every `hello` now carries `bodies`, with or without `--multi`.

The sensor bridges' `--multi` path compiles but has not run against a sensor.
SimBridge's stream is checked on the wire by `addons/utfpr_kinect/bridge/Tests/MultiBodyWire`.

On the game side, `body` packets still drive the single-player path, and the
`mbody` receiver is in `addons/utfpr_kinect/core/adapters/kinect_bridge_adapter.gd`. A receiver
without it ignores `mbody` like any unknown packet kind.

## Bridge and protocol changes needed

These stay compatible with the v1 wire format because the game already ignores
packet kinds it does not know.

1. Done. Add a `--multi` flag to each bridge. The locked body keeps going out
   as today's `body` packet, so single-player builds see no change.
2. Done. After it, send one `mbody` packet per tracked body, including the
   locked one, with the same `ts`:
   `{"t":"mbody","ts":...,"bid":3,"i":0,"n":2,"j":{...}}`. `i` and `n` let the
   game know when a frame is complete. One packet per body keeps each datagram
   under the 1200 byte limit, which six bodies in one packet would break. The
   largest `mbody` measures about 520 bytes.
3. Done. Add `"bodies": 6` (v2) or `"bodies": 2` (v1) to `hello` so the game
   can cap `max_players` from the device. SimBridge sends its `--players`
   count.
4. Not done. Silhouettes are per player. Kinect v2 body-index pixels and
   Kinect v1 depth player index already say which body each pixel belongs to.
   A multi mask would send a `bid` per mask, or 3 bits per pixel for one
   combined mask.
5. Done. SimBridge needs a `--players N` option with scripted crossing and
   occlusion, so the roster can be tested end to end without a sensor.
6. Done. Document the packet in `addons/utfpr_kinect/docs/PROTOCOL.md` when the bridges ship it.

## Game integration points

- **Receiver. Done.** `SharedReceiver` assembles `mbody` packets per `ts` and
  commits a frame only when all `n` arrive. An incomplete frame is dropped when
  a newer `ts` starts, and packets at or below the last committed `ts` count
  as stale. Each body id has its own `BodyTrack` with its own previous joints,
  interpolation and inferred-joint blending, so histories never mix. A track
  is dropped when its body leaves a frame. `get_all_player_states()` returns
  the latest multi frame while it is under 250 ms old, and falls back to the
  locked `body` otherwise, so a bridge without `--multi` still gives one
  player. `get_max_bodies()` reads `hello.bodies`, clamped to 1..8, and is 1
  when absent. The mouse adapter returns its one state. The `body` path is
  untouched. Tests: `tests/test_multiplayer_receiver.gd`.
- **UTFKctInputManager. Done.** It owns one `UTFKctPlayerRoster`, fed at the end of each
  `_process` only while multiplayer is on. `_state` and every existing call
  still follow the locked body, and the roster gets separate state objects.
  API: `get_roster()`, `set_multiplayer_enabled()`, `set_join_mode()`,
  `cycle_join_mode()`, `set_max_players()` (capped by `get_device_max_bodies()`),
  and the `roster_*`, `multiplayer_changed` and `join_mode_changed` signals.
  The flag and join mode persist in `[multiplayer]` of the bridge config file
  (`utfpr_kinect/storage/bridge_config_path`, `user://bridge.cfg` in this
  game). Before a save exists, `utfpr_kinect/multiplayer/join_mode`,
  `cursor_mode`, and `max_players` give the starting values.
  F11 and Shift+F11 each write only their own key, so a `--join-mode=` or
  `--multiplayer` override on the command line stays a one-run override.
  The supervisor relaunches an owned bridge with `--multi`, plus
  `--players N` for SimBridge (`--bridge-players=N`). A bridge built before
  multiplayer exits with code 2 on `--multi`. When a bridge launched with
  `--multi` exits before streaming, the supervisor logs it and retries that
  variant once without the flag. If the retry streams, that bridge stays
  single-body for the session and the overlay says so. If it fails too, the
  flag was not the cause and the next launch tries `--multi` again. The debug
  overlay shows every slot and each waiting body's join progress.
- **Calibration.** `UTFKctAccessibilityManager` holds one profile and records
  calibration from the per-hand offsets it observes on the locked body. Normalizing against any profile is
  already one call, `UTFKctAccessibilityProfile.normalize_joint(state, id)`. What
  per-player calibration still needs is a capture that reads a chosen slot's
  state. Saving
  profiles per player needs an identity that survives a session, which the
  sensor does not give. A "who is playing" picker at join time is the simple
  answer.
- **Filters.** `UTFKctPlayerSlot.filter_point` replaces the single cursor filter per
  player. Smoothing strength comes from the resolved profile.
- **UI. Menus done.** One cursor per seated player in the slot colour with a
  `P1` badge, and the Play together lobby above. Dwell targets record which
  pointer holds them, so two players cannot finish one hold together. The
  lobby shows the furthest join hold as a bar under its prompt. Still open: a
  join ring over each waiting body, and a "step back in" prompt during play.
- **Accessibility. Second route done.** Raising a hand above the head is hard
  for some players. `stand_still` joins a body that stays inside the play area
  (1.0 to 3.5 m from the sensor, within 1 m of centre) without its root moving
  more than 12 cm for 2 s, which works seated or in a wheelchair. Stillness
  alone would also seat someone resting on the sofa, so the body must hold a
  sensor-tracked hand out at least 15 cm in front of the torso and 15 cm above
  the hip for the whole hold. The timer only runs while a seat is free. A
  still body never queues for a full roster, and when a seat frees it earns
  the full 2 s from zero. A raised hand still queues, because nobody raises a
  hand by accident.
  UTFKctInputManager defaults to `raise_hand`. `stand_still` and `either` (first
  route to finish wins) are explicit choices: Shift+F11 in the debug overlay,
  `--join-mode=`, or `join_mode` in `[multiplayer]`. Still open: a join button
  a helper can press for someone else.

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
- The roster keeps the caller's `UTFKctPlayerInputState` objects rather than copying
  them, which is fine while adapters build a fresh state each frame.
- The lobby always says "raise your hand". With `join_mode` set to
  `stand_still` the roster seats a player who holds a hand out in front, and
  the prompt does not say that yet.
- Energy Slice plays with the lead seat only. Other seated players can use
  the menus but do not slice.

Tests: `tests/test_lobby.gd` drives the lobby with synthetic bodies through
UTFKctInputManager's test hooks: seating order, simultaneous joins, leave and
re-prompt, narration order, the session's Start and Back, the sensor wait,
the top-15% rule at three screen shapes, and Energy Slice's title button and
cursor layer.
