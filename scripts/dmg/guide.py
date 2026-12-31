#!/usr/bin/env python3
"""Writes the user guide twice from one text: docs/GUIDE.md for GitHub and docs/guide.html,
which make-dmg.sh prints to "Read Me First.pdf" for the disk image.
Run from the repository root: python3 scripts/dmg/guide.py <version>"""
import html, re, sys

VERSION = sys.argv[1] if len(sys.argv) > 1 else ""

# Each section: heading, then a list of blocks. A block is a paragraph (str),
# ("steps", [..]) for a numbered list, ("img", path, caption) or ("code", text).
SECTIONS = [
 ("Install MangoFlicks", [
  "Open MangoFlicks.dmg and drag MangoFlicks onto the Applications folder beside it, as the arrow shows. Then eject the disk image. Everything the app needs, including the video tools and a TMDb key for looking up films, is already inside it.",
 ]),
 ("If your Mac won't open it", [
  "MangoFlicks is not signed by Apple, so the first time you open it macOS stops it and says it can't check the app for malicious software, or that the app was not opened. Nothing is wrong with the app. Apple simply has no record of it. You only have to let it through once.",
  ("steps", [
   "Open MangoFlicks from Applications. When the warning appears, click Done (or OK). Don't click Move to Trash.",
   "Open System Settings and choose Privacy & Security in the sidebar.",
   "Scroll down to Security. You'll see a line saying MangoFlicks was blocked, with an Open Anyway button. Click it. The button is only there for about an hour after the warning, so if it has gone, open the app again first.",
   "Type your Mac's password or use Touch ID, then click Open Anyway (or Open) once more.",
  ]),
  "From then on MangoFlicks opens like any other app. On older versions of macOS you can also Control-click the app in Applications, choose Open, then Open again.",
  "If none of that works, open Terminal (in Applications › Utilities), paste this line and press Return. It removes the download flag macOS put on the app, and then it opens normally.",
  ("code", 'xattr -dr com.apple.quarantine "/Applications/MangoFlicks.app"'),
  "The first time a finished film goes into the TV app, macOS asks whether MangoFlicks may control TV. Click OK.",
 ]),
 ("The window", [
  ("img", "guide/1-library.png", "The library: films and shows on the left, posters in the middle, the details of the selected film on the right."),
  "On the left, Library shows All Videos, Films and TV Shows, and Queue shows what is waiting, converting and done. The middle is your films as posters. The slider at the top makes them bigger or smaller. On the right is the details column for the film you select, in five panels: Output, Info, People, Tracks and Chapters. Click an icon to switch, or press ⌘⌥1 to ⌘⌥5.",
 ]),
 ("Add your films", [
  "Drag films or whole folders onto the window, or click + in the toolbar. MKV, AVI, WMV, TS, MOV and MP4 all work. MangoFlicks reads each file, works out the title from its name, and looks it up on TMDb (and TheTVDB for TV shows). The poster, year, genre, plot and cast appear by themselves within a few seconds.",
  "You can keep adding films while others are converting. They simply join the queue. To have MangoFlicks pick up new downloads on its own, add a watch folder in Settings › Watch Folders.",
 ]),
 ("Check the details", [
  "Info holds the poster, the match and the details. If the poster isn't the one you want, click Find Posters to browse every portrait and landscape version, or Choose Image to use your own (you can also drop a picture straight onto the poster). If the film was matched wrongly, Choose Match shows the other candidates.",
  "Kind says whether a video is a film, a TV episode, a home video, a podcast or a lesson, which decides where it appears in the TV app. Custom lets you give it a label of your own, such as Documentary or Concert. All Tags at the bottom of Info opens the rarely used sorting and advanced tags.",
  ("img", "guide/3-people.png", "People: cast, directors, producers, writers and the studio, each name a token you can add or remove."),
 ]),
 ("Where it goes and what it's called", [
  ("img", "guide/2-output.png", "Output: the preset, the destination folder and the file name, with what goes in and what comes out."),
  "Output decides how the film is converted (the preset), where it is saved and what the file is called. Leave the file name empty and MangoFlicks names it for you. The Destination menu lists your saved folders first, then the ones you used recently.",
  ("img", "guide/7-settings-output.png", "Settings › Output: saved destinations, folders for films and TV, and file name patterns."),
  "In Settings › Output you can save the folders you use most with names of their own, send films and TV shows to different folders, and build file names from pieces such as Title, Year, Show and Season. A / in a pattern makes folders, so {Show}/Season {Season}/{Show} {S00E00} files every episode inside its own show and season. Presets are here too, and you can duplicate one and change it.",
 ]),
 ("Sound, subtitles and chapters", [
  ("img", "guide/4-tracks.png", "Tracks: the video, each audio track with its language and volume, and the subtitles."),
  "Tracks lists every audio track and subtitle. Untick the ones you don't want, set the language, raise or lower a track's volume, or choose which plays first. Drop .srt, .ass, .vtt or .sup files onto the panel to add subtitles, or search for them online. Chapters lets you add, rename, import and export chapters, or make one every few minutes.",
 ]),
 ("Work on many films at once", [
  ("img", "guide/5-select.png", "Select mode: tick the films you want, then act on all of them from the bar at the bottom."),
  "Click Select in the toolbar and a circle appears on every poster. Click the films you want, or press ⌘A to take all of them, then use the bar at the bottom: Look Up fetches their details, Set Poster puts one poster on all of them, Edit Together opens the details column so one change (a preset, a folder, a genre, a kind) applies to all of them, and Convert sends just those films. Click Done or press Esc to finish. ⌘-click and ⇧-click work without Select mode too. To give several clips the same poster, you can also drop a picture on any one of the selected clips, or right-click it and choose Poster for All. ⌘Z puts the old posters back.",
 ]),
 ("Convert", [
  ("img", "guide/6-progress.png", "Converting: each poster says which step it's on, with a progress bar and what comes next."),
  "Click Start in the toolbar to convert everything that's ready, or Convert This Video at the bottom of the details column for one film. While it runs, Start becomes Pause, with Stop beside it.",
  "Each poster says which step it has reached: converting, then tagging and checking the finished file, then saving it to its folder or drive, then adding it to the TV app if you asked for that. Saving has its own progress bar with the speed and the time left, and the line underneath always says what comes next. When a film is done it moves to Done in the sidebar.",
  "If you quit MangoFlicks while a film is converting, the conversion stops and the half-made file is removed. The film stays in the queue and starts from the beginning next time.",
  "To clear away the originals as you go, turn on Trash originals when done at the bottom of the sidebar. Each original, with any subtitle files beside it, moves to the Trash as soon as its new version has been checked and, if you asked for it, added to the TV app. MangoFlicks never empties the Trash, so you can put an original back. Network drives without a Trash keep theirs.",
 ]),
 ("Settings worth knowing", [
  ("img", "guide/8-settings-general.png", "Settings › General: appearance, what happens when you add films, notifications and the original files."),
  "General holds light or dark mode, whether films are looked up and converted as soon as you add them, notifications, the menu bar item and what happens to the original file afterwards. Lookup holds an optional TMDb key of your own and the country your age ratings come from. Rules lets MangoFlicks set tags, presets or folders by itself, for example every file from a Kids folder gets the Small file preset.",
 ]),
 ("How MangoFlicks compares", [
  ("img", "screenshots/comparison.png", "MangoFlicks against iFlicks, Subler, HandBrake and Permute, from each app's official listing."),
 ]),
 ("Credits", [
  "MangoFlicks is created by Eugene Akiwumi. © 2026 Eugene Akiwumi. Personal use.",
  "Film and TV details and artwork come from TMDb and TheTVDB. This product uses the TMDb API but is not endorsed or certified by TMDb. Video conversion uses FFmpeg, x264 and x265, whose source code is published with each release.",
 ]),
]

def slug(t): return re.sub(r"[^a-z0-9]+", "-", t.lower()).strip("-")

# Markdown for GitHub
md = [f"# MangoFlicks guide", "", f"Version {VERSION}. How to install MangoFlicks and use it, step by step." if VERSION else "", ""]
md.append("**Contents:** " + " · ".join(f"[{t}](#{slug(t)})" for t, _ in SECTIONS))
md.append("")
for title, blocks in SECTIONS:
    md += [f"## {title}", ""]
    for b in blocks:
        if isinstance(b, str): md += [b, ""]
        elif b[0] == "steps": md += [f"{i}. {s}" for i, s in enumerate(b[1], 1)] + [""]
        elif b[0] == "code": md += ["```bash", b[1], "```", ""]
        elif b[0] == "img": md += [f'<p align="center"><img src="{b[1]}" alt="{b[2]}" width="900"><br><sub>{b[2]}</sub></p>', ""]
open("docs/GUIDE.md", "w").write("\n".join(md))

# HTML for the PDF in the disk image
h = []
for title, blocks in SECTIONS:
    h.append(f'<section><h2>{html.escape(title)}</h2>')
    for b in blocks:
        if isinstance(b, str): h.append(f"<p>{html.escape(b)}</p>")
        elif b[0] == "steps": h.append("<ol>" + "".join(f"<li>{html.escape(s)}</li>" for s in b[1]) + "</ol>")
        elif b[0] == "code": h.append(f"<pre>{html.escape(b[1])}</pre>")
        elif b[0] == "img":
            cls = ' class="tall"' if "comparison" in b[1] else ""
            h.append(f'<figure{cls}><img src="{b[1]}"><figcaption>{html.escape(b[2])}</figcaption></figure>')
    h.append("</section>")
page = f"""<!DOCTYPE html><html lang="en-GB"><head><meta charset="utf-8"><title>MangoFlicks: Read Me First</title>
<style>
 @page {{ size: A4; margin: 16mm 16mm 18mm; }}
 body {{ font: 11pt/1.5 -apple-system, "SF Pro Text", "Helvetica Neue", sans-serif; color: #1d1d1f; }}
 .cover {{ background: #1b1a28; color: #fff; border-radius: 14px; padding: 26px 30px; display: flex; gap: 22px; align-items: center; margin-bottom: 18px; }}
 .cover img {{ width: 120px; }}
 .cover h1 {{ font-size: 30pt; margin: 0; letter-spacing: -0.5px; }}
 .cover p {{ margin: 4px 0 0; color: rgba(255,255,255,.7); }}
 .cover .v {{ color: #ff9429; font-weight: 600; }}
 h2 {{ font-size: 16pt; margin: 22px 0 6px; color: #c2560a; break-after: avoid; }}
 p, li {{ margin: 6px 0; }}
 ol {{ padding-left: 20px; }}
 pre {{ background: #f2f2f5; border-radius: 8px; padding: 10px 12px; font: 10pt ui-monospace, Menlo, monospace; white-space: pre-wrap; }}
 figure {{ margin: 10px 0 12px; break-inside: avoid; }}
 figure img {{ width: 100%; border-radius: 8px; box-shadow: 0 0 0 1px rgba(0,0,0,.12); }}
 figure.tall img {{ width: 78%; display: block; margin: 0 auto; }}
 figcaption {{ font-size: 9pt; color: #6e6e73; margin-top: 4px; text-align: center; }}
 section:first-of-type h2 {{ margin-top: 4px; }}
</style></head><body>
<div class="cover"><img src="../Resources/AppIcon.png"><div><h1>MangoFlicks</h1>
<p>Films and TV shows, ready for every Apple screen</p><p class="v">Read Me First · Version {html.escape(VERSION)}</p></div></div>
{''.join(h)}
</body></html>"""
open("docs/guide.html", "w").write(page)
print("wrote docs/GUIDE.md and docs/guide.html")
