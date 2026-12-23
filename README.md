# arch-tide

The Arch Linux desktop on `cipher` (Framework 13, AMD): Hyprland with the **Tide** theme, which is dark teal glass with a #6fd3ee accent.

The repo mirrors the home folder. Real paths such as `~/.config/hypr` are symlinks into this repo, so you edit in either place and git sees the change.

## What's here

| Path | What it is |
| --- | --- |
| `.config/tide/` | **Start here.** `tide.toml` holds the design tokens (colours, glass, fonts, cursor, motion) and a few settings: accessibility (reduce motion, larger text, high contrast), the clock (12/24-hour, seconds) and click-to-focus. `apply.py` writes them into `gen/`, one file per app. `marks/` holds the white app marks used for notification icons. `boot/` holds the boot splash. |
| `.config/hypr/` | Hyprland (Lua config), the app-switcher logic (`appswitch.lua`), hyprlock and hypridle, and the wallpaper keys |
| `.config/quickshell/` | Quickshell panels: `appswitch` (Cmd+Tab style switcher), `launcher` (command palette with an app allowlist, and clipboard history from `cliphist`), `overview` (Mission Control: the workspace's windows spread out on glass cards, under miniatures of every workspace; drag a window onto one to move it, middle-click to close, type to pick out), `tide` (quick settings, the glance panel from the clock, notifications, the volume/brightness pop-up and the power menu) |
| `.config/waybar/` | The top bar, in three zones: on the left, a pager that always shows 5 workspaces and the app tray; in the middle, the clock and your next meeting with a countdown ring (once today's are over, tomorrow's first, with its time); on the right, what's playing on Spotify (only Spotify: a video in the browser never takes it over; the album art, a small live spectrum of Spotify's sound, the title and the artist while it plays (scrolling now and then if they're too long), the art dimmed while paused; click for its controls), CPU and memory sparklines (drawn by the glance panel), the battery and a quick-settings glyph. Other system icons show only while something's on or wrong: the microphone in use, Do not disturb, no network, muted, and so on |
| `.config/ghostty/` | The terminal |
| `.config/yazi/` | The file manager; `make_theme.py` builds `theme.toml` |
| `.config/nvim/`, `starship/`, `bat/` | Editor, prompt and pager |
| `.config/btop/themes/` | btop's Tide theme, with no background of its own so the terminal's glass shows through (btop rewrites `btop.conf` itself, so that isn't here) |
| `.config/cava/` | The terminal visualizer (`cava`): whatever is playing, in Tide's colours |
| `.local/bin/viz` | `viz` in a terminal: what's playing as a wave of pixels that dissolves at the top (<kbd>c</kbd> changes the colours: aurora, sunset, tide; <kbd>q</kbd> quits). cava does the listening |
| `.config/gtk-*/settings.ini` | Dark preference for GTK apps |
| `.config/systemd/user/dropbox.service.d/` | Runs Dropbox's self-updating copy (stops a restart loop) |
| `.config/systemd/user/xdg-desktop-portal-hyprland.service.d/` | Raises the portal's open-file limit (it leaks some per monitor added; when full, global shortcuts such as Wispr Flow's stop) |
| `.local/share/applications/` | Yazi as the folder handler; ChatGPT run natively on Wayland |
| `.zprofile` | Auto-login on tty1 starts Hyprland via `start-hyprland` |
| `.zshrc` | Shell |
| `packages/` | Explicitly installed packages: `pacman.txt` (repos), `aur.txt` (AUR) |
| `scripts/link.sh` | Creates the symlinks and runs the generators |

These are generated and kept out of git: `.config/tide/gen/` and the boot images drawn by `boot/make-theme.py`.

## Set up a machine

```bash
git clone https://github.com/cte/arch-tide.git ~/arch-tide
sudo pacman -S --needed - < ~/arch-tide/packages/pacman.txt
paru -S --needed - < ~/arch-tide/packages/aur.txt
~/arch-tide/scripts/link.sh --force
sudo ~/.config/tide/boot/install.sh
sudo ~/.config/tide/system/install.sh
```

`link.sh` replaces anything already at the linked paths (`--force`), then:

- runs `tide/apply.py`, which writes `gen/`, sets the cursor, and builds the notification icons
- turns on btop's Tide theme, unless you've picked another
- hides launcher apps that aren't on the allowlist
- makes Yazi the folder handler
- fixes Wispr Flow's icon name

Run it without `--force` and it only links paths that are free. `--adopt` moves this machine's own files into the repo first.

`boot/install.sh` sets up the Plymouth disk-unlock splash, auto-login on tty1, and a fallback boot entry, "Arch Linux (no splash)".

`system/install.sh` installs the rest that lives outside `~`: a logind drop-in so a short press of the power key opens the Tide power menu instead of shutting down.

The lock screen also unlocks with a fingerprint. Enrol a finger once:

```bash
fprintd-enroll
```

### Google Calendar

The agenda panel and the bar's meeting countdown read Google Calendar through its API, read-only. Google needs an OAuth client of your own, made once (any machine can use the same one):

1. In [Google Cloud Console](https://console.cloud.google.com/), create a project (say "Tide").
2. APIs & Services, Library: turn on the **Google Calendar API**.
3. Google Auth Platform: get started with an app name and your email. Audience: **Internal** for a Google Workspace account whose organization owns the project, otherwise **External** with yourself as a test user. An External app left in Testing signs you out every 7 days. To publish it, fill in Branding first: homepage `https://github.com/cte/arch-tide`, privacy policy `https://github.com/cte/arch-tide/blob/main/PRIVACY.md` ([PRIVACY.md](PRIVACY.md)), and `github.com` under authorized domains. Then "Publish app" on Audience, and sign in again. Google warns at sign-in that the app isn't verified (it's yours: Advanced, continue).
4. Clients, Create client: type **Desktop app**. Download its JSON.

Then on each machine:

```bash
mkdir -p ~/.local/share/tide/google
mv ~/Downloads/client_secret_*.json ~/.local/share/tide/google/client.json
~/.config/quickshell/tide/gcal.py login
```

The sign-in opens your browser (or click "Sign in to Google" in the agenda panel). Once you're signed in, your account shows beside the day in the agenda panel: click it to open Google Calendar, switch accounts, or sign out (which also revokes Tide's access at Google). The client and the sign-in stay in `~/.local/share/tide/google/`, outside the repo. Events come from the calendars ticked in Google Calendar's sidebar, refreshed every minute; declined events are left out. iCal links in `~/.local/share/tide/calendars` still work alongside (see `quickshell/tide/agenda.py`).

### Other machines

`.config/hypr/hosts/<hostname>.lua` holds one machine's own additions; `hyprland.lua` loads it when the hostname matches. `hosts/vega.lua` is the example: a tower used over Sunshine/Moonlight, with a virtual display and no idle lock or screen-off. On a machine that isn't `cipher`, leave out the packages for other hardware (`amd-ucode`, `vulkan-radeon`), and skip `boot/install.sh` unless it boots with systemd-boot and an encrypted disk.

The Phinger cursor isn't packaged here. Install it from [phinger-cursors releases](https://github.com/phisch/phinger-cursors/releases) into `~/.local/share/icons`.

## Changing the look

Edit `~/.config/tide/tide.toml`, then:

```bash
~/.config/tide/apply.py --reload
```

Never edit `gen/` by hand. If the change touches the boot splash, rerun `sudo ~/.config/tide/boot/install.sh`.

## Keys

`kb_options = ctrl:swap_lalt_lctl`, so the key **labelled Ctrl** sends Alt, and the key **labelled Alt** sends Ctrl. The table uses the labels on the keys.

| Keys | Action |
| --- | --- |
| Super+Space | Command palette: apps, open windows, settings pages, a calculator (Enter copies the result) |
| Alt+Tab (+Shift) | App switcher: next (previous) app, the Mac's Cmd+Tab |
| …then W / Q | Close the selected window / all of its app's windows |
| Alt+\` (+Shift) | Next (previous) window of the app you're in |
| Alt+M | Minimize (listed last in the switcher; pick it to bring it back) |
| Super+Shift+V | Clipboard history: Enter pastes, Shift+Enter copies, Alt+Shift+P pins, Alt+⌫ deletes, Alt+Shift+⌫ twice clears |
| Super+. | Emoji, symbols and kaomoji (Enter types it, Shift+Enter copies) |
| Super+Shift+N | Name the workspace you're on (shown in Mission Control; empty clears it) |
| Super+Shift+X | Pick a colour from the screen (copies the hex value) |
| Super+Ctrl+↑, or 3-finger swipe up | Mission Control (Super+Ctrl+↓, a swipe down or Esc closes) |
| …then Alt+W or Delete / Shift+1…9 | Close the selected window / send it to that workspace |
| Super+Q / E | Terminal / files (Yazi) |
| Super+` | Drop-down terminal |
| Super+C | Close window |
| Super+F / V | Fullscreen / float (a window that starts floating is centred) |
| Super+Shift+F / Shift+C | Maximize, keeping the bar / centre a floating window |
| Super+= / Super+- (Shift+-: reset) | Zoom the screen in / out around the pointer |
| Shift + volume or brightness keys | 1% steps instead of 5% |
| Super+T / P | Flip the split / pseudotile |
| Super+Escape / Shift+Escape | Lock / sleep |
| Super+1…0 (+Shift) | Go to workspace (move window there) |
| Super+Ctrl+←/→ (+Shift) | Previous/next workspace (take the window along) |
| Super+arrows or H/J/K/L (+Shift) | Focus (move) window |
| Super+S (+Shift) | Scratchpad |
| Super+W / Shift+W | Random wallpaper / wallpaper gallery |
| Super+Alt+←/→ | Previous/next wallpaper |
| Print, Shift+Print, Super+Print | Screenshot of a region, a window, or the whole screen |
| Super+Shift+P | Screenshot of a region, for keyboards without Print |
| Super+Shift+R | Record the screen: drag a region or click a screen; again (or the red dot in the bar) stops |
| Super+Shift+T | Copy the text in a region (OCR) |
| Alt+Shift+5 | Capture bar: screenshot a region, window or screen, record, copy text; T sets a 3 or 10 s timer |
| F10 | Airplane mode |
| Super+A, or click the glyph beside the battery | Quick settings (scroll over the glyph for volume) |
| Click what's playing in the bar | The music panel: cover, title, artist and album, seek bar, back / play / next (Space, Left and Right too), and an open icon at the top right that brings the player forward, as the cover and title do. Middle-click the bar's title to play or pause |
| Super+N, or click the clock | Calendar: the month and the weather; click a day for its events |
| Click the sparklines | System: CPU, GPU, memory, disk and network, and the processes using the most CPU or memory, measured as btop does (click one to switch to its app; Quit on hover, click twice) |
| Click the next meeting in the bar | The agenda: today's events from Google Calendar (click one to open it); while a call is on or starts within 10 minutes, a Join button tops the list (Enter joins too). Zoom calls open in the Zoom app. A heads-up with a soft chime 5 minutes before each meeting; a minute before, an alert that stays until you dismiss it, sounds, comes through Do not disturb, and has its own Join button (both alerts do) |
| Super+Backspace / Return | Dismiss / open the newest notification |
| Super+Shift+D | Do not disturb |
| Super+M, power key, or the power button in quick settings | Power menu (log out, restart, shut down…) |
