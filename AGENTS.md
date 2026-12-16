# GrabGist

macOS screenshot-to-text tool: menu bar app + `grabgist` CLI. Swift 6, SwiftPM, no
third-party dependencies. See README.md for what it does.

## Commands

- Build: `swift build`
- Test: `swift test` (offline; includes real Apple Vision OCR on rendered images)
- Live engine tests: `GRABGIST_LIVE=1 swift test --filter Live` (needs Ollama running and `claude` signed in)
- App bundle: `scripts/build-app.sh` → `dist/GrabGist.app`
- Try an engine: `.build/debug/grabgist extract <png> -e vision|ollama|claude -m raw|markdown|gist|translate -v`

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
- Tests use Swift Testing (`import Testing`, `@Test`, `#expect`), one suite per component,
  fakes in `Tests/GrabGistCoreTests/TestSupport.swift`.

## Known gaps

- Built with the Command Line Tools SDK (macOS 15.5), so `AppleIntelligenceModel`
  (FoundationModels) is compiled out. Accept the Xcode license and build with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` to include it; that code
  has not been compiled yet.
- Markdown from Apple Vision is rebuilt from box positions (tables, bullets, paragraphs);
  Vision's newer document-recognition API would do better once the macOS 26 SDK is used.
