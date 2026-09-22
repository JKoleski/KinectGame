# Kinect bridge wire protocol v1

The game never links a Kinect SDK. Each Kinect generation gets its own standalone
bridge process that links only its own SDK and streams normalized joints to the
game over loopback UDP. This is why v1 and v2 runtimes never have to coexist.

## Transport

- UDP, IPv4, loopback only (`127.0.0.1`).
- Game binds and listens on port **27015** (configurable).
- Bridge sends to that port. The bridge never needs to be told anything; it is
  fire-and-forget. The game can optionally reply to the bridge's source address.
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
  "seated": true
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

The game must tolerate unknown extra fields and must not require any field other
than `t`, `proto`, and `dev`.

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

- `ts` is the bridge's millisecond timestamp. Monotonic, origin unspecified. The
  game uses it only for deltas and for dropping out-of-order datagrams.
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

## Timeouts

- No datagram of any kind for **2.0 s**: the bridge is considered dead, the game
  falls back to the next available adapter and emits `player_lost`.
- `hello` from a different `dev` than the active one: the game switches adapters.
  A live sensor always wins over the mouse/keyboard fallback.
