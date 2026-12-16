# GrabGist

macOS screenshot-to-text tool: menu bar app + `grabgist` CLI. Swift 6, SwiftPM, no
third-party dependencies. See README.md for what it does.

## Commands

- Build: `swift build`
- App icon: `scripts/icon/make-icon.sh` rebuilds `assets/icon/AppIcon.icns` (Gist Drop, drawn in `scripts/icon/render-icon.swift`); the menu bar glyph is `Sources/GrabGistApp/MenuBarGlyph.swift`, same shapes
- Test: `swift test` (offline; includes real Apple Vision OCR on rendered images)
- Live engine tests: `GRABGIST_LIVE=1 swift test --filter Live` (needs Ollama running and `claude` signed in)
- App bundle: `scripts/build-app.sh` → `dist/GrabGist.app`; `--install` also installs to /Applications and launches
- Try an engine: `.build/debug/grabgist extract <png> -e vision|ollama|claude -m raw|markdown|gist|translate -v --timings`
- Benchmark: `scripts/bench.sh [png]` (target: raw/markdown ≤ 300 ms on a full Retina screenshot, warm)
- README images: `scripts/readme-shots.sh` (real captures staged by `scripts/readme-compose.swift`)
- Check a screen's design: `.build/debug/GrabGistApp -GrabGistPreview general|engines|shortcuts|about|result|menu|toast`,
  then `screencapture -l <window id>`

## Git workflow

- Never commit directly to `main`. Every change goes on a branch cut from `main`:
  `feature/<short-name>` for new behavior, `fix/<short-name>` for bugs,
  `chore/<short-name>` for tooling and docs.
- Keep commits small and logical (core, app, docs), each with a message that says why.
- `main` only receives merges, after `swift test` passes on the branch:
  `git switch main && git merge --no-ff <branch>`, then delete the branch.
- Don't merge or push without the owner's go-ahead.

## Rules

- **Apple Vision is the default engine for every mode.** `EngineSettings` must keep
  returning `.appleVision` for unset modes, and fallbacks always land on Vision.
  AI engines are opt-in.
- All logic lives in `GrabGistCore` and is tested there. `GrabGistApp` and `grabgist`
  stay thin.
- Engines conform to `TextExtractor`; text-only models conform to `TextTransformer`.
  New engines get a case in `EngineID` and a line in `ExtractionService.live`.
- Anything that touches the outside world goes through a protocol with a test double:
  `ProcessRunning` (child processes), `HTTPTransport` (HTTP), `TextRecognizer` (OCR).
- Prompts live in `Prompts`; model output goes through `OutputSanitizer`.
- Errors: throw `GrabGistError` with a sentence a user can act on. `ExtractionService`
  turns engine failures into a Vision fallback plus a note.
- Never pass `--bare` to `claude`: it skips the keychain, so subscription logins fail.
- Screenshots go only into `TemporaryWorkspace` (0700/0600) and are deleted after use.
  Don't log or persist image data or extracted text.
- Settings JSON must stay backward compatible: decode with `decodeIfPresent` + defaults.
- **Fast and quiet.** A grab shows only the toast (non-activating, never steals focus);
  windows open on request. Vision must use `EngineSettings.visionRecognizer()` for both
  warm-up and extraction, or the warm-up loads the wrong model and the first grab waits ~25 s.
  Don't turn on Vision language auto-detection by default: it doubles that load.
- **Design:** dark only, Cursor-style. Use the tokens and components in
  `Sources/GrabGistApp/Theme.swift` (`Card`, `SettingRow`, `KeyCap`, `Tag`, `.themed` buttons);
  no system-default grouped forms or light colors.
- Tests use Swift Testing (`import Testing`, `@Test`, `#expect`), one suite per component,
  fakes in `Tests/GrabGistCoreTests/TestSupport.swift`.

## Known gaps

- Hotkey conflicts are detected only when `RegisterEventHotKey` fails; macOS doesn't
  report every clash with other apps.

- Built with the Command Line Tools SDK (macOS 15.5), so `AppleIntelligenceModel`
  (FoundationModels) is compiled out. Accept the Xcode license and build with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` to include it; that code
  has not been compiled yet.
- Markdown from Apple Vision is rebuilt from box positions (tables, bullets, paragraphs);
  Vision's newer document-recognition API would do better once the macOS 26 SDK is used.
