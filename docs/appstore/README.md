# App Store media

Code-defined pictures and preview video for the Mac App Store listing. What is on the screen is real: the App Store build of tag v1.14.0 (sandboxed scheme, development signature) on macOS 26.6.2 in a VM, filmed with the real pointer. It is not filmed on macOS 27, because the App Store version cannot hide icons there. The look is the family look of our store pictures: a painted sky over low hills and a dark headline.

| Path | What |
|---|---|
| `screenshots/` | Four 2880x1800 RGB PNGs, made by `media/media.py` |
| `captures/` | The VM captures they are cut from |
| `media/style.json`, `media/captions.json` | Colours, type, background, every headline and label, and the cuts and label times of the video |
| `media/media.py` | `pictures captures screenshots` makes the pictures and a sheet, `layers DIR` the layers of the video. The places of the icons are measured in the captures and stand at the top |
| `media/clean.py` | Cuts the right end of the screen out of the raw clips and covers the marks macOS shows while a screen is recorded. It colours each group of icons while its icons are on the screen |
| `media/video.sh` | Cuts the clips to the 1920x1080 preview with ffmpeg: H.264, 30 frames a second, stereo AAC. It reads the clicks from the recorder logs |
| `media/wall-*.jpg`, `media/walls.txt` | The paintings and the prompts they were made with. `wall-desk.jpg` is the desktop picture in the VM |
| `media/scenes/` | The recorder and one script per scene. They need the helper tools of the test VM |
| `media/demo-items/` | The stand-in menu bar icons (SF Symbols, no real app) and the Option-click |

The group colours, brackets, rings, dashed outlines and labels are drawn by us; the icons, the bar and the windows are captured. Green is always shown, coral is hidden, lilac is always hidden, on every picture. A dashed outline marks a group that is hidden at that moment.

Rendered video, raw clips and the music file are not in git.

Music: "Happy Beats / Business Moves Vol. 12" by Sascha Ende, https://ende.app, CC BY 4.0, credit in the file data.
