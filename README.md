# UlingDots

A quiet dot-matrix desktop for Arch Linux, near-black by default and light if you like: a [Quickshell](https://quickshell.org) shell with a matching [Hyprland](https://hypr.land) setup.

*Uling* (oo-ling) is Tagalog for charcoal.

![Desktop with widgets](screenshots/desktop.png)

![The same widgets in Dark, Slate, Gray, Light and Paper](screenshots/themes.png)

| | |
|---|---|
| ![Launcher](screenshots/launcher.png) | ![Control Center](screenshots/control-center.png) |
| ![Window switcher](screenshots/switcher.png) | ![Settings](screenshots/settings.png) |
| ![Arranging the top islands](screenshots/islands.png) | ![The Glass surface](screenshots/glass.png) |
| ![Snap layouts](screenshots/snap.png) | ![Lock screen](screenshots/lock.png) |

## What you get

- Islands at the top that you arrange by dragging: move, group or hide every item, from Wi-Fi to the clock
- A dock with window previews, a launcher, and a runner for apps, files, sums and web searches
- Control Center, notifications with quiet hours, clipboard history, calendar, weather, media, timers and alarms
- Desktop widgets you place on a grid: clock, agenda, weather, system, media, focus timer, AI usage
- Floating windows with title bars, half and quarter snapping with previews, and an Alt+Tab switcher
- Themes: Dark, Slate, Gray, Light and Paper with accent colours for each or your own, three drawing styles (Dots, Segmented, Level), four font sets or your own fonts, solid to glass panels, and your own colour themes to save and share as files
- Title bars, window corners, borders and gaps to your taste, and workspaces you can turn off
- A Settings app for all of this and for displays, input, shortcuts, sound, network, power and more. No config files needed
- Its own dot font, Uling Dots

It adapts to the PC: laptop or desktop, one or more screens, AMD, Intel or NVIDIA. What your PC does not have is not shown.

## Requirements

- Arch Linux or an Arch-based system
- Hyprland 0.57 or newer and Quickshell 0.3.2 (tested with exactly 0.57.2 and 0.3.2)

`packages.txt` lists everything, with a reason for each package.

## Install

```sh
git clone https://github.com/joseraphael2003/UlingDots ~/.local/share/uling-dots
~/.local/share/uling-dots/install.sh
```

The folder matters: everything looks for itself there. The installer asks before it installs packages, and moves existing `~/.config/hypr` and `~/.config/uwsm` aside as `*.before-uling-dots`.

On a fresh system, turn on the services the panels use:

```sh
sudo systemctl enable --now NetworkManager bluetooth power-profiles-daemon
```

Then log out and choose **Hyprland (uwsm-managed)** on the login screen. Without a login screen, run `uwsm start hyprland-uwsm.desktop` in the console.

**First steps:** press `Super` for the launcher and `Super+,` for Settings. Set your city in Settings → Weather, your screens in Settings → Displays, arrange the top islands in Settings → Panels & dock, and add widgets in Settings → Widgets.

**Update:**

```sh
git -C ~/.local/share/uling-dots pull && ~/.local/share/uling-dots/install.sh
```

**Uninstall:** `~/.local/share/uling-dots/install.sh --uninstall` removes what it installed and puts your old config back. Files you changed since then stay, and so do your settings in `~/.config/uling-dots`.

## Shortcuts

| Keys | |
|---|---|
| `Super` | Launcher |
| `Alt+Space` | Runner |
| `Super+Return`, `Super+E`, `Super+B` | Terminal, files, browser |
| `Super+A`, `Super+N`, `Super+,` | Control Center, notifications, Settings |
| `Super+Shift+V` | Clipboard history |
| `Alt+Tab` | Switch windows |
| `Super+Shift+Arrows` | Snap a window |
| `Super+Up`, `Super+F`, `Super+V` | Maximize, fullscreen, tile or float |
| `Super+Q`, `Super+L` | Close window, lock |
| `Super+1` … `Super+0` | Workspaces, with `Shift` to move the window there. Turn them off in Settings → Workspaces and the keys are free |
| `Super+Shift+S`, `Super+Print` | Screenshot of an area, of the screen |
| `Super+Shift+Escape` | Log out |

Settings → Shortcuts shows them all and changes them.

## Your own changes

Settings covers most things. For the rest, use these files, which updates never touch (samples in `examples/`):

- `~/.config/uling-dots/local.lua`: your own Hyprland Lua, loaded after ours
- `~/.config/uling-dots/env`: environment variables for the session

## Optional features

- **Calendar:** install `python-icalendar` and `python-recurring-ical-events`, then list your iCal addresses in `~/.config/uling-dots/calendars.json` and run `chmod 600` on it. Google Calendar needs your own OAuth client; `scripts/calendar-events.py` explains it at the top.
- **AI usage:** how much of your AI plans is left. Install and sign in to Claude Code (`claude`), Codex (`codex`) or Antigravity (`agy`), and it appears by itself; choose services in Settings → AI usage. For anything else, put a small script in `~/.config/uling-dots/usage.d/`. It prints a few lines of JSON; `scripts/ai-usage.py` explains the format, and `examples/usage.d/deepseek.py` is a working example that shows a balance.
- **Brightness of external screens:** install `ddcutil`.
- **Alarms that wake a sleeping PC:** `sudo bash ~/.local/share/uling-dots/system/uling-dots-wake/install.sh` lets your user set the hardware clock's wake time without a password.

## Only the shell

You can use the shell with your own Hyprland config. Clone as above, install the shell's packages from `packages.txt`, copy the folders in `shell/assets/fonts/` to `~/.local/share/fonts/`, and start it:

```lua
hl.on("hyprland.start", function()
    hl.exec_cmd("qs -p $HOME/.local/share/uling-dots/shell/qs")
end)
```

Bind what you need, for example:

```lua
local shell = "qs -p $HOME/.local/share/uling-dots/shell/qs ipc call "
hl.bind("SUPER + D", hl.dsp.exec_cmd(shell .. "launcher toggle"))
hl.bind("SUPER + A", hl.dsp.exec_cmd(shell .. "controlcenter toggle"))
hl.bind("SUPER + N", hl.dsp.exec_cmd(shell .. "notifications toggle"))
hl.bind("SUPER + comma", hl.dsp.exec_cmd(shell .. "settings toggle"))
```

If you tile windows, keep them out from under the islands with `reserved_area = { top = 42, right = 0, bottom = 0, left = 0 }` in your `hl.monitor` rule.

For blur behind the panels, copy the layer rules at the end of `hypr/look.lua`.

Without our Hyprland config there is no snapping, no title bars, no Alt+Tab switcher, and Settings cannot change displays, input, shortcuts, idle times or the cursor. Those pages say so. Only one notification daemon can run, so stop yours first.

## Good to know

- Windows open floating. `Super+V` tiles the active one.
- Choosing another scheme in Settings → Appearance also tells apps to be light or dark (GTK, Firefox and others that ask the desktop), and colours KDE apps if `plasma-workspace` is installed. Apps with their own theme keep it. With the default Dark scheme nothing outside is changed; for dark apps then: `gsettings set org.gnome.desktop.interface color-scheme prefer-dark`.
- Your own themes are small files in `~/.config/uling-dots/themes/`. An imported theme can only contain colours.
- The title bars are a Hyprland plugin built on your PC, and must be rebuilt when Hyprland updates. The installer offers a pacman hook for that. If a new Hyprland is not supported yet, windows have no title bars until it is. The Glass surface uses a second plugin, [HyprGlass](https://github.com/Hyprnux/hyprglass), for its edges; without it Glass is plain blur.
- Quickshell 0.3.2 has a bug that can crash the shell when it starts. The installer offers to build it with a fix, which takes a few minutes. An update from the repositories can replace that build; if the shell then crashes at start, run `~/.local/share/uling-dots/system/quickshell/build`. To go back to the normal package: `sudo pacman -S quickshell`.
- Weather comes from Open-Meteo. It receives the city names you look up and, once a location is set, its coordinates with every forecast. Until you do either, nothing is sent. "Use approximate location" asks [ipwho.is](https://ipwho.is) where your internet address is, only when you press it.

This is my own desktop, shared as is. Issues and ideas are welcome, but I cannot promise support.

## Licence

MIT, see [LICENSE](LICENSE). The fonts, logos and a few other parts have their own terms: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
