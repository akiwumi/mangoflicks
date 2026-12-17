# Developing MangoFlicks

## Building

You need Xcode or the Command Line Tools, and macOS 14 Sonoma or newer.

```bash
brew install cmake pkgconf meson ninja autoconf automake libtool   # build tools only
./scripts/build-tools.sh            # static ffmpeg, ffprobe and AtomicParsley into build/tools/bin
./scripts/build-app.sh              # builds ./build/MangoFlicks.app with the tools inside
./scripts/build-app.sh --install    # builds and installs it in /Applications
```

For quick work you can also run `swift run` (it uses Homebrew's ffmpeg), or open `Package.swift` in Xcode.

The build script compiles a release build, assembles the app bundle (icon, splash image, AppleScript dictionary,
bundled tools, notices and licences), strips Finder metadata and signs it ad hoc. A release meant for other people
should be signed with a Developer ID and notarised, or they will have to right-click and choose Open the first time.

## The bundled tools

`scripts/build-tools.sh` downloads the official source releases of FFmpeg 9.1, x264, x265, zimg, libass, FreeType,
FriBidi, HarfBuzz and AtomicParsley, checks their SHA-256 sums, and builds them as static libraries in
`~/Library/Caches/mangoflicks-tools` (libtool can't build in a folder whose path has a space). ffmpeg is configured with
networking off and only macOS frameworks besides; the script fails if any binary links a library outside `/usr/lib` or
`/System`. Building takes about three minutes on Apple silicon. The tools are arm64 only.

`./scripts/build-tools.sh --sources` also packs every source archive into
`build/MangoFlicks-<version>-third-party-sources.tar.gz`. Attach it to each GitHub release: the bundled ffmpeg is GPL-3.0
(x264 and x265 are GPL) and AtomicParsley is GPL-2.0, so their source has to be offered with the app. The notices are in
`THIRD-PARTY-NOTICES.md` and the licence texts in `Resources/Licenses`; both are copied into the app.

`build-app.sh` bundles `build/tools/bin` whenever it exists. `--bundle-ffmpeg <dir>` takes another folder of static
builds instead, and `--no-tools` leaves them out so the app falls back to Homebrew.

To test a build with only its own tools, start it with `MANGOFLICKS_BUNDLED_TOOLS_ONLY=1`, which hides Homebrew and the
tools folder from it.

## Releasing

```bash
./scripts/build-tools.sh --sources
./scripts/build-app.sh
ditto -c -k --keepParent build/MangoFlicks.app build/MangoFlicks.zip
gh release create v<version> build/MangoFlicks.zip build/MangoFlicks-<version>-third-party-sources.tar.gz --latest
```

The asset must be named exactly `MangoFlicks.zip` so that
<https://github.com/akiwumi/mangoflicks/releases/latest/download/MangoFlicks.zip> keeps working.

## The comparison chart

`docs/screenshots/comparison.png` is rendered from `docs/comparison.html` with headless Chrome. The exact command is in a
comment at the top of the HTML file. Edit the `rows` list in the page's script to change the table.

## Project layout

```
Package.swift                      Swift package (macOS 14+)
Sources/MangoFlicks/
  MangoFlicksApp.swift             App entry, menus, menu-bar item, Settings scene
  ContentView.swift                Queue window, grid and list, drag and drop, toolbar
  MetadataEditor.swift             Metadata, Tracks and Output drawers
  SettingsView.swift               Settings
  QueueStore.swift                 Queue logic: probe → look up → convert → tag → copy → add to TV
  QueuePersistence.swift           Saves and restores the queue (queue.json)
  ConversionPlanner.swift          Builds the ffmpeg command (tracks, codecs, HDR, tags)
  MediaProbe.swift                 ffprobe wrapper, HDR and interlace detection
  QueueOrder.swift                 Reordering the queue: moves, drags, multi-selection
  ProcessRunner.swift              Runs ffmpeg and ffprobe with a stall watchdog, finds them, checks their filters
  FileCopier.swift                 Chunked copy to network drives, with progress, pause, cancel and a stall check
  FilenameParser.swift             Guesses title, year, show, season and episode from file names
  TMDbClient.swift                 Film and TV lookup and artwork
  TVDBClient.swift                 TheTVDB v4 lookup and artwork, and remembered matches
  PodcastClient.swift              Podcast and education lookup in Apple's podcast directory
  MatchPicker.swift                Choose the right match
  ArtworkBrowser.swift             Artwork variations from TMDb and TheTVDB
  ArtworkDrop.swift                Dropping your own artwork
  Tracks.swift                     Audio and subtitle track models
  SubtitleOCR.swift                Picture subtitles to .srt with Vision OCR
  SubtitleSearch.swift             Online subtitle search (OpenSubtitles, SubDL, Wyzie Subs)
  AITranscriber.swift              Subtitles from audio with on-device speech recognition
  SubtitleStudio.swift             Study subtitles and subtitle file handling
  TVAppImporter.swift              Adds files to the TV app here or on another Mac
  Notifier.swift                   Mac notifications
  Scripting.swift                  AppleScript commands and the mangoflicks:// URL scheme
  SplashScreen.swift               Launch splash and About panel
  Glass.swift                      Shared visual styles
  Helpers.swift                    Dock progress, rules engine and small helpers
  AppSettings.swift                Settings keys and defaults
  Models.swift                     Jobs, metadata, presets
Resources/                         Info.plist, AppIcon.png, Splash.png, MangoFlicks.sdef
scripts/build-app.sh               Builds, signs and optionally installs the app, with the bundled tools
scripts/build-tools.sh             Builds static ffmpeg, ffprobe and AtomicParsley from official sources
scripts/mangoflicks                Command-line wrapper around the AppleScript commands
docs/                              Features, descriptions, comparison, screenshots
BUILD_PLAN.md                      Development history and what's next
```

## Where things are kept

- Settings and API keys: the app's UserDefaults (`app.mangoflicks.MangoFlicks`). The OpenSubtitles password is in the Keychain.
- The queue: `~/Library/Application Support/MangoFlicks/queue.json`.
- Work files while encoding for a network drive: `~/Library/Caches/MangoFlicks/Work`.
