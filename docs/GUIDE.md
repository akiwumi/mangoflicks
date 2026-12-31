# MangoFlicks guide

Version 0.7.6. How to install MangoFlicks and use it, step by step.

**Contents:** [Install MangoFlicks](#install-mangoflicks) · [If your Mac won't open it](#if-your-mac-won-t-open-it) · [The window](#the-window) · [Add your films](#add-your-films) · [Check the details](#check-the-details) · [Where it goes and what it's called](#where-it-goes-and-what-it-s-called) · [Sound, subtitles and chapters](#sound-subtitles-and-chapters) · [Work on many films at once](#work-on-many-films-at-once) · [Convert](#convert) · [Settings worth knowing](#settings-worth-knowing) · [How MangoFlicks compares](#how-mangoflicks-compares) · [Credits](#credits)

## Install MangoFlicks

Open MangoFlicks.dmg and drag MangoFlicks onto the Applications folder beside it, as the arrow shows. Then eject the disk image. Everything the app needs, including the video tools and a TMDb key for looking up films, is already inside it.

## If your Mac won't open it

MangoFlicks is not signed by Apple, so the first time you open it macOS stops it and says it can't check the app for malicious software, or that the app was not opened. Nothing is wrong with the app. Apple simply has no record of it. You only have to let it through once.

1. Open MangoFlicks from Applications. When the warning appears, click Done (or OK). Don't click Move to Trash.
2. Open System Settings and choose Privacy & Security in the sidebar.
3. Scroll down to Security. You'll see a line saying MangoFlicks was blocked, with an Open Anyway button. Click it. The button is only there for about an hour after the warning, so if it has gone, open the app again first.
4. Type your Mac's password or use Touch ID, then click Open Anyway (or Open) once more.

From then on MangoFlicks opens like any other app. On older versions of macOS you can also Control-click the app in Applications, choose Open, then Open again.

If none of that works, open Terminal (in Applications › Utilities), paste this line and press Return. It removes the download flag macOS put on the app, and then it opens normally.

```bash
xattr -dr com.apple.quarantine "/Applications/MangoFlicks.app"
```

The first time a finished film goes into the TV app, macOS asks whether MangoFlicks may control TV. Click OK.

## The window

<p align="center"><img src="guide/1-library.png" alt="The library: films and shows on the left, posters in the middle, the details of the selected film on the right." width="900"><br><sub>The library: films and shows on the left, posters in the middle, the details of the selected film on the right.</sub></p>

On the left, Library shows All Videos, Films and TV Shows, and Queue shows what is waiting, converting and done. The middle is your films as posters. The slider at the top makes them bigger or smaller. On the right is the details column for the film you select, in five panels: Output, Info, People, Tracks and Chapters. Click an icon to switch, or press ⌘⌥1 to ⌘⌥5.

## Add your films

Drag films or whole folders onto the window, or click + in the toolbar. MKV, AVI, WMV, TS, MOV and MP4 all work. MangoFlicks reads each file, works out the title from its name, and looks it up on TMDb (and TheTVDB for TV shows). The poster, year, genre, plot and cast appear by themselves within a few seconds.

You can keep adding films while others are converting. They simply join the queue. To have MangoFlicks pick up new downloads on its own, add a watch folder in Settings › Watch Folders.

## Check the details

Info holds the poster, the match and the details. If the poster isn't the one you want, click Find Posters to browse every portrait and landscape version, or Choose Image to use your own (you can also drop a picture straight onto the poster). If the film was matched wrongly, Choose Match shows the other candidates.

Kind says whether a video is a film, a TV episode, a home video, a podcast or a lesson, which decides where it appears in the TV app. Custom lets you give it a label of your own, such as Documentary or Concert. All Tags at the bottom of Info opens the rarely used sorting and advanced tags.

<p align="center"><img src="guide/3-people.png" alt="People: cast, directors, producers, writers and the studio, each name a token you can add or remove." width="900"><br><sub>People: cast, directors, producers, writers and the studio, each name a token you can add or remove.</sub></p>

## Where it goes and what it's called

<p align="center"><img src="guide/2-output.png" alt="Output: the preset, the destination folder and the file name, with what goes in and what comes out." width="900"><br><sub>Output: the preset, the destination folder and the file name, with what goes in and what comes out.</sub></p>

Output decides how the film is converted (the preset), where it is saved and what the file is called. Leave the file name empty and MangoFlicks names it for you. The Destination menu lists your saved folders first, then the ones you used recently.

<p align="center"><img src="guide/7-settings-output.png" alt="Settings › Output: saved destinations, folders for films and TV, and file name patterns." width="900"><br><sub>Settings › Output: saved destinations, folders for films and TV, and file name patterns.</sub></p>

In Settings › Output you can save the folders you use most with names of their own, send films and TV shows to different folders, and build file names from pieces such as Title, Year, Show and Season. A / in a pattern makes folders, so {Show}/Season {Season}/{Show} {S00E00} files every episode inside its own show and season. Presets are here too, and you can duplicate one and change it.

## Sound, subtitles and chapters

<p align="center"><img src="guide/4-tracks.png" alt="Tracks: the video, each audio track with its language and volume, and the subtitles." width="900"><br><sub>Tracks: the video, each audio track with its language and volume, and the subtitles.</sub></p>

Tracks lists every audio track and subtitle. Untick the ones you don't want, set the language, raise or lower a track's volume, or choose which plays first. Drop .srt, .ass, .vtt or .sup files onto the panel to add subtitles, or search for them online. Chapters lets you add, rename, import and export chapters, or make one every few minutes.

## Work on many films at once

<p align="center"><img src="guide/5-select.png" alt="Select mode: tick the films you want, then act on all of them from the bar at the bottom." width="900"><br><sub>Select mode: tick the films you want, then act on all of them from the bar at the bottom.</sub></p>

Click Select in the toolbar and a circle appears on every poster. Click the films you want, or press ⌘A to take all of them, then use the bar at the bottom: Look Up fetches their details, Set Poster puts one poster on all of them, Edit Together opens the details column so one change (a preset, a folder, a genre, a kind) applies to all of them, and Convert sends just those films. Click Done or press Esc to finish. ⌘-click and ⇧-click work without Select mode too. To give several clips the same poster, you can also drop a picture on any one of the selected clips, or right-click it and choose Poster for All. ⌘Z puts the old posters back.

## Convert

<p align="center"><img src="guide/6-progress.png" alt="Converting: each poster says which step it's on, with a progress bar and what comes next." width="900"><br><sub>Converting: each poster says which step it's on, with a progress bar and what comes next.</sub></p>

Click Start in the toolbar to convert everything that's ready, or Convert This Video at the bottom of the details column for one film. While it runs, Start becomes Pause, with Stop beside it.

Each poster says which step it has reached: converting, then tagging and checking the finished file, then saving it to its folder or drive, then adding it to the TV app if you asked for that. Saving has its own progress bar with the speed and the time left, and the line underneath always says what comes next. When a film is done it moves to Done in the sidebar.

If you quit MangoFlicks while a film is converting, the conversion stops and the half-made file is removed. The film stays in the queue and starts from the beginning next time.

To clear away the originals as you go, turn on Trash originals when done at the bottom of the sidebar. Each original, with any subtitle files beside it, moves to the Trash as soon as its new version has been checked and, if you asked for it, added to the TV app. MangoFlicks never empties the Trash, so you can put an original back. Network drives without a Trash keep theirs.

## Settings worth knowing

<p align="center"><img src="guide/8-settings-general.png" alt="Settings › General: appearance, what happens when you add films, notifications and the original files." width="900"><br><sub>Settings › General: appearance, what happens when you add films, notifications and the original files.</sub></p>

General holds light or dark mode, whether films are looked up and converted as soon as you add them, notifications, the menu bar item and what happens to the original file afterwards. Lookup holds an optional TMDb key of your own and the country your age ratings come from. Rules lets MangoFlicks set tags, presets or folders by itself, for example every file from a Kids folder gets the Small file preset.

## How MangoFlicks compares

<p align="center"><img src="screenshots/comparison.png" alt="MangoFlicks against iFlicks, Subler, HandBrake and Permute, from each app's official listing." width="900"><br><sub>MangoFlicks against iFlicks, Subler, HandBrake and Permute, from each app's official listing.</sub></p>

## Credits

MangoFlicks is created by Eugene Akiwumi. © 2026 Eugene Akiwumi. Personal use.

Film and TV details and artwork come from TMDb and TheTVDB. This product uses the TMDb API but is not endorsed or certified by TMDb. Video conversion uses FFmpeg, x264 and x265, whose source code is published with each release.
