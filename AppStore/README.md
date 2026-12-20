# App Store assets

Everything here comes from demo mode (`REDSTRING_DEMO=1`, Debug only) on an iPhone 17 Simulator, with the status bar pinned to 9:41.

| Folder | What | Size |
|---|---|---|
| `raw/` | The untouched Simulator captures, one per screenshot | 1206×2622 |
| `screenshots/6.9-inch/` | The seven captioned screenshots for the iPhone 6.9" slot (no alpha) | 1320×2868 |
| `screenshots/6.3-inch/` | The same seven for the iPhone 6.3" slot (which also takes 1179×2556) | 1206×2622 |
| `previews/` | The app preview video: H.264, 30 fps, silent stereo AAC, 29 s | 886×1920 |
| `artwork/universal-5244x2950.png` | Creative asset for search results, and the product page header where there's no 21:9 one (16:9) | 5244×2950 |
| `artwork/header-3840x1646.png` | Creative asset for the product page header only (21:9) | 3840×1646 |
| `compose.swift` | Turns `raw/` into both screenshot sets: captions, background, bezel, the red thread | |
| `artwork.swift` | Turns two of `raw/` into both creative assets | |
| `readme/` | Smaller copies of the 6.3" set, shown in the repo's README | 414×900 |
| `metadata.md` | Promotional text, description, keywords, captions | |

## The set

1. Lock screen: the Statuses widget, with a magnified callout
2. Home Screen: Their photo (large) and Together
3. Home: Sam's status, your status with "Seen", Send a heart, the newest picture
4. Send a moment: a doodle mid-draw with a caption
5. Lock screen: Sam's heart arriving as a banner
6. The gallery, opened from the library: the stack of cards at "3 of 8"
7. First run: the encryption line under "Create invite link"

App Store Connect checks each slot's pixel size exactly, and an image in the wrong slot is refused with "File dimensions are invalid". Upload each folder to the slot of the same size. For another slot, add its size to `slots` in `compose.swift`.

The red thread runs off one edge of each shot and onto the next, so the shots join up as a strip on the product page. Keep the order if you swap any shot out.

## Creative assets

Two phones (Home with Send a heart; the heart arriving on the lock screen) tied by the red string, which loops into a heart. Apple's rules for these: key art inside the template's art safe area, no alpha, a single clear idea, and any text short and localised. The safe areas are universal 1402×962 at (1921, 660) and header 1646×661 at (1097, 493). Search results show the universal asset at little more than its safe area: about 2130×1415 around it on an iPhone (20 December 2026), not the 3:2 band across its full height. So the universal asset keeps both phones and the heart inside the safe area. The header keeps the heart in its safe area and the phones in the side margins. There's no text, so nothing to localise. The figures come from Apple's [creative assets specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications); Apple's templates are on [asset best practices](https://developer.apple.com/app-store/asset-best-practices/).

```bash
swift AppStore/artwork.swift
```

## Redoing the screenshots

```bash
xcrun simctl status_bar booted override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
```

```bash
SIMCTL_CHILD_REDSTRING_DEMO=1 xcrun simctl launch --terminate-running-process booted com.edwintang.redstring
```

- **Widgets.** Add the widgets on the Simulator: the Home Screen's Edit → Add Widget → Red String works. The Simulator's lock-screen editor wouldn't open (long-press does nothing), so shot 1 uses the lock screen's existing Statuses widget. On a real device, add Heart and Together beside it.
- **Heart banner.** Send it with `xcrun simctl push booted com.edwintang.redstring heart.apns`, using `{"aps":{"alert":{"title":"Sam","body":"sent you a heart ❤️"}}}`. These are the words `PushBannerPolicy` gives a heart.
- **Gallery.** Open the library (top left), tap the coffee, the third picture.
- **First run.** Use `SIMCTL_CHILD_REDSTRING_DEMO_UNPAIRED=1`, then I agree and a name.

Save each capture with `xcrun simctl io booted screenshot AppStore/raw/NN-name.png`. Then, from the repo root:

```bash
swift AppStore/compose.swift
```

Captions, and the callout region for shot 1, are at the top of `compose.swift`.

The repo's README shows smaller copies from `readme/`. Remake them after any change:

```bash
for f in AppStore/screenshots/6.3-inch/*.png; do sips -Z 900 "$f" --out "AppStore/readme/$(basename "$f")"; done
```

## Redoing the preview

The preview is three clips joined with 0.4 s crossfades:

1. **Lock screen and heart** (7 s). Record the lock screen while sending the heart push.
2. **Arrivals** (14 s). Launch with `SIMCTL_CHILD_REDSTRING_DEMO_ARRIVALS=2` and record. Sam's status lands, then a heart, then a photo, 4 s apart.
3. **History** (8.9 s). After the arrivals, open Home's card, swipe to the second picture and back (the recorder stutters on a first look's "developing"), then record: swipe, tap "Earlier", swipe twice.

Record each clip with `xcrun simctl io booted recordVideo --codec h264 --force clip.mp4` and stop it with Ctrl-C. Then join them:

```bash
P="scale=886:-2:flags=lanczos,crop=886:1920,setsar=1,format=yuv420p,settb=1/30"
ffmpeg -i seg1.mp4 -i seg2.mp4 -i seg3.mp4 -f lavfi -t 40 -i anullsrc=channel_layout=stereo:sample_rate=44100 \
  -filter_complex "[0:v]fps=30,trim=1.3:8.3,setpts=PTS-STARTPTS,${P}[a];[1:v]fps=30,trim=0.3:14.6,setpts=PTS-STARTPTS,${P}[b];[2:v]fps=30,trim=0:8.5,setpts=PTS-STARTPTS,${P}[c];[a][b]xfade=transition=fade:duration=0.4:offset=6.6[ab];[ab][c]xfade=transition=fade:duration=0.4:offset=20.5,format=yuv420p[v]" \
  -map "[v]" -map 3:a -c:v libx264 -profile:v high -pix_fmt yuv420p -b:v 10M -maxrate 12M -bufsize 20M -r 30 -c:a aac -b:a 128k -shortest -movflags +faststart AppStore/previews/01-preview.mp4
```

To redo only the last clip, as on 16 December 2026, keep the old preview up to 20.5 s (`trim=0:20.5`) and crossfade the new clip in at `offset=20.1`. Lengthen its still moments with `loop=<frames>:1:<at frame>`, last one first.

Keep `fps=30` before `trim`. Simulator recordings have a variable frame rate and write no frames while the screen is still, so trimming first can drop a whole still stretch. Check the result's length with `ffprobe -count_frames`; the App Store wants 15–30 s.

## Simulator gotchas

- **Lock button.** Pressing it can leave the Simulator dimmed after unlock, with the app inactive and arrivals not drawing. Reboot the Simulator and record the in-app clips without locking.
- **Slow gestures.** Panel gestures can land seconds late. Start a recording in the background, then confirm each step with a screenshot before stopping it.
