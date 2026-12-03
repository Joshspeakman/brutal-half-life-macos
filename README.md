# Brutal Half-Life v3 native recompilation

![Brutal Half-Life, native on Apple Silicon](media/hero.jpg)

Local development of an Apple Silicon port using the original v3 modules.
**The complete conversion is still under validation.** A local Mac app now
launches the original client and server, renders the campaign hub and showcase,
plays decoded audio through CoreAudio, and supports native saves. All 134
shipped maps pass initial activation/simulation checks. Full campaign behavior,
physical mouse use, audible/visual comparison and performance need
further validation before this can be considered finished.

Original x86 instructions are translated to C and compiled to ARM64. The
runtime uses a 32-bit guest address space and explicit adapters to native
Xash3D. Wine and Rosetta are not used. Unicorn executes original instructions
only for development comparisons.

The app renders through **Metal using ANGLE**, with Xash's fixed-function
shader adapter translating the engine's rendering commands to OpenGL ES 3.0.
ANGLE submits the resulting shaders and draws to Metal. Startup verifies an
actual Metal device and rejects an OpenGL fallback. This is a Metal backend
through a compatibility layer, not a renderer rewritten entirely in Metal.
The original OpenGL path remains available for development comparisons.

## Screenshots

| | |
|---|---|
| ![The launch window](media/screenshots/screenshot-launcher.png) | ![Office complex](media/screenshots/screenshot-01-office-complex.jpg) |
| ![Apprehension](media/screenshots/screenshot-02-apprehension.jpg) | ![Xen islands](media/screenshots/screenshot-03-xen-islands.jpg) |
| ![Xen lair](media/screenshots/screenshot-04-xen-lair.jpg) | ![Gonarch](media/screenshots/screenshot-05-gonarch.jpg) |

## Reproduce the development build

Requirements: Apple Silicon, Xcode Command Line Tools, Python 3, Git,
`pkg-config`, SDL2 development files and UPX. For Homebrew dependencies:

```sh
brew install pkg-config sdl2 upx
./bootstrap.sh /path/to/bhl_v3.zip
.venv/bin/python tools/build_project.py \
  --archive /path/to/bhl_v3.zip \
  --valve /path/to/owned/Half-Life/valve \
  --check
```

Bootstrap creates the pinned Python environment and runs the small interface
proof. The project builder verifies the archive, fetches pinned engine/SDK
dependencies and pinned ARM64 ANGLE libraries, unpacks FMOD, relocates and translates all four modules, builds
both bridges and, with `--check`, stages the isolated session the checks run in. First-time translation takes
longer than incremental builds.

All input copies, third-party checkouts, generated game code, binaries and
reports stay in ignored `work/`. Source game folders and saves are unchanged.
A build does not install or publish an application.

To build a local app, use the same owned inputs:

```sh
./install.sh --archive /path/to/bhl_v3.zip --valve /path/to/owned/Half-Life/valve
```

The default app is `~/Applications/Brutal Half-Life.app`; separate game data,
settings, saves and `Last Run.log` are under
`~/Library/Application Support/Brutal Half-Life`. The first install keeps the
few original files a rebuild reads (the mod's three game DLLs and its stock
`config.cfg`, checked against the pinned release) in that folder's
`game-files`, and the app's updates rebuild from there, so the ZIP can be
deleted after the first install. Passing `--archive` that `game-files` folder
works for any later `install.sh` or `build_project.py` run; only a new data
folder or the development checks (`--check`) need the ZIP again. `--app` and `--data-dir`
override these locations. Repeating the command replaces only this project's
app and preserves its existing user data. `--check` runs the development checks.
Each launch archives the previous play log under `Play Logs`. Logs include the
build, arguments, engine PID and exit status. Fatal signals use macOS crash
reporting; reports are available in Console or `~/Library/Logs/DiagnosticReports`.
The bundle carries its native runtime libraries, prepared image data, icon and
menu artwork. It does not require Homebrew at launch. It is a local build from
owned inputs, not an artifact to distribute.

The launch window follows the other native ports' launchers, drawn over the
mod's own menu art (the app icon is cropped from the same art). Its rows choose
where to start (game menu, campaign hub, weapon showcase or latest save) and
the difficulty. **Display** holds fullscreen, Around/Below the notch, window
size, the frame limit and VSync; **Key Guide** explains v3's bindings;
**Files** opens the saves and the data folder; **Updates** is described below.
Arrows, Return and Escape work as well as the mouse. The default frame limit
is 120 FPS; this is a ceiling, not a sustained-performance guarantee. A 60 FPS
limit and uncapped mode (engine ceiling: 1,000 FPS) are also available.
Detailed input/audio/video settings remain in the game menu.

**Updates.** An app installed from a clone of the GitHub repository checks,
each time the launch window opens, whether `main` moved past the commit it was
built from (`--branch nightly` follows `nightly` instead). Pressing Update
fetches that branch into a worktree of the clone (`build/stable` or
`build/nightly`), runs its `install.sh` with the original arguments and
restarts the app. The worktree shares the clone's `.venv` and `work/`, so an
update reuses the translation cache and engine build. Game data, saves and
settings are kept; the output is in `Update.log` in the data folder. An engine
checkout patched by another revision is restored to the pinned sources and
repatched automatically.

Fullscreen covers the whole display by default (**Around notch**), which
measured about 7 ms less presentation latency than a macOS fullscreen Space
(about 9 ms with the VSync pacing described below).
The camera hides a small strip at the top centre of the picture. Turning
Around notch off uses a native fullscreen Space below the camera instead.
Game Mode activated in both modes on the development Mac. The game runs inside
the app's executable with its own game category and Game Mode metadata, while
the launcher continues monitoring it. Windowed play does not activate Game Mode.
On macOS 26 or later, Command-Escape opens Game Overlay; if Game Mode was
manually disabled there, macOS remembers that choice.
The resolution selector sets window size; fullscreen uses desktop resolution.

With VSync in fullscreen around the notch, the engine paces frames from Metal's
presentation feedback, keeping one finished frame queued instead of two. This
keeps the steady 120 Hz cadence of VSync and reduces latency. VSync off
avoids the queue but tears and presents frames at uneven intervals.

The translated runtime builds at `-O2` with ThinLTO. The adapters synchronize
entity state when translated code first accesses it, validate cached model
identities, and track native particle allocation lifetimes. In matched Metal
combat tests on the development M1 Pro, this increased the average from about
48 to 116–118 FPS while retaining the original effects and simulation. Brief drops
remain. See [performance notes](docs/PERFORMANCE.md) for measurement conditions,
reproduction commands and limits.

## Verified progress

| Area | Evidence |
|---|---|
| Translation | 10,387 discovered functions and 1,009 imports link as ARM64; untested paths can still trap |
| Server interface | Four exports pass 1,000 deterministic x86/ARM64 comparisons |
| DLL startup | Server, client, FMOD and SDK VGUI complete process attach |
| Startup comparisons | 990 API boundaries match integer registers and writable memory |
| Native services | Tests cover codepages, heap ownership, locks, Unicode file I/O, directory searches, time conversion and binary CRT streams |
| Server integration | GameInit, movement initialization and three delta encoders run through native callbacks |
| Headless map | `c0a0` activates and completes at least ten server frames in a bounded session |
| Client integration | Original movement, studio animation, entities and temporary effects cross the native boundary; Metal renders the campaign, showcase and view models; 22 GPU pixel contracts pass on both renderers |
| Audio | Original FMOD decodes WAV and game MP3 data to nonzero PCM; pause/resume, seek, volume, pan and shutdown checks pass on dummy audio and the native CoreAudio device |
| VGUI | Original App, Label and Surface code produces text textures through CoreText, paints through the engine API and passes surface restart checks |
| Saving | Original serializer handles fields, entities, time and landmarks; packaged tests cover fresh-process reload and the first tram landmark transition |
| Combat smoke tests | All 36 exported weapon classes have been requested across scripted primary/secondary/reload and save/load batches; equipping variants and hit behavior need gameplay comparison |
| Map coverage | All 134 shipped maps pass activation, 35 initial frames, capture and normal shutdown; fourteen repeated loads plus save/reload pass in one process |
| Input | SDL queue events exercise original walking, jumping, crouching, menu return, F5 quicksave and F6 quickload; physical input remains unverified |
| Mac packaging | Nine packaged-launcher checks cover menu, campaign hub, save, fresh-process reload, landmark transition, mounted-weapon combat, movement, repeated level loads and display changes; bundled libraries load without Homebrew dependencies |
| Fullscreen / Game Mode | Visible checks cover launch into native fullscreen, the in-game fullscreen command and return to a resized window; macOS gamepolicyd confirms Game Mode activation |
| Complete conversion | Pending: full campaign/script playthrough, physical input and audible/visual comparison, remaining runtime edge cases and performance |

Startup comparisons share the native OS-service model. They validate the
translation, **not Windows API equivalence**. Null rendering and dummy audio
cannot validate graphics or audible output. Adapter counts are not gameplay
coverage.

Run the bounded client save/load test after building:

```sh
.venv/bin/python tests/test_client_engine.py \
  --renderer gl --video-driver cocoa --map _zoo \
  --save-load --capture-frames 25 --seconds 90
```

This uses a hidden native window and dummy audio. Its report is
`work/reports/client-engine.json`; success is a bounded integration result,
not complete gameplay coverage. `--capture` saves an engine-only PNG in the
ignored session. The default null renderer cannot exercise v3's studio/GL
paths. `tools/build_project.py --check-client` runs the OpenGL save/load test.

Native saves preserve v3 callbacks that lack exported names using identifiers
tied to the exact server binary. Windows save compatibility is not established.

`tests/test_map_matrix.py` exercises all shipped BHL maps for activation,
initial simulation, capture and normal shutdown. `--resume` reuses passes only
for the same staged binaries. `tests/test_weapon_matrix.py` checks scripted
weapon batches; `--soak --seconds-per-weapon 100` allows complete draw, fire
and reload intervals. Neither constitutes a full playthrough.

`tests/test_packaged_app.py` validates a bundle with data under ignored `work/`.
Its menu stage captures the initial screen before any map loads and rejects
a blank image. This catches startup drawing failures that successful engine
initialization and map smoke tests alone do not detect.
`tests/test_input.py --session work/session` posts events only to that test
process's SDL queue, including the original quicksave/load bindings.
`tests/test_fmod.py --audio-driver coreaudio` verifies device-frame advancement
and nonzero decoded PCM at reduced test volume. It does not measure what a
listener hears. Tests accept separate sessions under `work/` to keep configs,
saves and report files isolated.

See [port status and acceptance criteria](docs/PORT.md) and
[dependency provenance](NOTICE.txt). Original assets and generated game code
must never be committed.

## Crash log

The launch window's **Crash Log** group ("Keep a crash log") is on unless you turn it off. When the game stops
unexpectedly, a short log is saved in the `crash-logs` folder of the data folder (Files & Log) (the newest 20 are kept) and shown to you,
with Copy, Show the file and **Send report…**. It holds the game and its build, how it ended, where it stopped, your
macOS version and Mac model, the display options and the end of the session log. Nothing personal is collected: the
home folder, account and computer names, drive names and network addresses are removed, and no files or game media are
included. Nothing is sent on its own: Send report opens a GitHub issue page with the text filled in, which you read and
submit yourself (it needs a GitHub account). With the setting off, crashes are handled as before.

