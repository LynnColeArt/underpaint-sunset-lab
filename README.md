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
Reset restores Apricot Bay.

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
| Sky | Static gradient |
| Sun and halo | Animated |
| Clouds | Animated |
| Far peaks | Static ridge |
| Headlands | Static silhouette |
| Sea | Animated |
| Light on water | Animated reflection |
| Birds | Animated flock |

The native project contains independently editable raster layers and cels.
The lab embeds the recipe in `sunset-lab/scene.json` inside the initial archive.
Changes in the lab require another export. Keep the original archive for
the recipe because Underpaint may omit custom entries on resave.

The canvas is 640 × 360. A loop has 48 distinct poses over 2–12 seconds on
a 24 fps timeline. At six seconds each pose holds for three frames. Export
buffers five cel books in memory, about 211 MiB before compression overhead.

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
   Pose numbers run from 0 to 47.
4. Find the destination ID with `sunset_sessions`.
5. Call `sunset_export` with `session_id` and optionally `expected_revision`.
   Check the returned path, tab and warning. Omit the session ID for disk only.

See [tool schemas](src/tools.json) for parameter bounds.

## Verification

```sh
zig build test --summary all
zig build
UNDERPAINT_BIN=/path/to/underpaint xvfb-run -a tests/live.sh
```

The live test needs Bash, jq, ImageMagick and Xvfb. It uses an isolated
runtime directory, checks that tab 1 stays active while tab 2 receives the
layered animation, and compares the two compositors at poses 0 and 12.
The default Underpaint binary is ../goober/zig-out/bin/underpaint.
