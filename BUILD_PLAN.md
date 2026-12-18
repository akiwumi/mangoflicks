# MangoFlicks: phased build plan

A personal Mac app that converts films and TV episodes into Apple-friendly `.m4v` files, tags them with the right
metadata and artwork, and delivers them to the TV app so they stream to every Apple TV and device.

Status key: ✅ built · 🔧 in progress · ⬜ to do

---

## Phase 0: Foundations ✅
**Goal:** a project that builds into a real Mac app.

- ✅ SwiftUI app as a Swift package (macOS 14 Sonoma or newer), with no App Store sandbox because it's for personal use
- ✅ `scripts/build-app.sh` builds, ad-hoc signs and optionally installs to /Applications, and generates the app icon
- ✅ Uses Homebrew `ffmpeg`/`ffprobe`, plus optional `AtomicParsley`; the app shows an install banner if they're missing

**Done when:** `./scripts/build-app.sh --install` produces a launchable MangoFlicks.app.

## Phase 1: Core conversion ✅ (builds cleanly on your Mac; test AVI → HEVC .m4v passed)
**Goal:** drop a file in, get a file out that plays on every Apple device.

- ✅ Drag and drop of files and whole folders, plus a queue with progress, speed, cancel and retry
- ✅ Reads each file's tracks with ffprobe
- ✅ Smart video handling: copies H.264 and HEVC untouched; re-encodes anything else with the hardware encoder (VideoToolbox)
- ✅ Apple audio layout: AAC stereo (default) plus AC3 5.1 surround for each language; AC3 and E-AC3 are kept as-is
- ✅ Text subtitles and sidecar `.srt` files become mov_text; chapters are kept; output uses fast-start so it streams well
- ✅ Checks the output is full length before going any further
- ✅ First compile on your Mac (no errors or warnings) and a test conversion: HEVC with the hvc1 tag, AAC, embedded cover art, TV tags
- ⬜ Test the surround (AC3 5.1), subtitle and software-encoder paths with real files

**Done when:** an MKV with DTS audio and SRT subtitles, an AVI and a 4K HEVC file all play in the TV app, on an iPhone and on an Apple TV.

## Phase 1.5: Matching and the encoding queue ✅ (built and installed; needs a hands-on run)
**Goal:** drop files → automatic match → review → queue → you press Start → convert → tag → add to TV.

- ✅ Built and installed on your Mac with no errors or warnings; TMDb checked live with your key (films, TV search, season poster, episode details all decode)
- 🔧 **Encoding queue:** videos are matched and then wait. Add them to the queue one at a time or with "Queue All", drag to reorder, and press **Start Queue**. Encoding never starts by itself unless you turn on auto-start in Settings ▸ Workflow (off by default)
- 🔧 **Pause / Resume:** freezes the current encode in place with no work lost and holds the queue; Resume carries on from the same point
- 🔧 **Stop after current video** or **Stop now** (cancels the current video only)
- 🔧 Queue numbers on each row (#1, #2 …), a queue status bar, and Queue menu shortcuts (⌘↩ start, ⌥⌘P pause, ⌘E add selected)
- 🔧 **Uncertain matches wait for you:** a "Check match" badge appears, and the rest of the queue carries on; confirm with one click or pick another match
- 🔧 **Match picker:** search TMDb as a film or a TV show, with posters, years and descriptions, and pick the right one
- 🔧 **One show match per series:** picking the show for one episode applies it to the other episodes of that show in the queue
- 🔧 **Watch folders:** local or NAS folders are checked every 20 seconds; a new file is picked up once it stops growing, and processed files are remembered
- ✅ Your TMDb key is saved in the app's Settings on your Mac (not in any code or document)
- ⬜ Hands-on run with real films and a TV season

**Done when:** you drop a mixed folder of films and a TV season, fix any "Check match" items, queue them, press Start, pause and resume once, and everything ends up in the TV app.

## Phase 1.6: Interface, artwork, subtitles and categories ✅ (built and installed 2026-12-16; needs a hands-on run)
**Goal:** an Apple-style app with Liquid Glass, tool drawers like Pages and Pixelmator, and full control over artwork, subtitles and metadata.

- ✅ Liquid Glass styling on macOS 26 (frosted panels on older systems), blurred artwork background, Light / Dark / System appearance in Settings
- ✅ Drawers: Preview on the left (plays the video, or a frame scrubber for formats like MKV); Metadata, Output, Tracks and Chapters on the right, opened from the toolbar
- ✅ Queue as a landscape artwork grid or a list; TV episodes grouped by show in season and episode order (the queue runs in that order)
- ✅ Artwork style choice (portrait poster, landscape backdrop, season poster, episode still), an artwork browser with TMDb variations, a "Search the Web" button, and drag-and-drop artwork (files or images from the browser)
- ✅ Subtitles: keep built-in tracks, add several, set language, default and forced, burn one in (text or picture-based), drag in .srt/.ass/.vtt/.sup files, and search OpenSubtitles.com in the app (needs your free API key)
- ✅ Audio track choice with optional 5.1 surround; chapter editor (edit, add, or make one every 5, 10 or 15 minutes)
- ✅ Per-video processing mode (tags only, passthrough, convert), preset and destination; 4-stage progress (Converting, Tagging, Optimizing, Importing) shown on the Dock icon too
- ✅ Output names: films "Title (Year).m4v", episodes "Show S01E02.m4v"; after tagging the file is read back and any missing metadata is flagged
- ✅ Categories: Movie, TV Show, Home Video, Podcast, Education. Podcasts and courses are matched in Apple's podcast directory (no key); audio-only files become .m4a; home videos take your own title and the camera's year
- ✅ Every metadata field can be edited by hand; if/then rules in Settings ▸ Rules; Add Folder (⇧⌘O)
- ⬜ OpenSubtitles API key from you, then a live subtitle search test
- ⬜ Hands-on run with real files of each category

## Phase 1.7: Drag and drop, subtitle sources, AI and study subtitles ✅ (built and installed 2026-12-16)
- ✅ Drop an image onto any poster (from Finder, a browser, Photos or Preview) to replace the artwork
- ✅ Drop subtitle files onto a film to attach them; drop clips on the window or the Dock icon; Add Videos / Add Folder choosers
- ✅ Drawers can be resized by dragging their inner edge (double-click to reset)
- ✅ Subtitle search in Wyzie Subs, SubDL and OpenSubtitles together (keys in Settings ▸ Subtitles; Wyzie and OpenSubtitles keys saved and tested live)
- ✅ Subtitles next to the film or in a "Subs" folder are found before any online search; "Search the Web" opens subtitle sites
- ✅ Study subtitles: stack 2–4 languages, reading aids (romaji, hiragana, pinyin, Korean romanization), clean-up, Apple Translation (macOS 15+)
- ✅ Create subtitles with AI on this Mac (Apple's speech model on macOS 26, with an older on-device fallback), plus optional translation
- ⬜ Hands-on test of AI subtitles and study tracks with a real film
- Credit: subtitle ideas modelled on GetSubtitle (MIT)

## Phase 1.8: Closing the gap with iFlicks and Subler ✅ (built and installed 2026-12-16)
- ✅ Originals go to the Trash after a verified conversion (and TV import, when on). Permanent delete was removed, a stored
  "delete" setting now means Trash, and the Trash is never emptied. Per-video toggle in the Output drawer
- ✅ HDR10, HLG and Dolby Vision kept (see Phase 5)
- ✅ Automatic deinterlacing (see Phase 5)
- ✅ Picture subtitles to text with OCR (see Phase 5)
- ✅ TheTVDB as a second TV source, and remembered corrections (see Phase 2)
- ✅ Queue saved across restarts, notifications, menu-bar item, open at login (see Phase 6)
- ✅ AppleScript dictionary, `mangoflicks://` URL scheme and the `scripts/mangoflicks` command line
- ✅ Bundled ffmpeg option: `build-app.sh --bundle-ffmpeg <dir>` (static builds only)
- ✅ Smoke-tested on generated clips: HDR10 + PGS in MKV (OCR read all three test lines, HDR10 re-encode kept BT.2020/PQ and
  mastering data on both encoders), interlaced H.264 TS (detected, deinterlaced), the Dolby Vision profile 7 strip chain,
  and moving a file to the Trash and back
- ⬜ TheTVDB key from you, then a live TheTVDB test
- ⬜ Hands-on test with a real HDR / Dolby Vision film, a DVD rip and a Blu-ray with PGS subtitles
- Note: this Homebrew ffmpeg has no zscale filter, so "Tone-map HDR to SDR" keeps HDR and says so

## Phase 1.9: Progress, hang protection and the splash screen ✅ (built and installed 2026-12-17, version 0.4.0)
- ✅ The "stuck" report was a 2.8 GB copy to the NAS at about 9.6 MB/s with no progress shown. The copy now runs in 8 MB
  chunks with percentage, speed and time left on the card, the Dock and the menu bar, and can be paused or cancelled
- ✅ Watchdog: no ffmpeg progress, or no data taken by the network drive, for 2 minutes fails the video and leaves the
  original untouched. The interlace check is capped at a minute
- ✅ Faster OCR: rendered at most 1280 wide, and only frames where the subtitle changes are saved (16 s test clip: 52 s → under 1 s)
- ✅ Splash screen from Eugene's mango artwork with title, version, creator and credits, 5 seconds then a fade (none with
  Reduce Motion). The PNG's transparent areas stay see-through, with the shadow following the artwork. Setting in General,
  and the same panel as About MangoFlicks
- ⬜ Watch a real copy to the NAS show its progress
- ✅ Repo docs for distribution (2026-12-17): README rewritten, docs/FEATURES.md, docs/DESCRIPTION.md, docs/COMPARISON.md,
  docs/DEVELOPMENT.md, two screenshots and a comparison chart in docs/screenshots, .gitignore
- ✅ 0.4.1 (2026-12-17): static ffmpeg 9.1, ffprobe and AtomicParsley built from official sources and bundled in the
  app (scripts/build-tools.sh), so the download needs no Homebrew. Notices, licences, Acknowledgements menu item, and the
  source archives attached to each release. Smoke test with only the bundled tools: HEVC VideoToolbox, libx265, HDR → SDR
  with zscale, SRT burn-in, PGS OCR, AC3 5.1 and AtomicParsley cast tags all pass
- ✅ Queue reordering (2026-12-17): drag in grid and list, Move to Top / Up / Down / Bottom (⌥⌘↑ ⌥⌘↓), whole groups,
  multi-selection, running video stays put, order saved in queue.json
- ⬜ Drag-to-reorder tried by hand (the background test tool can't start a macOS drag; the menu moves were checked in the app)
- ⬜ Universal (Intel) build of the app and the tools
- ✅ 0.4.2 (2026-12-17): editing several selected videos at once in every drawer, with "Mixed" values, numbering
  episodes in queue order and one-step undo; Queue ▸ Select All Videos; season and episode typed as numbers; a search
  button beside the title and show (⌘F) that opens a search window with live results, season and episode fields for
  TV, double-click to use, and one show applied to every selected episode.

## Phase 2: Metadata and artwork ✅ (needs real-world testing)
**Goal:** every film and episode shows the right title, poster and details in the TV app.

- ✅ File-name recognition: `Film.Name.2019.1080p…`, `Show.S02E05…`, `Show 2x05`, and the parent folder name for vague file names
- ✅ TMDb lookup for **films**: title, year, genre, plot, cast, director, poster
- ✅ TMDb lookup for **TV**: show, season, episode, episode title, plot, network, guest stars, director, season poster
- ✅ Everything can be edited by hand; drop your own artwork onto the poster
- ✅ iTunes tags written into the file: media kind, show, season, episode, HD flag, cover art, and cast and director (via AtomicParsley)
- 🔧 "Pick the right match" sheet when TMDb returns several candidates (moved to Phase 1.5)
- 🔧 One show match applied to every episode of a season (moved to Phase 1.5)
- ✅ Artwork picker: choose between posters, backdrops and episode stills (Phase 1.6), now with TheTVDB artwork too
- ✅ Remember corrections: a picked or confirmed match is stored for the file-name pattern (show name, or title and year)
  and reused next time (2026-12-16)
- ✅ TheTVDB v4 as a second TV source: "TMDb first" or "TheTVDB first" in Settings ▸ Metadata (2026-12-16)

**Done when:** 20 mixed real files are matched correctly, or fixed in one click.

## Phase 3: Delivery to the TV app ✅ (needs testing on your setup)
**Goal:** finished files appear in the TV app wherever you want them.

- ✅ Adds to the TV app on this Mac (AppleScript, with the "Automatically Add to TV" folder as a fallback)
- ✅ Adds to the TV app on **another Mac** through that Mac's shared "Automatically Add to TV" folder
- ✅ Optional removal of originals: keep, or move to the Trash (never emptied), only after verification and a successful import
- ⬜ Check Home Sharing streaming to each Apple TV, and Finder sync to iPhone and iPad
- ⬜ Option to skip "Copy to Media folder" duplication on this Mac (keep the file where it was saved)

**Done when:** a converted film appears on both Macs' TV apps and plays on an Apple TV through Home Sharing.

## Phase 4: Network drives ✅ basics / ⬜ hardening
**Goal:** sources and destinations on a NAS or another Mac work as reliably as local disks.

- ✅ Save to any folder, including network shares (toolbar "Save to" button, and Settings)
- ✅ Network destinations: encode on this Mac, then copy across under a hidden name and rename when complete
- ✅ Sources on network shares are read directly, with a clear error if a share isn't connected
- ⬜ Remember each share's `smb://` address and reconnect it automatically before a job starts
- ⬜ Check free disk space in the local work folder before encoding (4K remuxes can be 50 GB or more)
- ⬜ Survive a share dropping mid-copy: retry, then resume or report clearly
- ⬜ Option to copy a network source to this Mac first, for slow or Wi-Fi-only NAS setups

**Done when:** a 20-file batch from your NAS to your NAS completes with the Wi-Fi briefly dropped partway through.

## Phase 5: Encoding options and edge cases ✅ presets / ⬜ edge cases
**Goal:** the right result for unusual sources.

- ✅ Presets: Smart, All devices (H.264 1080p), HEVC to H.264 (keeps size), Apple TV 4K (HEVC), Small file (HEVC 720p), Custom
- ✅ Custom options: codec, maximum resolution, quality, stereo bitrate, surround on or off, subtitles on or off, copy-if-compatible, hardware or software encoder
- ✅ HDR10 / HLG / Dolby Vision: HEVC Main10 with BT.2020 tags and mastering display / MaxCLL when re-encoding (H.264
  presets switch to HEVC with a note); DV profile 5 copied as dvh1 and 8.x as hvc1 with the dvcC box; profile 7 keeps its
  HDR10 base layer; optional tone-map to SDR when zscale exists (2026-12-16)
- ✅ Deinterlace automatically: field order, or an idet pass for MPEG-2 / VC-1 / H.264 when unknown; bwdif before scaling;
  interlaced H.264 is re-encoded; Automatic / Always / Never plus a per-video override (2026-12-16)
- ✅ Image subtitles (PGS/VobSub/DVB): "Convert to text (OCR)" with Vision is the default, burn-in is the alternative (2026-12-16)
- ⬜ Preferred audio and subtitle languages (for example, English first, drop commentary tracks)
- ⬜ Per-file preset override from the queue

**Done when:** a test set (HDR 4K, interlaced DVD, PGS-subtitled Blu-ray, multi-language MKV) converts correctly.

## Phase 6: Automation ⬜
**Goal:** MangoFlicks runs without you touching it.

- 🔧 Watch folders (local or NAS): new downloads are converted and delivered automatically (moved to Phase 1.5)
- ✅ Queue saved across restarts in ~/Library/Application Support/MangoFlicks/queue.json (2026-12-16)
- ✅ Mac notifications when a job finishes or fails and when the queue is done, plus a menu-bar item showing progress (2026-12-16)
- ✅ Option to open at login (2026-12-16)
- ✅ AppleScript, URL scheme and command line (2026-12-16)

**Done when:** dropping a file into the watched NAS folder ends with it in the TV app, with no clicks.

## Phase 7: Polish and reliability ⬜
- ⬜ Unit tests for the file-name parser and the ffmpeg command builder
- ⬜ Log viewer (full ffmpeg output for failed jobs) and "Reveal log" in the row menu
- ✅ Bundle a static ffmpeg inside the app so no Homebrew is needed: `--bundle-ffmpeg <dir>` (2026-12-16)
- ⬜ Final app icon and visual polish; keyboard shortcuts throughout
- ⬜ Optional Developer ID signing and notarisation if you want to copy it to other Macs easily

---

## Suggested order from here
1. Try Phases 1.5 and 1.6 with real films, a TV season, a home video and a podcast, and tell me what feels off.
2. Test Phases 2 and 3 on your setup (TV app on both Macs, Home Sharing to the Apple TVs).
3. Phase 4 hardening (auto-reconnect and disk-space checks), since your library lives on network drives.
4. The rest of Phase 6 (queue saved across restarts, notifications, menu-bar item).
5. Phase 5 edge cases and Phase 7 polish as real files expose them.
