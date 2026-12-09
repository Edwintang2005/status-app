# App Store assets

Everything here comes from demo mode (`REDSTRING_DEMO=1`, Debug only) on an iPhone 17 Simulator, with the status bar pinned to 9:41.

| Folder | What | Size |
|---|---|---|
| `raw/` | The untouched Simulator captures, one per screenshot | 1206×2622 |
| `screenshots/` | The seven captioned screenshots to upload (6.9" slot, no alpha) | 1320×2868 |
| `previews/` | The app preview video: H.264, 30 fps, silent stereo AAC, 29 s | 886×1920 |
| `compose.swift` | Turns `raw/` into `screenshots/`: captions, background, bezel, the red thread | |
| `metadata.md` | Promotional text, description, keywords, captions | |

## The set

1. Lock screen: the Statuses widget, with a magnified callout
2. Home Screen: Their photo (large) and Together
3. Home: Sam's status, your status with "Seen", Send a heart, the newest picture
4. Send a moment: a doodle mid-draw with a caption
5. Lock screen: Sam's heart arriving as a banner
6. The gallery past Home's pictures: "2 of 4" in the history
7. First run: the encryption line under "Create invite link"

The red thread runs off one edge of each shot and onto the next, so the shots join up as a strip on the product page. Keep the order if you swap any shot out.

## Redoing the screenshots

```bash
xcrun simctl status_bar booted override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
```

```bash
SIMCTL_CHILD_REDSTRING_DEMO=1 xcrun simctl launch --terminate-running-process booted com.edwintang.redstring
```

- **Widgets.** Add the widgets on the Simulator: the Home Screen's Edit → Add Widget → Red String works. The Simulator's lock-screen editor wouldn't open (long-press does nothing), so shot 1 uses the lock screen's existing Statuses widget. On a real device, add Heart and Together beside it.
- **Heart banner.** Send it with `xcrun simctl push booted com.edwintang.redstring heart.apns`, using `{"aps":{"alert":{"title":"Sam","body":"sent you a heart ❤️"}}}`. These are the words `PushBannerPolicy` gives a heart.
- **History pager.** Open Home's picture, then drag left past the last page and hold until it moves on into the history.
- **First run.** Use `SIMCTL_CHILD_REDSTRING_DEMO_UNPAIRED=1`, then I agree and a name.

Save each capture with `xcrun simctl io booted screenshot AppStore/raw/NN-name.png`. Then, from the repo root:

```bash
swift AppStore/compose.swift
```

Captions, and the callout region for shot 1, are at the top of `compose.swift`.

## Redoing the preview

The preview is three clips joined with 0.4 s crossfades:

1. **Lock screen and heart** (7 s). Record the lock screen while sending the heart push.
2. **Arrivals** (14 s). Launch with `SIMCTL_CHILD_REDSTRING_DEMO_ARRIVALS=2` and record. Sam's status lands, then a heart, then a photo, 4 s apart.
3. **History** (8.5 s). Start in the open gallery, pull past the end, then swipe twice.

Record each clip with `xcrun simctl io booted recordVideo --codec h264 --force clip.mp4` and stop it with Ctrl-C. Then join them:

```bash
P="scale=886:-2:flags=lanczos,crop=886:1920,setsar=1,format=yuv420p,settb=1/30"
ffmpeg -i seg1.mp4 -i seg2.mp4 -i seg3.mp4 -f lavfi -t 40 -i anullsrc=channel_layout=stereo:sample_rate=44100 \
  -filter_complex "[0:v]fps=30,trim=1.3:8.3,setpts=PTS-STARTPTS,${P}[a];[1:v]fps=30,trim=0.3:14.6,setpts=PTS-STARTPTS,${P}[b];[2:v]fps=30,trim=0:8.5,setpts=PTS-STARTPTS,${P}[c];[a][b]xfade=transition=fade:duration=0.4:offset=6.6[ab];[ab][c]xfade=transition=fade:duration=0.4:offset=20.5,format=yuv420p[v]" \
  -map "[v]" -map 3:a -c:v libx264 -profile:v high -pix_fmt yuv420p -b:v 10M -maxrate 12M -bufsize 20M -r 30 -c:a aac -b:a 128k -shortest -movflags +faststart AppStore/previews/01-preview.mp4
```

Keep `fps=30` before `trim`. Simulator recordings have a variable frame rate and write no frames while the screen is still, so trimming first can drop a whole still stretch. Check the result's length with `ffprobe -count_frames`; the App Store wants 15–30 s.

## Simulator gotchas

- **Lock button.** Pressing it can leave the Simulator dimmed after unlock, with the app inactive and arrivals not drawing. Reboot the Simulator and record the in-app clips without locking.
- **Slow gestures.** Panel gestures can land seconds late. Start a recording in the background, then confirm each step with a screenshot before stopping it.
