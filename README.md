# GrabGist

Grab any part of your screen and get its text, on your clipboard, in about a second.
GrabGist is a macOS menu bar app (plus a `grabgist` command-line tool) that reads
screenshots with **Apple Vision** by default, and can hand the job to a **local model
in Ollama** or to **Claude Code using your own Claude subscription** when you want more.

| Mode (hotkey) | What you get | Default engine |
|---|---|---|
| Raw text (⌃⇧1) | The text as it appears: line breaks, indentation, columns as tabs | Apple Vision |
| Markdown (⌃⇧2) | Tables, lists and paragraphs as Markdown | Apple Vision |
| Gist (⌃⇧3) | One-sentence summary plus key facts | Apple Vision, then an on-device language model |
| Translate (⌃⇧4) | The text in your chosen language | Apple Vision, then an on-device language model |

Gist and Translate need a language model after OCR. GrabGist uses Apple Intelligence
when the build and the Mac support it, otherwise the Ollama text model
(`llama3.2:3b` by default). If neither is available you get the recognized text and a note.

## Engines

| Engine | Where it runs | Needs | Typical time |
|---|---|---|---|
| **Apple Vision** (default) | On your Mac | Nothing | ~0.1 s |
| **Ollama** | On your Mac | `ollama serve` and a vision model (`ollama pull gemma3:4b`) | 5–15 s |
| **Claude Code** | Anthropic's cloud | The `claude` CLI, signed in (`claude auth login`) | 2–5 s |

Pick an engine per mode in Settings, or re-run a result with another engine from the
result window. If an AI engine is unavailable or fails, GrabGist falls back to Apple
Vision and tells you why (you can turn that off).

**Privacy.** Apple Vision and Ollama never send the screenshot anywhere. Claude Code
does: results from it carry a "cloud" badge. Screenshots are written only to a private
temporary folder (mode 0700) and deleted right after each extraction. Nothing is kept
in a history.

**Claude Code details.** GrabGist runs `claude -p` with only the Read tool, no MCP
servers, no session saved, and (by default) without your `~/.claude/settings.json`,
so your hooks and plugins don't slow down or block each grab. It never uses `--bare`,
which would skip the keychain and miss your subscription login.

## Build and run

Requires macOS 15+ and Swift 6 (Xcode or the Command Line Tools).

```sh
swift build                    # everything
swift test                     # unit tests + real Apple Vision OCR tests
GRABGIST_LIVE=1 swift test     # also calls your local Ollama and Claude Code
scripts/build-app.sh           # dist/GrabGist.app
open dist/GrabGist.app
```

Opening the app (also when it's already running) shows the GrabGist window with the
shortcuts, Grab buttons and Settings. It has no Dock icon; its menu bar icon can be hidden
by the camera notch or a full menu bar, so the window is the way back in.

The first grab asks for **Screen Recording** permission (System Settings → Privacy &
Security → Screen & System Audio Recording); quit and reopen GrabGist after allowing it.
macOS ties that permission to the app's signature, and an ad-hoc signature changes on
every rebuild. Run `scripts/create-signing-identity.sh` once: it adds a local
"GrabGist Local Signing" certificate to your login keychain, `build-app.sh` signs with it
from then on, and the permission survives rebuilds. (`GRABGIST_SIGN_IDENTITY` overrides it.)
If System Settings shows GrabGist switched on but the app still asks, the entry belongs
to an older build: `tccutil reset ScreenCapture dev.grabgist.GrabGist`, then allow it again.

## Command line

```sh
grabgist capture -m markdown                  # select a region, print Markdown
grabgist extract shot.png                     # Apple Vision, raw text
grabgist extract shot.png -e ollama -m gist   # local vision model
grabgist extract shot.png -e claude --model haiku
pbpaste | grabgist extract - …                # stdin works too
grabgist engines                              # what's ready, defaults per mode
grabgist sample out.png "Item	Qty" "Widget	2"   # render test images (tabs = columns)
```

The CLI reads the app's settings, so both behave the same. Build output:
`.build/debug/grabgist`, or `dist/GrabGist.app/Contents/Resources/grabgist`.

## Layout

```
Sources/GrabGistCore/      engines, layout analysis, prompts, settings (all logic, all tested)
  Engines/                 AppleVisionEngine, Ollama, ClaudeCodeEngine, AppleIntelligenceModel
  Support/                 process runner, HTTP transport, executable lookup, temp folders
Sources/GrabGistApp/       SwiftUI menu bar app: hotkeys, capture, result panel, settings
Sources/grabgist/          command-line tool
Tests/GrabGistCoreTests/   Swift Testing suites
scripts/build-app.sh       app bundle + signing
```
