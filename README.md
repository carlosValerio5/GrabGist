<p align="center">
  <img src="assets/hero.png" alt="GrabGist: the result window showing a Markdown table read from a screenshot, inside a green dashed selection box, with a 'Copied · 56 words · 191 ms' notice in front of it" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-1.0.0-3dd68c?labelColor=17171a" alt="Version 1.0.0">
  <img src="https://img.shields.io/badge/macOS-15%2B-ededef?logo=apple&logoColor=white&labelColor=17171a" alt="macOS 15 or later">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white&labelColor=17171a" alt="Swift 6">
  <img src="https://img.shields.io/badge/Apple%20Vision-on--device-3dd68c?labelColor=17171a" alt="Apple Vision, on-device">
  <a href="https://ollama.com"><img src="https://img.shields.io/badge/Ollama-optional-b4b4bc?labelColor=17171a" alt="Ollama, optional"></a>
  <a href="https://docs.anthropic.com/en/docs/claude-code"><img src="https://img.shields.io/badge/Claude%20Code-optional-e8b24a?labelColor=17171a" alt="Claude Code, optional"></a>
  <img src="https://img.shields.io/badge/tests-97%20passing-3dd68c?labelColor=17171a" alt="97 tests passing">
  <img src="https://img.shields.io/badge/dependencies-none-8a8a93?labelColor=17171a" alt="No third-party dependencies">
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#how-a-grab-works">How a grab works</a> ·
  <a href="#engines">Engines</a> ·
  <a href="#speed">Speed</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#command-line">Command line</a> ·
  <a href="#roadmap">Roadmap</a>
</p>

# GrabGist

GrabGist turns any part of your screen into text. Press a shortcut, drag over a table in a
PDF, an error in a video call or a paragraph in an image, and the text is on your clipboard
about a fifth of a second after you let go, even for a full Retina screen. It can also hand
you that text as Markdown, as a short gist, or translated.

It's for people who copy things that can't be copied. It lives in the menu bar, reads with
Apple Vision on your Mac by default, and only reaches for a local model in Ollama or your
own Claude subscription when you ask it to.

> [!NOTE]
> Version 1.0.0 is the first full release: four modes, three engines, a dark Cursor-style
> app that stays out of the way, and a `grabgist` command-line tool that shares its settings.
> Apple Intelligence for Gist and Translate is written but not compiled yet (see
> [Known limits](#known-limits)).

<p align="center">
  <img src="assets/shot-grab.png" alt="A document with a dashed selection around a revenue table and two bullet points, a crosshair at the corner showing 1240 × 470, and the Copied notice below" width="880">
  <br>
  <sub>Drag over anything. A small notice confirms the copy and fades; it never takes focus from the app you're in.</sub>
</p>

## Quick start

You need macOS 15 or later and Swift 6 (Xcode or the Command Line Tools).

```bash
git clone https://github.com/carlosValerio5/GrabGist.git
cd GrabGist
scripts/create-signing-identity.sh   # once: a local certificate, so permissions survive rebuilds
scripts/build-app.sh --install       # build, install to /Applications, launch
```

The first launch opens GrabGist's window and asks for **Screen Recording** permission.
Allow it in System Settings, click **Restart GrabGist**, and press **⌃⇧1**.

| Keys | Mode | What you get |
|---|---|---|
| ⌃⇧1 | Raw text | The text as it appears: line breaks, indentation, columns as tabs |
| ⌃⇧2 | Markdown | Headings, lists and tables, rebuilt from where the text sits |
| ⌃⇧3 | Gist | One sentence plus the key facts |
| ⌃⇧4 | Translate | The text in your language of choice |
| ⌃⇧0 | Last result | Opens the result window |

## How a grab works

```mermaid
flowchart LR
    keys[Shortcut] --> select[Select a region<br>screencapture -i]
    select --> engine{Engine for<br>this mode}
    engine -- default --> vision[Apple Vision<br>OCR on your Mac]
    engine -- opt-in --> ollama[Ollama<br>local vision model]
    engine -- opt-in --> claude[Claude Code<br>your subscription]
    vision --> layout[Layout<br>rows, columns, tables]
    layout -- gist / translate --> lm[Language model<br>Apple Intelligence or Ollama]
    layout -- raw / markdown --> clip([Clipboard + notice])
    lm --> clip
    ollama --> clip
    claude --> clip
    ollama -. fails .-> vision
    claude -. fails .-> vision
```

Apple Vision reads the selection and returns each line with its position. GrabGist groups
those into rows, finds columns from the gaps between them, marks paragraphs from vertical
spacing, and writes plain text (columns as tabs) or Markdown (real tables and lists).
Gist and Translate then pass that text to a language model. If an AI engine fails or isn't
running, GrabGist falls back to Apple Vision and tells you why.

<p align="center">
  <img src="assets/shot-result.png" alt="The result window: Raw text, Markdown, Gist and Translate tabs, a Markdown table in a monospaced editor, an Apple Vision tag, 191 ms, 56 words, and a green Copy button" width="880">
  <br>
  <sub>The result window, on request. Tabs re-run the same screenshot in another mode; "Re-run with" tries another engine.</sub>
</p>

## Engines

| Engine | Runs | Needs | Typical time |
|---|---|---|---|
| **Apple Vision** (default) | On your Mac | Nothing | ~0.2 s |
| **Ollama** | On your Mac | `ollama serve` and a vision model (`ollama pull gemma3:4b`) | 5–15 s |
| **Claude Code** | Anthropic's cloud | The `claude` CLI, signed in | 2–5 s |

Pick an engine per mode in **Engines**. Ollama answers stream into the result window as
they're written, models stay loaded for 30 minutes, and the model a grab needs starts
loading while you're still dragging. Claude Code runs headless (`claude -p`) with only the
Read tool, no MCP servers and no saved session, so your hooks and plugins don't slow it
down; it never uses `--bare`, which would miss your subscription login.

## Speed

| | Time |
|---|---|
| Raw or Markdown, full Retina screenshot (2940 × 1912) | ~0.19 s |
| Raw or Markdown, a typical selection | ~0.12 s |
| Gist or Translate (Vision + `llama3.2:3b`, streamed) | ~2 s |
| Claude Code, raw text | ~3 s |

Apple Vision's accurate model takes about 25 seconds to load the first time an app at a
given path uses it, and macOS caches it after that. GrabGist loads it in the background at
launch; a grab before it's ready uses Vision's fast model and says "Quick read". Vision
reads your Mac's preferred languages instead of detecting the language, which halves that
first load (auto-detect is one switch away).

<details>
<summary>Time each step yourself</summary>

```text
$ scripts/bench.sh shot.png 3
image: shot.png (2940 1912 )
raw      first recognize 171ms · layout 0ms · total 173ms
raw      run 2 recognize 192ms · layout 0ms · total 194ms
raw      run 3 recognize 183ms · layout 0ms · total 185ms
markdown first recognize 171ms · layout 0ms · total 172ms
markdown run 2 recognize 207ms · layout 0ms · total 208ms
markdown run 3 recognize 197ms · layout 0ms · total 198ms
raw      fast  recognize 107ms · layout 0ms · total 109ms
```

</details>

## The app

<p align="center">
  <img src="assets/shot-app.png" alt="GrabGist's main window on the General pane, with the four grab shortcuts and their engines, and the menu bar pop-over in front of it showing the same shortcuts and the last result" width="880">
  <br>
  <sub>The main window and the menu bar pop-over. Dark only, Cursor-style.</sub>
</p>

- **Notice, not windows.** Each grab shows a small "Copied" notice at the bottom of the
  screen. Click it, or press ⌃⇧0, for the result window. Turn on "Open the result window"
  if you want it every time.
- **Main window.** General, Engines, Shortcuts and About. It opens on first launch and when
  you open GrabGist again from Finder or Spotlight, never on its own.
- **Menu bar pop-over.** The four grabs, the last result, From clipboard (images or copied
  image files) and From file.
- **Shortcuts.** Carbon hotkeys, so no Accessibility permission. Switch all of them to ⌥⇧,
  ⌃⌥ or ⌘⇧ if another app needs ⌃⇧.

## Privacy

Apple Vision and Ollama never send the screenshot anywhere. Claude Code does, and results
from it carry a **Cloud** tag. Screenshots are written only to a private temporary folder
(mode 0700, files 0600) and deleted right after reading. The last one stays in memory for
two minutes, or while the result window is open, so you can re-run it. There's no history.

## Command line

The app bundle includes `grabgist`, which reads the same settings as the app.

```bash
grabgist capture -m markdown                  # select a region, print Markdown
grabgist extract shot.png                     # Apple Vision, raw text
grabgist extract shot.png --timings           # time per step
grabgist extract shot.png -e ollama -m gist   # local vision model
grabgist extract shot.png -e claude --model haiku
cat shot.png | grabgist extract -             # stdin works too
grabgist engines                              # what's ready, and the default per mode
```

It lives at `/Applications/GrabGist.app/Contents/Resources/grabgist` (About → Copy path).

## Build and test

```bash
swift build
swift test                                # 97 tests, offline, including real Vision OCR
GRABGIST_LIVE=1 swift test --filter Live  # also calls your Ollama and Claude Code
scripts/bench.sh [shot.png]               # timings
scripts/readme-shots.sh                   # regenerate the images in this README
```

`build-app.sh` signs with the "GrabGist Local Signing" certificate when it exists. macOS
ties Screen Recording permission to that signature, so it survives rebuilds; with an
ad-hoc signature you'd have to allow it again each time.

## Project layout

| Path | Job |
|---|---|
| `Sources/GrabGistCore/Engines/` | Apple Vision, Ollama, Claude Code and Apple Intelligence engines |
| `Sources/GrabGistCore/Layout.swift` | Rows, columns and paragraphs from Vision's boxes; plain text and Markdown |
| `Sources/GrabGistCore/Prompts.swift` | Every prompt sent to a model |
| `Sources/GrabGistCore/OutputSanitizer.swift` | Strips preambles, thinking blocks and wrapping fences from model replies |
| `Sources/GrabGistCore/ExtractionService.swift` | Picks the engine, caches availability, falls back to Vision |
| `Sources/GrabGistCore/Performance.swift` | Vision warm-up and the availability cache |
| `Sources/GrabGistApp/` | Menu bar app: hotkeys, capture, notice, result and main windows, `Theme.swift` |
| `Sources/grabgist/` | The command-line tool |
| `Tests/GrabGistCoreTests/` | Swift Testing suites with fakes for processes, HTTP and OCR |
| `scripts/` | Build, install, signing, benchmark and README shots |

## Known limits

- Apple Intelligence for Gist and Translate is written but compiled out: this build uses
  the Command Line Tools SDK. Until then, Gist and Translate use Ollama's text model.
- Markdown from Apple Vision is rebuilt from box positions. Clean tables and lists work
  well; complex layouts can come out as plain paragraphs.
- Shortcut clashes show as "Taken" only when macOS refuses the key; not every clash is reported.
- The first launch from a new location loads Vision's accurate model (~25 s, in the background).

## Roadmap

- [x] Raw, Markdown, Gist and Translate from any screen region
- [x] Apple Vision by default, Ollama and Claude Code on request, Vision fallback
- [x] Instant first grab: background warm-up, quick read, fixed languages
- [x] Dark, Cursor-style app with a notice instead of windows
- [ ] Apple Intelligence for Gist and Translate
- [ ] Vision's document recognition for better Markdown
- [ ] Custom shortcut keys, not just modifiers
- [ ] Optional, local history of grabs
- [ ] Signed and notarized download

## Releasing

Versions follow [SemVer](https://semver.org) and tags are `vMAJOR.MINOR.PATCH`. The
version lives in `scripts/build-app.sh` (`GRABGIST_VERSION`). Bump it on a branch, merge to
`main`, then tag the merge commit.

## Contributing

Work happens on `feature/`, `fix/` or `chore/` branches; `main` only receives merges.
The code conventions and rules are in [AGENTS.md](AGENTS.md). Read it before opening a PR.
