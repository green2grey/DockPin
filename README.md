# DockPin

Keep your Mac's Dock on the display you choose, and stop it jumping to another screen when the pointer touches the edge.

<p align="center">
  <img src="docs/screenshots/settings-displays.png" alt="DockPin settings: choosing which displays the Dock is allowed on" width="640">
</p>

## What it does

On a Mac with several displays, macOS moves the Dock to whichever screen you push the pointer against. DockPin blocks that on the displays you haven't allowed, so the Dock stays where you put it.

- **Pin the Dock** to one or more displays, with the Dock on the left, bottom or right
- **A map of your displays**: click the ones the Dock is allowed on
- **Bring it back** after your Mac wakes, unlocks or changes displays
- **Override key**: hold Option, or any key you choose, to move the Dock freely for a moment
- **Profiles** for different desks, switched automatically when your displays change
- **Layout warnings** when your display arrangement leaves a display with no usable Dock edge
- **Stays out of the way**: a short menu in the menu bar, and the icon can be hidden
- **Updates itself**, and shows what's new before you install
- **Interface language**: English or Simplified Chinese, switched in Settings → General

<p align="center">
  <img src="docs/screenshots/settings-profiles.png" alt="DockPin settings: profiles linked to displays" width="410">
  <img src="docs/screenshots/settings-general.png" alt="DockPin settings: menu bar icon, login item, permissions and updates" width="410">
</p>

## Requirements

- A Mac with Apple silicon, running macOS 13 or later
- Two or more displays
- "Displays have separate Spaces" turned on (System Settings → Desktop & Dock → Mission Control)

## Install

1. Download `DockPin.zip` from the [latest release](https://github.com/green2grey/DockPin/releases/latest).
2. Unzip it and drag DockPin to your Applications folder.
3. Open it, and allow Accessibility access when macOS asks (System Settings → Privacy & Security → Accessibility).

DockPin is signed and notarized. There's more at [green2grey.github.io/DockPin](https://green2grey.github.io/DockPin/).

## Using it

1. Click the pin in the menu bar and choose **DockPin Settings…**
2. Under **Displays**, choose the displays the Dock is allowed on: click them on the map, or use the switches.
3. Turn on **Pin the Dock**.

<p align="center">
  <img src="docs/screenshots/menu.png" alt="The DockPin menu: status, Pin the Dock, Bring Dock Back, Profile, Settings" width="300">
</p>

The menu bar icon is a filled pin while the Dock is being held in place, and a warning triangle if DockPin has lost Accessibility access.

**Moving the Dock on purpose.** Hold the override key (Option unless you change it) and push the pointer against another display's Dock edge. DockPin leaves the Dock where you put it until your displays change or your Mac next wakes.

**Bring Dock Back.** When exactly one connected display is allowed, this pulls the Dock back to it by briefly moving the pointer to that display's edge. DockPin does the same on its own after a wake, unlock or display change, but only if the Dock has actually ended up on the wrong display.

**Profiles.** A profile remembers which displays are allowed, your override key, and whether pinning is on. Each profile is linked to the external displays that were connected when you made it; with **Switch profiles automatically** on, DockPin changes profile when your displays change. Manage them under Settings → Profiles.

**Hiding the icon.** Turn off **Show in menu bar** under Settings → General. To get back to Settings, open DockPin again from Applications or Spotlight.

### When a display can't host the Dock

macOS only shows the Dock on an edge that has no other display beyond it. If the Dock is at the bottom and one monitor sits directly above another, the upper one has no free bottom edge, so the Dock can't live there. DockPin shows this next to the display in Settings. Moving the Dock to the left or right in System Settings, or shifting the displays in Arrangement, fixes it.

### Two monitors of the same model

Some monitors don't report a serial number, or lose it on the way through a dock or adapter. DockPin tells two of the same model apart by where they sit in System Settings → Displays → Arrange: left to right, then top to bottom. If you swap them there, your choice stays with the position, not with the monitor. The same goes for three or more: unplugging one can move the others up a place, so check the map in Settings afterwards.

## Privacy

DockPin collects nothing: no analytics, no telemetry, no crash reports. Its only network use is checking for updates and downloading them, from GitHub. It needs Accessibility access to intercept pointer movement at the Dock edge, and uses it for nothing else.

## Build from source

You need Xcode. No signing certificate is required for a local build:

```
git clone https://github.com/green2grey/DockPin.git
cd DockPin
./build-dev.sh
open "build/DockPin Dev.app"
```

That makes `DockPin Dev`, a copy with its own settings that never checks for updates. Run the tests with `swift test`.

`build.sh` makes a release build and needs a Developer ID certificate; its header lists what else it expects.

### Without the built-in updater

Package managers that update DockPin themselves (Nix, a Homebrew formula built from source) can leave out Sparkle by setting `DOCKPIN_WITHOUT_SPARKLE` when building:

```
DOCKPIN_WITHOUT_SPARKLE=1 swift build -c release
```

This gives you the executable only. The app around it is yours to assemble, the way `build-dev.sh` does but without `Sparkle.framework`: `Info.plist` goes in `Contents`, and `DockPin.icns`, `CHANGELOG.md` and every `.lproj` folder from `Resources` go in `Contents/Resources`. Leave out the language folders and DockPin is English only; leave out the changelog and What's New opens the releases page in a browser instead.

That copy never checks for updates; Settings → General says the package manager updates it. Such builds are not official releases and are not signed with the maintainer's Developer ID, so after an update macOS may ask for Accessibility access again.

## What's new

See the [changelog](CHANGELOG.md).

## License

[MIT](LICENSE)
