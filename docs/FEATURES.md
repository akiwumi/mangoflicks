# MangoFlicks features

Version 0.7.5. Everything below is built into the app, including the tools it needs: nothing else has to be installed.

## Matching and metadata

- **File-name recognition.** Reads `Film.Name.2019.1080p…`, `Show.S02E05…` and `Show 2x05`, and falls back to the parent
  folder's name when the file name is vague.
- **TMDb lookup** for films and TV episodes: title, year, genre, age rating (for your Mac's region, else the US one), plot, cast, director, show, season, episode number,
  episode title, network, guest stars and the season poster.
- **TheTVDB as a second TV source.** It is asked when TMDb has no match or doesn't know the episode, or first if you
  prefer it. It also adds more artwork.
- **Remembered corrections.** When you pick or confirm a match, MangoFlicks remembers it for that show or film name.
- **Check match.** Uncertain matches are flagged so you can confirm them, or held back from the queue until you do.
- **Other kinds.** Home videos, podcasts and education series are tagged as their own media kinds. Podcasts and
  education series are looked up in Apple's podcast directory.
- **If/then rules** that set tags automatically, for example a genre or a kind for everything from one folder.
- **Everything is editable** in the Metadata drawer, and the file name it will be saved as is shown as you type.
  Season and episode numbers are typed in directly.
- **Title search.** The magnifying glass beside a title or show name (or ⌘F) opens a search window that is already
  searching for what you typed, and updates the results with posters, year and plot as you type. For TV you set the
  season and episode there too. Return or a double-click uses the result.
- **Edit many videos at once.** Select several videos (⌘-click, ⇧-click or Queue ▸ Select All Videos, ⌥⌘A) and every
  drawer edits them together: kind, show, season, year, genre, cast, artwork, processing mode, preset, deinterlacing,
  destination, the TV app and Trash options, audio and subtitle choices, and chapters. Values that differ show
  "Mixed" and are left alone unless you change them. Episodes can be numbered in queue order from any number, a show
  picked in the search window applies to every selected episode by its own season and episode, and ⌘Z undoes a change
  for all of them in one step.

## Artwork

- **Artwork browser** with every poster and landscape variation from TMDb and TheTVDB, filtered by language.
- Portrait posters or landscape art for films and for TV episodes, set in Settings ▸ Appearance.
- **Your own artwork:** drop an image onto the artwork well, choose a file, or search the web from the browser.
- **One poster for many videos.** Select several and drop an image on any of them, or use Set Poster in the select bar,
  the right-click menu or the Info panel, with an image file or a poster from TMDb or TheTVDB. ⌘Z undoes it for all.

## Conversion

- **Smart passthrough.** H.264 and HEVC video is copied untouched, which is fast and loses no quality.
- **Hardware encoding** with VideoToolbox for everything else, with a software encoder as an option.
- **Presets:** Smart (fastest), All Apple devices (H.264 up to 1080p), HEVC to H.264 (re-encodes H.265 films as
  H.264 at their own size, HDR turned into SDR), Apple TV 4K (HEVC, keeps 4K and 10-bit), Small file (HEVC 720p) and Custom.
- **Custom preset:** codec, maximum resolution, quality, stereo bitrate, surround on or off, subtitles on or off, and
  whether compatible video is copied as it is.
- **Every tag the TV app and iTunes know**, in sections you can open and close: tagline, release or air date,
  advisory, definition, star rating, season description; Cast & Crew (actors, directors, co-directors, producers,
  screenwriters, as tokens); Sorting (album, grouping, artist, album artist, composer, studio, network, sort names,
  disc and track numbers, DVD order); Advanced (content ID, episode ID, genre ID, iTunes account, purchase and
  creation dates, copyright, encoded by, encoding tool, XID, Finder tags). Lookups fill the tagline, dates,
  producers, screenwriters, studio and season description.
- **Settings tab** in the details panel, per video: preset, destination (with the folders you used recently
  and Choose…), file name, move the original to the Trash, add to the TV app, and where the file comes from and goes.
- **Processing modes** per video: tags only, passthrough, or convert with the preset.
- **Chapters** are kept and can be edited.
- **TV app tags and fast start**, so files stream well and look right in the TV app: media kind, title, year, genre,
  short and long description, HD flag, cover art, cast and directors (Cast & Crew), the age rating, and sort names that skip "The",
  "A" and "An". TV episodes also get the show, season, episode number and ID, network, and the album
  "Show, Season 2" that the TV app's own episodes use.
- **A completeness check** after every conversion. A file shorter than the original fails, and the original is left alone.

## HDR, Dolby Vision and interlacing

- **HDR10 and HLG are kept**, with BT.2020 colour tags, mastering display values and content light levels. Re-encoded
  HDR becomes HEVC 10-bit even when the preset says H.264.
- **Dolby Vision** profiles 5 and 8 are copied with their Dolby Vision box. Profile 7 from Blu-ray doesn't play in the TV
  app, so its HDR10 base layer is kept.
- **Tone-map to SDR** in the Custom preset, with the zscale filter in the built-in ffmpeg.
- **Automatic deinterlacing** with bwdif. Interlaced video is found from the field order or a brief check of 500 frames.
  Automatic, Always or Never, globally or per video.
- HDR, Dolby Vision and Interlaced badges on the cards.

## Audio

- An **AAC stereo** track for every language, so the file plays anywhere.
- An **AC3 5.1** track for surround systems. DTS, TrueHD and FLAC become AC3. AC3 and E-AC3 are kept as they are.
- Choose which languages to keep, and whether to keep surround, in the Tracks drawer.

## Subtitles

- **Text subtitles are kept**, in every language the file has, along with sidecar `.srt` files next to the video.
- **Timing that fits.** Subtitle files are compared with the speech in the film before converting. Ones made for
  another release (another speed, start or cut) are corrected; ones that don't fit at all are pointed out.
- **Files found by title:** subtitles next to a film are picked up by title and year, whatever the release is called.
- **Any text encoding.** Subtitle files are converted to UTF-8 first, so accents and non-Latin letters aren't lost.
- **Made for Apple's players:** the subtitles you add come first in the menu and forced ones last, and the finished
  file is checked to hold every line.
- **Picture subtitles to text.** PGS (Blu-ray), VobSub (DVD) and DVB (TV) subtitles are read with Apple's Vision OCR,
  keeping their language and forced flag. Only frames where the subtitle changes are read, so it is quick.
- **Burn-in** for one subtitle track, text or picture.
- **Online search** in OpenSubtitles, SubDL and Wyzie Subs, with downloads added as tracks.
- **AI subtitles** created from the audio with on-device speech recognition.
- **Study subtitles:** stack two to four languages in one track, add reading aids, or translate a missing language.
- Default and forced flags per track.

## Delivery to the TV app

- **This Mac:** each finished file is added to the TV app automatically, with a fallback to the "Automatically Add to
  TV" folder if AppleScript is blocked.
- **Another Mac:** the file is copied into that Mac's shared "Automatically Add to TV" folder.
- **Originals to the Trash** (optional). One switch at the bottom of the sidebar covers every video in the list and new
  ones, and each video can be changed on its own. Each original goes as soon as its own video is done, only after the new file has been verified and, if
  importing is on, added to the TV app. MangoFlicks never deletes an original outright and never empties the Trash. If the new file may be missing
  part of the video, the original is kept and the video says so.

## Network drives

- **Save anywhere**, including a NAS or a shared folder on another Mac.
- **Encode locally, then copy.** The file is encoded on this Mac and copied across in 8 MB chunks under a hidden name,
  then renamed when complete.
- **Copy progress** with percentage, speed and time left. The copy can be paused or cancelled.
- **Stall watchdog.** If ffmpeg or the network drive makes no progress for 2 minutes, the video fails with a clear note
  and the original stays where it is.

## Queue and automation

- **Drag and drop** files and folders onto the window or the Dock icon.
- **Watch folders** that pick up new files once they have finished downloading or copying.
- **Start, pause, resume and stop** the queue, or stop after the current video. Pausing freezes the encode in place.
- **Reorder the queue.** Drag cards in the grid or rows in the list, or use Move to Top, Move Up, Move Down and Move to
  Bottom (⌥⌘↑ and ⌥⌘↓, with ⇧ for top and bottom). Several selected videos move together. A whole show, Films or Home
  Videos moves from the group's header menu, or by dragging a card onto another group. The queue runs in exactly the
  order shown, and the order is saved with it. A video already being converted stays where it is.
- **Auto-start** when videos are added, if you want it.
- **The queue survives a restart.** Unfinished videos come back ready, finished ones keep their notes.
- **Notifications** for a finished video (with its poster), a failed one and a finished queue.
- **Menu-bar item** showing the current video and its progress, with Start, Pause and Resume.
- **Open at login.**

## Scripting

- **AppleScript:** `add files`, `start queue`, `pause queue`, `resume queue`, `stop queue` and `queue status`.
- **URL scheme:** `mangoflicks://add?path=…`, `start`, `pause`, `resume` and `stop`.
- **Command line:** `scripts/mangoflicks add | start | pause | resume | stop | status`.

## Interface

- Native SwiftUI for macOS 14 and newer.
- **One window, plain Mac design.** A sidebar with All Videos, Films and TV Shows, and To Convert, Converting and
  Done, with counts. A poster grid in the middle and the selected video's details on the right.
- **Poster grid.** Each video shows its poster, title and one status line: Ready, Needs a poster, Check the match,
  Waiting, Converting with its percentage, or Done. Search from the toolbar.
- **Your own poster.** Drop a JPG or PNG on a video in the grid or on the poster in the details, paste one, or press
  Choose Image…. It is used at once, the grid shows "Ready · your poster", it goes into the converted file, and a new
  lookup never replaces it. "Use the Original" goes back to the looked-up poster.
- **Details, Output, Tracks and Chapters** for the selected video, with Convert This Video at the bottom.
- **Settings** button in the toolbar (or ⌘,).
- Progress for every step in the grid and in a small box at the bottom of the sidebar, with Pause and Stop.
- **Light and dark** follow the Mac's appearance by default (including Auto), or pick one in Settings ▸ Appearance.
- **Add while converting.** Drop or choose more films while the encoder runs: they join the end of the queue and
  convert after the ones already waiting.
- **Splash screen** at launch (can be turned off) and an About panel.
- **Settings** for workflow, appearance, general, TV app, encoding, metadata, subtitles, rules and tools.

## Tools

- **Built-in tools.** ffmpeg 9.1, ffprobe and AtomicParsley come inside the app, built from source as static programs.
  Homebrew or a folder you choose are only used by builds made without them.
- **Acknowledgements** in the MangoFlicks menu list every bundled component and its licence.

## Panels, output setup and rules (iFlicks review)

- **Details column in five panels:** Output, Info, People, Tracks and Chapters, picked from icons at the top or with ⌘⌥1 to ⌘⌥5. The poster shows on Info only. Sorting and Advanced tags open from **All Tags…** at the bottom of Info.
- **Settings in seven tabs:** General, Output, Lookup, Subtitles, Watch Folders, Rules and Advanced.
- **Output:** saved destinations with names, used first in every video's Destination menu; default folders for films and for TV; file name patterns built from tokens such as {Title}, {Year}, {Show} and {S00E00}, where a / makes folders; presets you can create, duplicate, edit, import and export.
- **Lookup:** a TMDb key is built into the app at build time (from `MANGOFLICKS_TMDB_KEY` or a git-ignored `.tmdb-key` file). A key typed in Settings wins. Also the ratings country and adult titles.
- **Watch folders:** each folder can have its own destination and preset.
- **Menus:** Controls (Start, Pause, Stop, Next and Previous Video) and Video (look up again or on one source, choose match, load or merge details from the file name or the file's tags, run rules again, show in Finder or the TV app).
- **Rules:** run when a video is added or after its details are looked up. Conditions include file size, bit rate, width, height, codec and track counts. Actions set any common tag, the file name, preset or folder, remove surround audio or subtitles, keep one language, or use the description as tagline. Text takes {tokens} and a text function.
- **Tracks:** per-track volume (±12 dB) and Play This Track First. **Chapters:** import and export chapter lists (plain or OGM), number all titles.
- **Advanced:** Clear Cache for the grid's video frames.

## Start, select and progress

- **Start** in the toolbar converts everything that's ready. While converting it becomes **Pause** or **Resume**, with **Stop** beside it.
- **⌘A** selects every film in the grid (text fields keep their own ⌘A).
- **Select** in the toolbar puts a checkbox on every poster. Click films to pick them, then Look Up, Set Poster, Edit Together (in the details panel), Convert, or Select All and Select None from the bar at the bottom. Esc or Done leaves select mode.
- After converting, each poster and the sidebar's activity box say which step is running (tagging and checking, saving to the folder or drive, adding to the TV app), with a progress bar, the copy speed and time left while saving, and what comes next.
