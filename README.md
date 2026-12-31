# Underpaint Sunset Lab

Compose a sunset, direct the camera, and take the scene apart in Underpaint.

<p align="center">
  <img src="docs/last-crossing.webp" width="640" alt="Two sailboats cross a mountain bay as the sun sinks, birds fly out of view and mast lights come on.">
  <br>
  <em>Last Crossing · seed 713 · 12 seconds · nine layers</em>
</p>

[Watch the 43-second walkthrough](docs/walkthrough.mp4) · [Build the lab](#build-the-lab) · [Connect an MCP client](#connect-an-mcp-client) · [MIT license](LICENSE)

Sunset Lab is a small procedural animation studio written in Zig. Drag the sun across the sky and its reflection follows. Lower the ridges to open the bay. Add a few sailboats and watch their mast lights come on at dusk.

You can run the lab on its own. If you have Underpaint open, **Export layers** sends the shot to a new tab with the sky, water, flock and other elements on separate tracks. A person at the desktop and an agent using the Model Context Protocol (MCP) can work on the same scene.

![Sunset Lab showing the camera controls, timeline and four color studies](docs/studio.png)

## Build the lab

Tested on Linux with Zig **0.16.0**. The desktop uses X11 or XWayland. Install Zig separately and make sure `zig` is on your PATH. On Debian or Ubuntu, install the development libraries with

```sh
sudo apt install pkg-config libx11-dev libcairo2-dev libpng-dev zlib1g-dev
gh repo clone LynnColeArt/underpaint-sunset-lab
cd underpaint-sunset-lab
zig build
./zig-out/bin/sunset-lab
```

The clone command uses GitHub CLI. You can also [download the source](https://github.com/LynnColeArt/underpaint-sunset-lab/archive/refs/heads/main.zip) and run the last two commands from the extracted directory.

## Direct your first shot

1. **Find a shoreline.** Click **Seed** to roll a new landscape. Try Apricot Bay, Blue Hour, Rose Quartz and Golden Isles on the same terrain.
2. **Set the light.** Drag the time bar to pause. Increase Sun size and adjust the Reflection slider. Change Waves to break the light into ripples.
3. **Give the scene some life.** Set Sailboats to 2 and adjust Birds. Both can go to zero.
4. **Frame the ending.** Scrub near the end, then adjust Pan, Tilt and End zoom. Nearby headlands move faster than distant peaks. For a fixed camera, center Pan and Tilt and set End zoom to 100%.
5. **Press Replay.** The sun sets, the flock leaves and the shot holds at twilight. Only the web preview above repeats automatically.

Space toggles playback or restarts a finished shot. Tab selects a slider and the arrow keys adjust it. Replay keeps the seed. Launching the desktop, clicking Seed or choosing Reset draws a fresh seed. Reset also restores the default controls.

## Take it into Underpaint

Start a compatible Underpaint desktop with live MCP enabled. The lab selects a single detected session automatically. Click the session control beside **Export layers** to refresh or cycle through multiple sessions.

Export saves a new `.underpaint` file in `~/Pictures/Sunset Lab` and opens it in a **background tab** of the chosen session. Select that tab to play or edit the animation. The lab checks the new document’s identity and revision before loading. The local copy remains available if the connection drops.

| From back to front | What you can edit separately |
| --- | --- |
| Sky | The gradient from daylight to twilight |
| Sun and halo | The sinking disc and its glow |
| Clouds | Drifting cloud cover |
| Far peaks | The distant mountain ridge |
| Headlands | The near shore |
| Sea | The moving surface |
| Light on water | The reflected sunlight |
| Birds | The flock and its wingbeats |
| Sailboats | Optional ninth layer with sails, wakes and lights |

The layers contain raster cels. To change the procedural settings, revise the shot in the lab and export again. The original archive includes the recipe at `sunset-lab/scene.json`. Keep that archive if you need the recipe later, as Underpaint may omit custom entries when saving.

**Output limits.** The canvas is 640 × 360. Shots run for 2–24 seconds with up to 96 distinct poses on a 24 fps timeline. The default 12-second shot holds each pose for three frames. A nine-layer project with 96 poses needs about 760 MiB for the expanded cels alone in Underpaint.

For a local export without a running desktop, choose a filename that does not already exist.

```sh
./zig-out/bin/sunset-lab render study.underpaint
```

## Connect an MCP client

Register the absolute path to the executable with the argument `mcp` as a stdio server. For example, in Codex CLI run

```sh
codex mcp add sunset-lab -- "$PWD/zig-out/bin/sunset-lab" mcp
```

The server works headlessly. By default it shares the desktop’s scene in `~/Pictures/Sunset Lab/scene.json`. Set `SUNSET_LAB_HOME` to an absolute directory to isolate a study. Use the same directory for both processes when collaborating.

| Tool | Purpose |
| --- | --- |
| `sunset_scene` | Read the current recipe, pose and revision. |
| `sunset_set` | Update any subset of controls atomically. |
| `sunset_preview` | Return a PNG of a pose without moving the playhead. |
| `sunset_sessions` | Discover live Underpaint session IDs. |
| `sunset_export` | Write the project. Include a session ID for live delivery and check the returned tab and warning. |

### Recreate Last Crossing

Pass these arguments to `sunset_set` to reproduce the opening study. When working with another artist, read `sunset_scene` first and pass its `revision` as `expected_revision` on edits and exports. If an edit conflicts, reread the scene before retrying.

```json
{
  "seed": 713, "palette": 0,
  "sun_x": 59, "elevation": 36, "radius": 55, "glow": 72,
  "clouds": 52, "peaks": 56, "waves": 48, "shimmer": 80,
  "birds": 5, "boats": 2, "travel": 42,
  "pan": 65, "tilt": 53, "zoom": 115,
  "seconds": 12, "frame": 0, "playing": true
}
```

Try `sunset_preview` with `{"frame":48}` to see the halfway point. Lab poses start at zero and end at `min(95, seconds × 24 − 1)`. The matching Underpaint timeline starts at frame one. See the [tool schemas](src/tools.json) for every control and its range.

## Verify a build

```sh
zig build
zig build test --summary all
tests/playback.sh
UNDERPAINT_BIN=/path/to/underpaint xvfb-run -a tests/live.sh
```

The playback test uses Bash and jq. The optional live test also needs Underpaint, ImageMagick and Xvfb. It starts an isolated desktop, checks that the original tab stays active, and compares Underpaint’s rendered output with the lab at poses 0, 12 and 95.

## License

[MIT](LICENSE) © 2026 Lynn Cole. The ZIP writer in [archive.zig](src/archive.zig) adapts Underpaint code distributed under its [original MIT notice](docs/Underpaint-LICENSE.txt).
