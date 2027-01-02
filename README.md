# Pip

Pip turns a MacBook's notch and wallpaper into something worth looking at. It's one small Swift app with no dependencies.

![A framed Turner on a black plaster wall, with a brass plaque](docs/wall.jpg)

## The wall

- A framed painting on rough black plaster. The sea moves, the clouds drift and the lantern flickers.
- The painting changes with the real sunrise and sunset: Monet at dawn, Homer by day, Turner at sunset and at night.
- It rains or snows in the painting when it does outside, and the painted moon matches tonight's phase.
- The album cover takes over the frame while Spotify plays, and the light around it pulses with the drums.
- A brass plaque shows the title, or a countdown to any date.
- Opening the lid raises the desktop from the hinge, blurred and then sharp. It follows the lid's angle.

![The four paintings](docs/paintings.jpg)

## The notch

Rest the pointer on the notch to open it.

- Music controls, timers and Claude usage limits
- A to-do list, with the next three on the home page
- Widgets you choose and reorder: music, usage, timer, tasks, next event, date, weather and battery
- Liquid Glass on macOS 26. It's black on older versions, and always black while closed, to match the real notch.
- The next calendar event, with a button to join its call
- A shelf for files, with buttons to AirDrop, zip, or save them as JPG or PDF. Originals are never changed, and JPG copies leave out where a photo was taken.
- A word when Claude Code finishes or needs you, with a button to get back to it
- The last 20 things you copied
- Song lyrics beside it, and a green glow when the charger goes in

## Everywhere else

- **App wheel:** hold Option and Shift, point at an app and let go.
- **Ask the painting:** press Control-Option-A and type a question. Claude answers on the plaque.
- **Window layouts:** drag a window up to the notch and let go over a part of a layout. Pick which layouts show, or make your own.
- **Throw windows:** flick a window while dragging it, and it glides to that half, corner or the full screen.
- **Quiet menu bar:** app menus stay hidden until the pointer goes up there.
- **Lid piano:** opening the lid plays the start of Für Elise.
- **Mechanical keyboard:** typing clicks like real switches, with three kinds to pick from.
- **Lid instrument:** tilt the screen to slide the note.
- **Hand gestures:** hold up a palm to pause, swipe to skip. Off by default, because it uses the camera.

Every feature has a switch, either in the menu bar button or on the notch's settings page.

## Build it

You need macOS 13 or later and Apple's command line tools (`xcode-select --install`).

```sh
./build.sh
mv build/Pip.app /Applications/
open /Applications/Pip.app
```

`build/Pip.app/Contents/MacOS/Pip --check <folder>` tests the logic and draws every screen to PNG files in an existing folder.

`--tour` instead of `--check` shows the real notch pages for a few seconds, glass included.

Pip has only been tested on a MacBook Air M2 with macOS 26. The lid features need a MacBook with a lid angle sensor.

## Permissions

macOS asks for these the first time. Pip works without them, minus the feature.

| Permission | Used for |
| --- | --- |
| Automation (Spotify, Music) | Song details, cover and controls |
| Calendar | The next event |
| Location | Rain, snow and the right sunrise |
| Screen Recording | Moving your windows with the lid, and hearing the drums |
| Accessibility | Throwing windows and window layouts |
| Input Monitoring | Keyboard sounds and holding Fn to dictate |
| Camera | Hand gestures |

Run `./make-signing-key.sh` once before building, and macOS keeps these permissions when you update Pip. It makes a certificate that only signs Pip on your Mac. Without it, macOS asks again after each rebuild.

## Claude alerts

Pip hears from Claude Code through its [hooks](https://code.claude.com/docs/en/hooks). Add this to `hooks` in `~/.claude/settings.json`, for each of `Stop`, `StopFailure`, `Interrupt`, `SessionEnd`, `UserPromptSubmit` and `Notification`:

```json
[{ "hooks": [{ "type": "command", "command": "/Applications/Pip.app/Contents/MacOS/Pip --agent-event || true", "async": true }] }]
```

Only the folder's name, the session's id and the app it runs in are passed on, never what you or Claude wrote.

## Privacy

- Tasks are saved on your Mac, in `~/Library/Application Support/Pip/tasks.json`, and never sent.
- Clipboard history stays in memory and is gone when Pip quits. It skips anything a password manager marks as private.
- Desktop pictures, sound and camera frames are used in the moment and never saved or sent.
- The keyboard sounds only look at which kind of key moved. What you type is never saved or sent.
- Song names go to [lrclib.net](https://lrclib.net) for lyrics.
- Your location, rounded to about 7 miles, goes to [open-meteo.com](https://open-meteo.com) for weather.
- Questions to the painting go to Claude through [Claude Code](https://claude.com/claude-code), if you have it installed and signed in. Usage limits come from there too.

## Good to know

- The notch's Downloads page controls a separate app, Downloads Sorter, which isn't in this repo.
- `PaintingMaker` is the program that framed the paintings. Its source pictures are listed in the credits but not included.

## Credits

The paintings are in the public domain. The Für Elise recording is by JMC Han, CC BY-SA 4.0. Everything is listed in [Credits.txt](Resources/Credits.txt).
