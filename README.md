# Sunset Lab

A native Zig sunset instrument for Underpaint. The desktop and MCP share a
deterministic renderer, a playback clock and one editable scene.

![The Apricot Bay study playing in Sunset Lab](docs/studio.png)

## Run

On Linux with X11 or XWayland, use Zig 0.16.0, pkg-config and development
headers for X11, Cairo, libpng and zlib.

```sh
zig build
zig-out/bin/sunset-lab
```

Choose a color study, click Seed to change the landscape, then adjust the
sun, clouds, peaks, water, birds and motion. Space toggles playback. Drag the
time bar to hold a pose. Tab selects a slider and arrow keys adjust it.
Playback stops at twilight. Use Replay or press Space at the end to start
again. Each launch, Seed click and Reset draws a fresh random seed.
Reset restores the Apricot Bay controls. Replay keeps the current seed.

Pan and tilt set horizontal and vertical camera travel. Center both for a
stationary viewpoint and set End zoom to 100%. Zoom out to 60% or push in
to 180%. The camera accelerates and decelerates smoothly, with stronger
parallax on the near shore. Sun drift controls horizontal solar movement.
Set Sailboats to 1–5 to include a fleet. At dusk the mast lights turn on.

## Send a scene to Underpaint

Start Underpaint before opening the lab. The session button beside Export
layers cycles through discovered sessions and refreshes discovery. One
running session is selected automatically at launch. With multiple sessions,
choose the destination explicitly.

Export layers writes a fresh project to `~/Pictures/Sunset Lab` and loads it
in a new background tab of the chosen session. Switch to that tab and play
the timeline. Loading is guarded by the new document's identity and revision.
If no session is connected, the project remains available locally.
To save directly to a new file, use `zig-out/bin/sunset-lab render study.underpaint`.

| Layer, bottom to top | Content |
| --- | --- |
| Sky | Gradient fading to night |
| Sun and halo | Animated |
| Clouds | Animated |
| Far peaks | Distant ridge |
| Headlands | Near silhouette |
| Sea | Animated |
| Light on water | Animated reflection |
| Birds | Flying flock with wingbeats |
| Sailboats | Optional fleet with wakes and mast lights |

The native project contains independently editable raster layers and cels.
The lab embeds the recipe in `sunset-lab/scene.json` inside the initial archive.
Changes in the lab require another export. Keep the original archive for
the recipe because Underpaint may omit custom entries on resave.

The canvas is 640 × 360. A one-way shot lasts 2–24 seconds and uses up to
96 distinct poses at 24 timeline frames per second. The default 12 seconds
holds each pose for three frames. Each layer's cels are compressed as they
are drawn. Underpaint expands them in memory when loaded, so a full
nine-layer shot needs about 760 MiB for the cels alone.

## MCP

Register the absolute binary path with the argument `mcp` as a stdio server.
No display is needed to run the server. Set `SUNSET_LAB_HOME` to an absolute
directory to isolate a scene or choose another output location. Desktop
and server processes need the same directory to edit together.

1. Read `sunset_scene` for current settings and revision.
2. Use `sunset_set` with a partial update such as
   `{"palette":1,"birds":8,"playing":false,"frame":12}`. Include
   `expected_revision` when editing collaboratively. On conflict, reread.
3. Inspect `sunset_preview` with `{"frame":12}` for a PNG without seeking.
   Pose numbers run from 0 to min(95, seconds × 24 − 1). Use
   `{"frame":0,"playing":true}` to replay. Set `randomize` to true for a
   new seed, or supply an explicit seed for reproducible output.
   A shot with two sailboats and a gentle push can use
   `{"boats":2,"pan":65,"tilt":53,"zoom":115,"seconds":12}`.
4. Find the destination ID with `sunset_sessions`.
5. Call `sunset_export` with `session_id` and optionally `expected_revision`.
   Check the returned path, tab and warning. Omit the session ID for disk only.

See [tool schemas](src/tools.json) for parameter bounds.

## Verification

```sh
zig build test --summary all
tests/playback.sh
zig build
UNDERPAINT_BIN=/path/to/underpaint xvfb-run -a tests/live.sh
```

The live test needs Bash, jq, ImageMagick and Xvfb. It uses an isolated
runtime directory, checks that tab 1 stays active while tab 2 receives the
layered animation, and compares the two compositors at poses 0, 12 and 95 with boats enabled.
The default Underpaint binary is ../goober/zig-out/bin/underpaint.
