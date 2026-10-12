# Kinect bridge wire protocol v1

The game never links a Kinect SDK. Each Kinect generation gets its own standalone
bridge process that links only its own SDK and streams normalized joints to the
game over loopback UDP. This is why v1 and v2 runtimes never have to coexist.

## Transport

- UDP, IPv4, loopback only (`127.0.0.1`).
- Game binds and listens on port **27015** (configurable).
- Bridge sends to that port. The bridge never needs to be told anything; it is
  fire-and-forget. The game can optionally reply to the bridge's source address.
- The game launches and supervises the bridge process. See "Process lifecycle"
  below.
- One JSON object per datagram, UTF-8, no framing, no newline needed.
- Datagrams must stay under 1200 bytes. The body packet below is ~400 bytes.

## Packets: bridge to game

### hello

Sent once per second while the bridge is alive, including before any body is
seen. This is the whole device-detection mechanism: the game picks its adapter
from the `dev` field and needs no SDK probing of its own.

```json
{
  "t": "hello",
  "proto": 1,
  "dev": "kinect_v1",
  "sdk": "1.8.0",
  "rate": 30,
  "fov": [57.0, 43.0],
  "depth": [640, 480],
  "min_dist": 0.8,
  "max_dist": 4.0,
  "seated": true,
  "bodies": 2
}
```

| Field | Meaning |
| --- | --- |
| `dev` | `kinect_v1`, `kinect_v2`, or `sim`. Selects the game-side adapter. |
| `rate` | Nominal frames per second the bridge will emit. |
| `fov` | Horizontal and vertical field of view in degrees. |
| `depth` | Depth stream resolution, informational. |
| `min_dist` | Minimum practical player distance in metres. v1 ~0.8 (~0.4 in near mode), v2 ~0.5. The calibration screen uses this to word its distance prompt. |
| `seated` | Whether the bridge is running a seated/upper-body tracking mode. |
| `bodies` | Most bodies the bridge can report in `mbody` packets: 6 for Kinect v2, 2 for Kinect v1, the `--players` count for SimBridge (1 by default, 2 with `--intruder`). Sent whether or not `--multi` is on. Bridges older than `mbody` omit it. |

The game must tolerate unknown extra fields and must not require any field other
than `t`, `proto`, and `dev`.

The current Kinect v1 and v2 bridges add `"silhouette":true` to `hello` when
they can send body-index masks. Older bridges and SimBridge omit the field. This helps
the debug overlay distinguish a bridge without mask support from a bridge
whose camera mask has stopped arriving.

### body

Sent at `rate` Hz. Always sent, including when nobody is tracked, so the game can
tell "bridge alive, no player" from "bridge dead".

```json
{
  "t": "body",
  "ts": 1737480000123,
  "tracked": true,
  "bid": 1,
  "j": {
    "head":           [0.02, 0.61, 2.10, 2],
    "torso":          [0.01, 0.18, 2.12, 2],
    "hip_center":     [0.00, 0.00, 2.13, 2],
    "shoulder_left":  [-0.18, 0.45, 2.11, 2],
    "shoulder_right": [0.20, 0.45, 2.11, 2],
    "elbow_left":     [-0.24, 0.18, 2.05, 1],
    "elbow_right":    [0.26, 0.18, 2.05, 2],
    "wrist_left":     [-0.28, 0.02, 1.98, 1],
    "wrist_right":    [0.31, 0.03, 1.97, 2],
    "hand_left":      [-0.30, -0.02, 1.95, 1],
    "hand_right":     [0.33, -0.01, 1.94, 2]
  }
}
```

- `ts` is the bridge's millisecond timestamp. It strictly increases from one
  frame to the next within one bridge session, so no two frames share a `ts`;
  its origin is unspecified. The game rejects a body packet when its
  timestamp is less than or equal to the last accepted body timestamp. A source
  change, clean `bye`, or liveness timeout starts a new timestamp sequence.
- `bid` is the bridge's own body/skeleton id, so the game can notice the tracked
  person changed. The game does not otherwise interpret it.
- Each joint is `[x, y, z, state]`.
  - Metres, sensor camera space. `+X` to the sensor's left-as-viewed (player's
    right), `+Y` up, `+Z` away from the sensor. Both SDKs already use this, so
    neither bridge has to transform coordinates.
  - `state`: `0` not tracked, `1` inferred, `2` tracked. Both SDKs expose exactly
    these three states, so this maps 1:1 on both generations.
- When `tracked` is `false`, `j` is omitted entirely.
- A joint the device cannot supply is omitted from `j`. It is never sent as null.

### silhouette

Kinect v1 and v2 bridges may send a depth-camera foreground mask immediately
after a `body` packet for the same tracked player. This packet is optional;
simulated bridges and older bridges send only body packets. The game must ignore
the mask if its `bid` differs from the current tracked body, or if it is stale.

```json
{"t":"silhouette","ts":1737480000123,"bid":1,"w":64,"h":53,"bits":"...base64..."}
```

- `ts` is the same monotonic millisecond timestamp as the immediately preceding
  body packet. The bridge emits a mask only for a newly received paired body and
  body-index frame. Missing frames are skipped rather than replayed. Kinect v2
  pairs them with a MultiSourceFrameReader; Kinect v1 uses the SDK 1.8
  `AllFramesReady` event for skeleton and depth frames.
- `bid` is the same small, bridge-local stable ID as in the body packet.
- `w` and `h` give the transmitted mask size. Both Kinect bridges offer
  `64x53` (default), `48x40`, and `32x27` through `--mask-size`. Kinect v2
  reduces its 512 x 424 body-index frame to the selected size. Kinect v1 reduces
  the player index carried in the low three bits of its 640 x 480 depth frame.
  SDK 1.8 reports player index 0 for no player and skeleton array slot plus one
  for a player, and the v1 bridge selects the locked skeleton's slot. The v1
  source is 4:3, so a v1 mask cell covers a slightly taller patch of the depth
  image than a v2 cell; both masks still span the full depth field of view. The receiver checks the
  dimensions and packed byte count before using the mask.
- `bits` is base64 of `ceil(w * h / 8)` bytes. For pixel `(x, y)`, let
  `i = y * w + x`. The pixel is set when byte `i >> 3` has bit
  `1 << (i & 7)` set. This is row-major order, least significant bit first.
  The unused high bits of the last byte are zero.
- Pixels refer to the selected body only. They are in the Kinect depth image's
  native left-to-right, top-to-bottom orientation. The receiver can scale this
  image to the playfield. This is a real body-index segmentation from the depth
  sensor, not a shape drawn from joints. Each mask option stays below the
  1200-byte datagram limit.

The mask is for presentation. Both Kinect bridges can refine a tracked hand
joint from the full-resolution depth and body-index frames before writing
`body.j`. The search is bounded: a 10-pixel radius around the mapped joint,
depth within 120 mm of the joint, at least 8 matching pixels, and at most 8 cm
of correction. Kinect v1 maps with the SDK 1.8 `CoordinateMapper` and applies
the refinement after its seated smoothing filter. If the depth sample is
unreliable, the bridge sends the SDK joint position.
The transmitted mask does not drive hand tracking.

### mbody

Sent only when the bridge runs with `--multi`. Without the flag the stream is
hello, body, silhouette, and bye exactly as above.

With `--multi`, each frame still starts with the `body` packet for the locked
body (and its `silhouette`, if any). Right after them the bridge sends one
`mbody` packet per tracked body, the locked body included:

Joints are shortened to two here; a real packet carries all eleven.

```json
{"t":"mbody","ts":1737480000123,"bid":3,"i":0,"n":2,"j":{"head":[0.02,0.61,2.1,2],"hand_right":[0.33,-0.01,1.94,2]}}
{"t":"mbody","ts":1737480000123,"bid":1,"i":1,"n":2,"j":{"head":[-0.61,0.6,2.4,2],"hand_right":[-0.28,0.02,2.25,1]}}
```

- `ts` equals the `ts` of the `body` packet sent in the same frame. That is how
  the game groups the packets of one frame.
- `bid` uses the same small id mapping as `body.bid`. The locked body's `mbody`
  repeats the `body` packet's `bid` and joints exactly.
- `i` is the 0-based index of this packet within the frame and `n` is the
  number of `mbody` packets in the frame. The frame is complete once `i`
  values `0..n-1` have arrived. Order within a frame carries no meaning.
- `j` uses the `body` packet's joint encoding: `[x, y, z, state]`, the eleven
  generic joints, absent joints omitted, state 0/1/2 per joint. An `mbody`
  always describes a tracked body, so it has no `tracked` field and always
  carries `j`.
- When nobody is tracked, the frame carries one marker instead:
  `{"t":"mbody","ts":1737480000123,"n":0}`. It has no `bid`, `i`, or `j`.
- Each `mbody` is one datagram. With all eleven joints and worst-case number
  widths it is about 520 bytes, well under the 1200-byte limit; bodies are
  never packed together.
- Kinect v2 reports up to 6 bodies. Kinect v1 reports only the fully tracked
  skeletons, at most 2; its position-only skeletons have no joints and are not
  sent.
- Silhouettes stay single-body: the `silhouette` packet still describes the
  locked body only.

A receiver that does not know `mbody` ignores it, as it ignores every unknown
packet kind.

### bye

Sent on clean bridge shutdown. The game drops to the fallback adapter at once
instead of waiting for the timeout.

```json
{"t": "bye", "dev": "kinect_v2"}
```

## Packets: game to bridge

Optional. A bridge that ignores these is still compliant.

```json
{"t": "ping"}
{"t": "set_rate", "rate": 30}
{"t": "set_seated", "seated": true}
```

`ping` is answered with `{"t":"pong"}`.

## The eleven generic joints

This is the complete joint vocabulary. It is the intersection of what Kinect v1
and Kinect v2 both track reliably. Nothing outside this list may appear in `j`,
and gameplay code may not ask for anything outside it.

| Generic | Kinect v1 (`Microsoft.Kinect.JointType`) | Kinect v2 (`Microsoft.Kinect.JointType`) |
| --- | --- | --- |
| `head` | `Head` | `Head` |
| `torso` | `Spine` | `SpineMid` |
| `hip_center` | `HipCenter` | `SpineBase` |
| `shoulder_left` | `ShoulderLeft` | `ShoulderLeft` |
| `shoulder_right` | `ShoulderRight` | `ShoulderRight` |
| `elbow_left` | `ElbowLeft` | `ElbowLeft` |
| `elbow_right` | `ElbowRight` | `ElbowRight` |
| `wrist_left` | `WristLeft` | `WristLeft` |
| `wrist_right` | `WristRight` | `WristRight` |
| `hand_left` | `HandLeft` | `HandLeft` |
| `hand_right` | `HandRight` | `HandRight` |

Deliberately excluded and why:

- `Neck`, `HandTipLeft/Right`, `ThumbLeft/Right` are Kinect v2 only.
- `SpineShoulder` (v2) has no v1 equivalent; v1's `SHOULDER_CENTER` sits
  differently. Neither is needed, so neither is sent.
- Hand open/closed state (`HandState`) is Kinect v2 only and has no v1 fallback,
  so it is not in the protocol at all. Dwell replaces it everywhere.
- Legs, knees, ankles, feet exist on both but are useless for seated play.

## Degraded tracking

Kinect v1 skeletal data is noisier and its seated mode drops the lower body. A
bridge must still emit a joint whose `state` is `1` (inferred) rather than
omitting it, so the game can smooth through brief dropouts instead of treating
them as player-lost.

One case matters enough to name. Kinect v1 seated mode solves ten upper-body
joints and leaves `Spine` and `HipCenter` genuinely not tracked. Since the game
requires `head`, `torso`, and one hand at `state >= 1` before it calls a player
tracked, a v1 bridge that simply forwarded those two as not-tracked would never
let a seated player play at all. The v1 bridge therefore estimates both from
shoulder width and marks them **inferred**, and a real tracked reading always
wins over the estimate.

The game treats the player as tracked when `tracked` is true and at least
`head`, `torso`, and one hand are present with `state >= 1`.
The receiver ignores joints marked `0`. It moves an inferred joint only 20%
toward the new reading and keeps its `state` as `1`. The game interpolates
consecutive tracked joints across one 33 ms render interval. It does not
extrapolate beyond the newest body sample. `UTFKctInputManager` then applies a One
Euro filter to tracked joints. It holds the last trusted position for an
inferred joint and uses only tracked hands for Energy Slice blades.

## Timeouts

- No datagram of any kind for **2.0 s**: the bridge is considered dead, the game
  falls back to the next available adapter and emits `player_lost`.
- `hello` from a different `dev` than the active one: the game switches adapters.
  A live sensor always wins over the mouse/keyboard fallback.

## Process lifecycle

The game starts the bridge itself. `UTFKctInputManager` creates a supervisor
(`addons/utfpr_kinect/core/bridge_supervisor.gd`) that launches one bridge process, reads its
stderr, and restarts it when it fails. Nobody has to start a bridge by hand.

The supervisor judges liveness from the datagram counter of the game's UDP
receiver, so the wire protocol above is unchanged. It treats a bridge as failed
in three cases:

- The process exits. The debug overlay shows the exit code.
- The process runs but sends nothing for 3 s after it has streamed. The
  supervisor kills it.
- The process sends nothing within 8 s of launch. The v2 bridge spends up to
  5 s waiting for a sensor before it gives up, so the window is longer than
  that.

After a failure the supervisor waits 1, 2, 4, 8, and then 15 s between attempts.
Twenty seconds of streaming without trouble resets the wait to 1 s. The
supervisor keeps retrying at 15 s for as long as the game runs, so a sensor
plugged in mid-session gets picked up.

Before its first launch the supervisor listens for 1.2 s. If datagrams already
arrive, someone else started a bridge. The supervisor adopts it and leaves it
running. It launches its own only once the adopted bridge has been silent for
3 s.

The supervisor records the PID of each bridge it starts in `user://bridge.cfg`.
If the game crashes and a recorded bridge survives, the next start kills it,
but only when that PID still belongs to a process with the same image name.
Windows reuses PIDs, and the check keeps the game from killing an unrelated
program.

Every bridge accepts three supervisor flags:

| Flag | Effect |
| --- | --- |
| `--parent-pid <n>` | The bridge exits cleanly, sending `bye`, once process `n` is gone. The game passes its own PID. |
| `--stdin-control` | A `stop` line on stdin, or stdin closing, makes the bridge exit cleanly with `bye`. |
| `--verbose` | One stats line per second on stderr: body and mask packets per second, the locked body id, total datagrams, and mbody packets per second when `--multi` is on. |

The game opts into the multi-body stream with one more flag, also accepted by
every bridge:

| Flag | Effect |
| --- | --- |
| `--multi` | Send `mbody` packets as described above. Off by default. |

A bridge built before `--multi` existed rejects it as an unknown argument and
exits with code 2 before sending anything. The supervisor then retries the same
bridge once without the flag and keeps it single-body for the session.

On quit the game writes `stop` to the bridge's stdin, waits up to 0.6 s, and
kills the bridge if it is still running. If the game itself is killed, the pipe
closes and the parent process disappears, so the bridge exits within about
0.5 s on its own.

The supervisor stays off in a headless run unless the command line has
`--bridge`. Test suites therefore never start a bridge by accident.
