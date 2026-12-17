<p align="center">
  <img src="docs/splash-preview.png" alt="MangoFlicks" width="720">
</p>

<h1 align="center">MangoFlicks</h1>

<p align="center"><strong>Films and TV shows, ready for every Apple screen.</strong></p>

<p align="center">
  <a href="https://github.com/akiwumi/mangoflicks/releases/latest/download/MangoFlicks.zip"><strong>⬇&nbsp;&nbsp;Download MangoFlicks for Mac</strong></a>
  <br>
  <sub>Free · macOS 14 or newer · <a href="https://github.com/akiwumi/mangoflicks/releases">or browse all releases</a></sub>
</p>

MangoFlicks is a Mac app that turns your films and TV episodes into Apple-ready `.m4v` files and puts them in the TV
app. Drop in an MKV, AVI, WMV, TS, MOV or MP4 and it finds the title on TMDb or TheTVDB, picks the artwork, keeps every
audio language and subtitle it can, converts only what has to be converted, and delivers the finished file to the TV
app on this Mac or on another Mac in the house. From there it streams to every Apple TV and syncs to iPhone and iPad.

New to this? Download the app above and follow [Install](#install). Developers can [build from source](#build-from-source).

## Screenshots

<p align="center">
  <img src="docs/screenshots/hero.png" alt="The queue as an artwork grid, with one film converting and the Metadata drawer open" width="900">
  <br>
  <sub>The queue as an artwork grid. Films and TV episodes are matched with real artwork, one video is converting, and the Metadata drawer is open.</sub>
</p>

<p align="center">
  <img src="docs/screenshots/editor.png" alt="The list view with the Tracks drawer showing audio and subtitle options" width="900">
  <br>
  <sub>The list view with the Tracks drawer: 5.1 audio, a Blu-ray picture subtitle set to be read into text, and a text subtitle that can be burned in.</sub>
</p>

## Why MangoFlicks

A file that plays on a Mac often won't play on an Apple TV, and a file without tags turns up in the TV app as a grey
tile with a file name. MangoFlicks deals with both in one step. It copies the video untouched when Apple devices can
already play it, which is fast and loses nothing, and re-encodes with the Mac's own hardware only when they can't. It
tags the result properly, so films and episodes look as they should in the TV app. It also handles the awkward parts:
HDR and Dolby Vision, interlaced TV recordings, Blu-ray picture subtitles, network drives and a queue you can leave
running overnight.

## Features

The full list is in [docs/FEATURES.md](docs/FEATURES.md). In short:

**Matching and metadata**
- Recognises films and episodes from the file name (`Film.Name.2019.1080p…`, `Show.S02E05…`, `Show 2x05`) and the folder name
- Looks up TMDb, with TheTVDB as a second source for TV shows, and remembers the matches you correct
- Fills in title, year, genre, plot, cast, director, show, season, episode, network and guest stars, all editable
- A search button beside the title opens a search window that fills with results as you type
- Select several videos and edit them all at once: genre, show, season, artwork, preset, tracks and more
- Home videos, podcasts and education series as their own kinds, and if/then rules that set tags automatically

**Artwork**
- Browse every poster and landscape variation from TMDb and TheTVDB, in any language
- Drop your own image onto the artwork well, or search the web for one

**Conversion and presets**
- H.264 and HEVC are copied without re-encoding. Anything else is encoded with VideoToolbox hardware
- Presets for all Apple devices, Apple TV 4K and small files, plus a Custom preset for codec, resolution, quality and audio
- Chapters are kept, and the file is written with iTunes tags and fast start for smooth streaming
- Progress for every step, including the copy to a network drive with speed and time left

**HDR and Dolby Vision**
- HDR10, HLG and Dolby Vision are kept, with their colour data and mastering values
- Interlaced video is found and deinterlaced automatically when it's re-encoded

**Audio**
- An AAC stereo track for every language, so it plays anywhere, plus an AC3 5.1 track for surround systems
- DTS, TrueHD and FLAC become AC3. AC3 and E-AC3 are kept as they are

**Subtitles**
- Text subtitles and sidecar `.srt` files are kept, as many languages as the file has
- Picture subtitles from Blu-ray, DVD and TV recordings are read into text with Apple's Vision OCR, or burned in
- Search OpenSubtitles, SubDL and Wyzie Subs from inside the app
- Create subtitles from the audio with on-device speech recognition
- Study subtitles that show two to four languages at once, for language learners

**Delivery to the TV app**
- Adds each finished file to the TV app on this Mac
- Or copies it into the shared "Automatically Add to TV" folder of another Mac
- Optionally moves the original to the Trash once the new file is verified. The Trash is never emptied

**Network drives**
- Saves to a NAS or a shared folder. It encodes on this Mac first, then copies the finished file across
- A watchdog stops any step that makes no progress for 2 minutes and leaves the original untouched

**Queue and automation**
- Drag and drop files and folders, watch folders, and start, pause or resume the queue at any point
- Reorder the queue by dragging cards or rows, or with Move Up and Move Down (⌥⌘↑ and ⌥⌘↓). Whole shows move too
- The queue survives a restart. Notifications and a menu-bar item show what is happening
- AppleScript, a `mangoflicks://` URL scheme and a command line

**Interface**
- A native SwiftUI app with an artwork grid and a list view, a preview drawer, and drawers for metadata, tracks and output
- A plain Mac design: a sidebar (All Videos, Films, TV Shows, To Convert, Converting, Done), a poster grid and the details on the right
- Your own poster: drop an image on a film, or press Choose Image…, and it is used at once. Looking the film up again never replaces it
- Follows the Mac's light or dark mode (or pick one), a splash screen and an About panel
- Add more films while the encoder is running: they join the end of the queue

## How it compares

<p align="center">
  <img src="docs/screenshots/comparison.png" alt="Feature comparison of MangoFlicks, iFlicks 3, Subler, HandBrake and Permute 3" width="100%">
</p>

<details>
<summary>The same comparison as a table</summary>

Legend: ✅ yes · ◐ partly · — no · ? not stated in the app's official listing

| Feature | MangoFlicks | iFlicks 3 | Subler | HandBrake | Permute 3 |
|---|---|---|---|---|---|
| Drag & drop files and folders | ✅ | ✅ | ✅ | ✅ | ✅ |
| Watch folders | ✅ | ✅ (Plus) | — | — | ? |
| Queue with manual start, pause, reorder | ✅ | ✅ | ✅ | ✅ | ✅ |
| Film & TV metadata lookup | ✅ TMDb + TheTVDB | ✅ TMDb + TheTVDB | ✅ TMDb, TheTVDB, iTunes | — | — |
| Artwork choice incl. wide TV art | ✅ | ✅ | ◐ | — | — |
| Edit many videos at once | ✅ | ? | ◐ | — | — |
| Home video, podcast, education kinds | ✅ | ? | ◐ manual | — | — |
| If/then rules | ✅ | ✅ (Plus) | — | — | — |
| Lossless H.264/HEVC passthrough | ✅ | ✅ | ✅ remux | — | ? |
| Hardware encoding (VideoToolbox) | ✅ | ✅ | — (doesn't encode video) | ✅ | ✅ |
| Device presets + custom | ✅ | ✅ | — | ✅ | ✅ |
| AAC stereo + 5.1 surround | ✅ | ✅ | ◐ | ✅ | ? |
| Keeps HDR10 / HLG / Dolby Vision | ✅ | ✅ | ◐ when copying | ✅ | ? |
| HDR → SDR tone-mapping | ✅ | ? | — | ✅ | ? |
| Automatic deinterlacing | ✅ | ? | — | ✅ | ? |
| Chapters (keep / edit) | ✅ | ✅ | ✅ | ✅ | ? |
| Soft subtitles (multiple) | ✅ | ✅ | ✅ | ✅ | ? |
| Burn-in subtitles | ✅ | ? | — | ✅ | ? |
| Online subtitle search | ✅ 3 services | ✅ | — | — | — |
| Picture subtitles → text (OCR) | ✅ | ? | ✅ | — | — |
| AI subtitles from audio (on-device) | ✅ | — | — | — | — |
| Study subtitles (2–4 languages) | ✅ | — | — | — | — |
| Add to TV app on this Mac | ✅ | ✅ | ? | — | ? |
| Add to TV app on another Mac | ✅ | — | — | — | — |
| NAS-aware saving (encode locally, then copy) | ✅ | ◐ | ◐ | ◐ | ◐ |
| Move originals to Trash after verifying | ✅ | ? | — | — | ? |
| AppleScript / command line | ✅ | ✅ (Plus) | ? | ◐ CLI | ? |
| Queue kept after restart | ✅ | ? | ? | ✅ | ? |
| Notifications / menu-bar progress | ✅ | ? | ? | ✅ | ? |
| Single app, no extra installs | ✅ ffmpeg built in | ✅ | ✅ | ✅ | ✅ |
| Price | Free | Subscription ($9.49/yr Basic, $18.49/yr Plus) or $34.99 for 3.x | Free, open source | Free, open source | $19.99 (or Setapp) |

</details>

Compared on 17 December 2026: MangoFlicks 0.4.2 against each app's official listing (iFlicks 3.10, Subler 1.9.1,
HandBrake 1.11.2, Permute 3.11.9). "?" means the listing doesn't mention it; the feature may still exist. Prices may change.

Sources: [iFlicks](https://apps.apple.com/us/app/iflicks/id408937559) ·
[Subler](https://github.com/SublerApp/Subler) · [HandBrake](https://handbrake.fr) ·
[Permute 3](https://apps.apple.com/ca/app/permute-3/id1444998321).
More detail in [docs/COMPARISON.md](docs/COMPARISON.md).

## Requirements

- macOS 14 Sonoma or newer. On-device AI subtitles use Apple's newer speech engine on macOS 26 and the older one before it
- A Mac with Apple silicon. Intel Macs should build from source but haven't been tested
- Nothing else. ffmpeg, ffprobe and AtomicParsley are built into the downloaded app

## Install

1. **Download** [MangoFlicks.zip](https://github.com/akiwumi/mangoflicks/releases/latest/download/MangoFlicks.zip)
   (about 32 MB) and double-click it to unzip. You get `MangoFlicks.app`.
2. **Drag MangoFlicks.app into your Applications folder.**
3. **Open it the first time.** MangoFlicks isn't notarised by Apple yet, so macOS blocks it the first time. Either:
   - right-click (or Control-click) MangoFlicks in Applications, choose **Open**, then **Open** again; or
   - try to open it once, then go to **System Settings ▸ Privacy & Security**, scroll down and click **Open Anyway**.

   You only need to do this once.
4. **Add a TMDb key.** Make a free account at <https://www.themoviedb.org>, get an API key at
   <https://www.themoviedb.org/settings/api>, and paste it into MangoFlicks under **Settings ▸ Metadata**.
5. **Drop in a video.** The first time a file is added to the TV app, macOS asks whether MangoFlicks may control "TV".
   Click **OK**.

## Optional setup

- A TheTVDB key (<https://thetvdb.com/api-information>) in Settings ▸ Metadata, with a Test button to check it.
- OpenSubtitles, SubDL or Wyzie Subs keys in Settings ▸ Subtitles, for subtitle search.
- Where converted files go, in **Settings ▸ General**. A network drive works too.

## Streaming to Apple TV, iPhone and iPad

- **Apple TV:** turn on Home Sharing on the Mac (System Settings ▸ General ▸ Sharing ▸ Media Sharing ▸ Home Sharing) and on
  the Apple TV (Settings ▸ Users and Accounts ▸ Home Sharing). The library then shows up in the Computers app on the Apple TV.
- **iPhone and iPad:** connect the device, select it in Finder, open the Movies or TV Shows tab and sync.

## Scripting and the command line

AppleScript:

```applescript
tell application "MangoFlicks"
    add files {"/Users/me/Movies/Film.mkv", "/Users/me/Downloads/Show S01"}
    start queue
    queue status
end tell
```

The other commands are `pause queue`, `resume queue` and `stop queue`.

URL scheme: `mangoflicks://add?path=/Users/me/Movies/Film.mkv` (repeat `path` for more files, add `&start=1` to start),
`mangoflicks://start`, `mangoflicks://pause`, `mangoflicks://resume` and `mangoflicks://stop`.

Command line, through `scripts/mangoflicks` (copy it onto your PATH):

```bash
mangoflicks add ~/Movies/Film.mkv
mangoflicks start
mangoflicks status
```

## Privacy

- Your API keys stay in the app's settings on your Mac. The OpenSubtitles password is kept in the Keychain.
- Text recognition (OCR) and AI subtitles run on the Mac. No audio or video leaves it.
- The only network requests are to the metadata and subtitle services you set up, to fetch titles, artwork and subtitles.
- There is no analytics and no account.

## Credits and attributions

- This product uses the TMDB API but is not endorsed or certified by TMDB. Film and TV metadata and artwork come from
  [The Movie Database](https://www.themoviedb.org).
- TV metadata and artwork also come from [TheTVDB](https://thetvdb.com). Please consider adding missing information or
  subscribing.
- Video work is done by [FFmpeg](https://ffmpeg.org) with x264, x265, zimg and libass. Cast and crew tags are written by
  [AtomicParsley](https://github.com/wez/atomicparsley). Both are built into the app from their official sources and are
  GPL software. Versions, licences and the source archives are listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md),
  and in the app under **MangoFlicks ▸ Acknowledgements**.
- Subtitle search ideas (SubDL search with season-pack unpacking, local-first subtitle discovery, manual search links) are
  modelled on [GetSubtitle](https://github.com/fpenguin/getsubtitle) by David Hahn, MIT License.

## License

No licence has been chosen yet for MangoFlicks' own code. Until one is added, all rights are reserved by the author.

The tools bundled in the app (ffmpeg, ffprobe, AtomicParsley) are GPL software. They run as separate programs and keep
their own licences, which are included with the app. MangoFlicks' own code can use whatever licence its author picks;
GPL-3.0 for the whole app is the simplest choice if you want no doubt at all. This is not legal advice.

## Disclaimer

Only convert media you own or have the right to use. MangoFlicks doesn't remove copy protection and isn't affiliated
with Apple, TMDB, TheTVDB or any of the apps named above.

## Build from source

Needs Xcode or the Command Line Tools, and macOS 14 or newer.

```bash
git clone https://github.com/akiwumi/mangoflicks.git
cd mangoflicks
brew install cmake pkgconf meson ninja autoconf automake libtool   # build tools only
./scripts/build-tools.sh            # builds static ffmpeg, ffprobe and AtomicParsley from source (a few minutes)
./scripts/build-app.sh --install
```

This builds the app with the tools inside and installs it in `/Applications`. Leave out `--install` to build into
`./build` only. To skip the tools, run `brew install ffmpeg atomicparsley` and build with `--no-tools`; the app then
uses Homebrew's copies. To make the download zip, run `ditto -c -k --keepParent build/MangoFlicks.app build/MangoFlicks.zip`.

## Development

Building, the bundled tools and the project layout are described in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

Created by Eugene Akiwumi. © 2026 Eugene Akiwumi.
