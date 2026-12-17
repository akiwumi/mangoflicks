# How MangoFlicks compares

MangoFlicks next to the Mac apps people most often use for the same job: iFlicks 3, Subler, HandBrake and Permute 3.
Each does some things MangoFlicks doesn't, and the table is meant to show where they overlap, not to rank them.

The same chart as an image is in [screenshots/comparison.png](screenshots/comparison.png). It is generated from
[comparison.html](comparison.html), and the command to regenerate it is in a comment at the top of that file.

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
| Saved destinations, file name patterns | ✅ | ✅ | — | ◐ (auto-naming) | ? |
| Own kind labels (Documentary, Concert) | ✅ | ? | — | — | — |
| Lookup with no API key to set up | ✅ | ✅ | ✅ | — | — |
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

Compared on 17 December 2026: MangoFlicks 0.7.0 against each app's official listing (iFlicks 3.10, Subler 1.9.1,
HandBrake 1.11.2, Permute 3.11.9). "?" means the listing doesn't mention it; the feature may still exist. Prices may change.

Sources: [iFlicks](https://apps.apple.com/us/app/iflicks/id408937559) ·
[Subler](https://github.com/SublerApp/Subler) · [HandBrake](https://handbrake.fr) ·
[Permute 3](https://apps.apple.com/ca/app/permute-3/id1444998321).


## Notes on the table

- **iFlicks 3** is the closest match in purpose: metadata, conversion and delivery to the TV app. Watch folders, rules
  and scripting are in its Plus subscription.
- **Subler** is a tagger and muxer. It remuxes and tags very well but doesn't encode video, so it shows "—" for features
  that depend on encoding.
- **HandBrake** is a general video transcoder with excellent encoding options. It doesn't look up metadata or add files
  to the TV app.
- **Permute 3** is a general media converter. Its listing doesn't go into detail on many of the features in the table,
  which is why it has more "?" marks.
- **MangoFlicks** carries its own ffmpeg, ffprobe and AtomicParsley, so nothing else has to be installed. The queue runs
  in the order it's shown, and videos and whole shows can be dragged or moved with the Queue menu.
