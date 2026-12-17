# Developing MangoFlicks

## Building

You need Xcode or the Command Line Tools, and macOS 14 Sonoma or newer.

```bash
brew install ffmpeg atomicparsley
./scripts/build-app.sh            # builds ./build/MangoFlicks.app
./scripts/build-app.sh --install  # builds and installs it in /Applications
```

For quick work you can also run `swift run`, or open `Package.swift` in Xcode.

The build script compiles a release build, assembles the app bundle (icon, splash image, AppleScript dictionary),
strips Finder metadata and signs it ad hoc. A release meant for other people should be signed with a Developer ID and
notarised, or they will have to right-click and choose Open the first time.

## Bundling ffmpeg

MangoFlicks looks for ffmpeg and ffprobe first inside the app (`Contents/Resources/bin`), then in Homebrew, then in the
folder set in **Settings ▸ Tools**. To build a copy that needs no Homebrew, pass a folder holding static builds:

```bash
./scripts/build-app.sh --install --bundle-ffmpeg ~/Downloads/ffmpeg-static
```

The script refuses binaries that link libraries outside macOS (Homebrew's ffmpeg does), and downloads nothing. Check the
licence of the ffmpeg you bundle: a GPL build means the distributed app has to follow the GPL for that part, including
offering the ffmpeg source.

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
scripts/build-app.sh               Builds, signs and optionally installs the app (--bundle-ffmpeg <dir>)
scripts/mangoflicks                Command-line wrapper around the AppleScript commands
docs/                              Features, descriptions, comparison, screenshots
BUILD_PLAN.md                      Development history and what's next
```

## Where things are kept

- Settings and API keys: the app's UserDefaults (`app.mangoflicks.MangoFlicks`). The OpenSubtitles password is in the Keychain.
- The queue: `~/Library/Application Support/MangoFlicks/queue.json`.
- Work files while encoding for a network drive: `~/Library/Caches/MangoFlicks/Work`.
