# Third-party notices

The downloadable MangoFlicks app carries three command-line tools inside it, in
`MangoFlicks.app/Contents/Resources/bin`: **ffmpeg**, **ffprobe** and **AtomicParsley**. MangoFlicks runs them as
separate programs. They were built from the official source releases listed below by
[`scripts/build-tools.sh`](scripts/build-tools.sh), as static programs that use only macOS's own libraries.

Because ffmpeg is built with x264 and x265, the bundled ffmpeg and ffprobe are licensed under the
**GNU General Public License, version 3** (FFmpeg is configured with `--enable-gpl --enable-version3`).
AtomicParsley is licensed under the **GNU GPL, version 2**.

## Source code

The exact source archives used for each release are attached to that release on GitHub as
`MangoFlicks-<version>-third-party-sources.tar.gz`:
<https://github.com/akiwumi/mangoflicks/releases>. Together with `scripts/build-tools.sh` they rebuild the
bundled tools exactly. You may also request the source by opening an issue on the repository; this offer is
valid for three years from each release.

## Components

| Component | Version | Licence | Project |
|---|---|---|---|
| FFmpeg (ffmpeg, ffprobe) | 9.1 | GPL-3.0-or-later as built (LGPL-2.1-or-later on its own) | <https://ffmpeg.org> |
| x264 | r3222 (b35605ac) | GPL-2.0-or-later | <https://code.videolan.org/videolan/x264> |
| x265 | 4.4 | GPL-2.0-or-later | <https://bitbucket.org/multicoreware/x265_git> |
| zimg | 3.0.6 | WTFPL | <https://github.com/sekrit-twc/zimg> |
| libass | 0.17.5 | ISC | <https://github.com/libass/libass> |
| FreeType | 2.15.0 | FreeType License (FTL) | <https://freetype.org> |
| FriBidi | 1.0.18 | LGPL-2.1-or-later | <https://github.com/fribidi/fribidi> |
| HarfBuzz | 15.2.0 | MIT ("Old MIT") | <https://harfbuzz.github.io> |
| AtomicParsley | 20240608.083822.1ed9031 | GPL-2.0 | <https://github.com/wez/atomicparsley> |

The full licence texts are in `MangoFlicks.app/Contents/Resources/Licenses` and in
[`Resources/Licenses`](Resources/Licenses) in this repository.

Portions of this software are copyright © The FreeType Project (https://freetype.org). All rights reserved.

## Services

MangoFlicks uses the TMDB API but is not endorsed or certified by TMDB. Metadata may also come from TheTVDB.
Subtitle search uses OpenSubtitles, SubDL and Wyzie Subs when you add your own keys.
