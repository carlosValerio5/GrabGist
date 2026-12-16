# GrabGist

Grab any part of your screen and its text is on your clipboard, usually in under a fifth
of a second. GrabGist is a macOS menu bar app (plus a `grabgist` command-line tool) that
reads screenshots with **Apple Vision** by default, and can hand the job to a **local
model in Ollama** or to **Claude Code using your own Claude subscription** when you want more.

| Mode (hotkey) | What you get | Default engine |
|---|---|---|
| Raw text (⌃⇧1) | The text as it appears: line breaks, indentation, columns as tabs | Apple Vision |
| Markdown (⌃⇧2) | Tables, lists and paragraphs as Markdown | Apple Vision |
| Gist (⌃⇧3) | One-sentence summary plus key facts | Apple Vision, then an on-device language model |
| Translate (⌃⇧4) | The text in your chosen language | Apple Vision, then an on-device language model |
| Last result (⌃⇧0) | Opens the result window | |

Gist and Translate need a language model after OCR. GrabGist uses Apple Intelligence
when the build and the Mac support it, otherwise the Ollama text model
(`llama3.2:3b` by default). If neither is available you get the recognized text and a note.

## How it feels

Press a shortcut, drag over text, done: a small toast at the bottom of the screen says
"Copied · 42 words · 180 ms" and fades. It never takes focus from the app you're in.
Click it to open the result window, where tabs re-run the same screenshot as Markdown,
Gist or Translate, and "Re-run with" tries another engine. Turn on "Open the result
window" in General if you want it every time.

The main window (General, Engines, Shortcuts, About) opens on first launch and whenever
you open GrabGist again from Finder or Spotlight; the menu bar pop-over has the same
grab actions, the last result, and the way in. All of it is dark, Cursor-style.

## Speed

| | Time |
|---|---|
| Raw / Markdown, full Retina screenshot (2940×1912) | ~0.19 s |
| Same, small selection | ~0.12 s |
| Gist / Translate (Vision + `llama3.2:3b`, streamed) | ~2 s |

Apple Vision's accurate model takes ~25 s to load the **first time an app at a given
path uses it**; macOS caches it afterwards. GrabGist loads it in the background at
launch, and any grab before it's ready uses Vision's fast model (shown as "Quick read").
Install the app with `scripts/build-app.sh --install` so its path, and that cache, stay put.

Vision reads your Mac's preferred languages (System Settings → Language & Region)
rather than detecting the language, which halves that first load. Turn on "Detect the
language automatically" in General for text in other languages.

## Engines

| Engine | Where it runs | Needs | Typical time |
|---|---|---|---|
| **Apple Vision** (default) | On your Mac | Nothing | ~0.2 s |
| **Ollama** | On your Mac | `ollama serve` and a vision model (`ollama pull gemma3:4b`) | 5–15 s |
| **Claude Code** | Anthropic's cloud | The `claude` CLI, signed in (`claude auth login`) | 2–5 s |

Pick an engine per mode in Engines. If an AI engine is unavailable or fails, GrabGist
falls back to Apple Vision and tells you why (you can turn that off). Ollama answers
stream into the result window, models stay loaded for 30 minutes, and the model a grab
needs starts loading while you're still selecting. Engine checks are cached for a minute.

**Privacy.** Apple Vision and Ollama never send the screenshot anywhere. Claude Code
does: results from it carry a "Cloud" tag. Screenshots are written only to a private
temporary folder (mode 0700) and deleted right after reading. The last one stays in
memory for 2 minutes (or while the result window is open) so you can re-run it; there's
no history.

**Claude Code details.** GrabGist runs `claude -p` with only the Read tool, no MCP
servers, no session saved, and (by default) without your `~/.claude/settings.json`,
so your hooks and plugins don't slow down or block each grab. It never uses `--bare`,
which would skip the keychain and miss your subscription login.

## Build and run

Requires macOS 15+ and Swift 6 (Xcode or the Command Line Tools).

```sh
swift build                          # everything
swift test                           # unit tests + real Apple Vision OCR tests
GRABGIST_LIVE=1 swift test           # also calls your local Ollama and Claude Code
scripts/create-signing-identity.sh   # once: keeps Screen Recording permission across rebuilds
scripts/build-app.sh --install       # build, install to /Applications, launch
scripts/bench.sh [shot.png]          # time each step
```

The first launch asks for **Screen Recording** permission. Allow it in System Settings;
the General pane notices and offers "Restart GrabGist", which macOS usually needs.

macOS ties that permission to the app's signature, and an ad-hoc signature changes on
every rebuild. `scripts/create-signing-identity.sh` adds a local "GrabGist Local Signing"
certificate to your login keychain; `build-app.sh` signs with it from then on, so the
permission survives rebuilds (`GRABGIST_SIGN_IDENTITY` overrides it). If System Settings
shows GrabGist switched on but it still asks, the entry belongs to an older build:
`tccutil reset ScreenCapture dev.grabgist.GrabGist`, then allow it again.

Shortcuts use Carbon hotkeys (no Accessibility permission). If macOS refuses one, the
Shortcuts pane marks it "Taken"; you can switch all of them to ⌥⇧, ⌃⌥ or ⌘⇧.

Debug builds can open any screen with sample data, for checking the design:
`.build/debug/GrabGistApp -GrabGistPreview general|engines|shortcuts|about|result|menu|toast`.

## Command line

```sh
grabgist capture -m markdown                  # select a region, print Markdown
grabgist extract shot.png                     # Apple Vision, raw text
grabgist extract shot.png --timings           # time per step
grabgist extract shot.png --fast              # Vision's fast model
grabgist extract shot.png -e ollama -m gist   # local vision model
grabgist extract shot.png -e claude --model haiku
pbpaste | grabgist extract - …                # stdin works too
grabgist engines                              # what's ready, defaults per mode
grabgist sample out.png "Item	Qty" "Widget	2"   # render test images (tabs = columns)
```

The CLI reads the app's settings, so both behave the same. Build output:
`.build/debug/grabgist`, or `/Applications/GrabGist.app/Contents/Resources/grabgist`.

## Layout

```
Sources/GrabGistCore/      engines, layout analysis, prompts, settings, warm-up (all logic, all tested)
  Engines/                 AppleVisionEngine, Ollama, ClaudeCodeEngine, AppleIntelligenceModel
  Support/                 process runner, HTTP transport, executable lookup, temp folders
Sources/GrabGistApp/       menu bar app: hotkeys, capture, toast, result window, main window, theme
Sources/grabgist/          command-line tool
Tests/GrabGistCoreTests/   Swift Testing suites
scripts/                   build-app.sh (bundle, sign, install), bench.sh, create-signing-identity.sh
```
