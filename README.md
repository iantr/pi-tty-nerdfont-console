# pi-tty-nerdfont-console

![pi-tty-nerdfont](assets/banner.png)

## Beautiful Text-Mode Terminals on a Raspberry Pi

The purpose of this project is to show how to turn a Raspberry Pi into a
text terminal that actually looks good — Nerd Font glyphs, true
colour, native panel resolution, tmux, and a full-screen TUI that starts by
itself. No X, no Wayland compositor, no desktop.

I set this up because I wanted an always-on screen showing a self-hosted AI
assistant — mine sits as a prominent terminal in my office. Those TUIs are drawn
with Nerd Font glyphs, and on a stock Linux console every one of them comes out
as `▯`. I found the documentation scattered and mostly wrong for the Pi, so I'm
putting this out there along with detailed instructions so other folks might have
an easier time.

The stock Linux virtual console can't do the job. It renders a bitmap font at a
fixed 8x16 cell, has no font fallback, and caps out at 512 glyphs. The fix is
**[kmscon](https://github.com/Aetf/kmscon)**, a terminal emulator that talks
straight to KMS/DRM and renders TrueType through Pango, at the panel's real
resolution. You point systemd at `kmsconvt@tty1` instead of `getty@tty1` and the
console is simply better.

I built it twice, on two very different Pis, and they diverge almost right away:

| | `pi-zero` | `pi-4` |
|---|---|---|
| Board | Pi Zero 2 W | Pi 4 |
| OS | Raspberry Pi OS (Raspbian) trixie, **armhf** | Debian trixie, **arm64** |
| kmscon | packaged — `apt install kmscon` | **not packaged here**, build from source |
| DRM | one card, just works | **two cards**, kmscon picks the wrong one and hangs |
| Login hook | `tty`-based test | `tty` test **breaks on every restart** |
| Font size | 12 (small panel) | 14 (larger panel) |

kmscon isn't present in every distribution or on every architecture, and which
side of that line you land on depends on your OS and release rather than on the
board. `install.sh` handles it by asking apt and compiling kmscon locally only
if there's no package to install.

![The pi-4 console: kmscon rendering a full-screen TUI with Nerd Font glyphs at native panel resolution](assets/console-pi4.png)

This is an actual screenshot, not a photo of a monitor. It was captured over SSH
by reading kmscon's DRM framebuffer out of `/dev/mem` with
`scripts/grab-console.py`, since kmscon never touches `/dev/fb0`. Notice the
box-drawing, the disclosure triangles and the `❯` chevrons all rendering
properly. On a stock Linux VT every one of those is a `▯`.

![The same console at font-size 14 — fewer columns, heavier strokes, easier to read from across a room](assets/console-pi4-font14.png)

Here's the same panel at `font-size=14` instead of 11. Because kmscon renders
TrueType through Pango rather than a fixed bitmap cell, font size is a one-line
config change and the grid re-flows to suit — 152x49 in this case. Sitting a few
feet away, bigger wins.

The banner at the top of this README was made on that console with
[`toilet`](https://caca.zoy.org/wiki/toilet). It's a fair test of whether your
setup is working:

```bash
sudo apt install toilet
toilet -w 152 -f pagga -F gay "pi-tty-nerdfont"
```

`pagga` is drawn entirely from Unicode block elements and `-F gay` colours it
with true-colour escapes. On a properly configured kmscon console you get the
image above. On a stock Linux VT you get a wall of `▯` in eight colours.

**[→ Read the full write-up in ARTICLE.md](ARTICLE.md)** — both builds, every
trap I hit, and why each one happens.

## What's in the repo

```
install.sh                       one-shot installer - orchestrates everything below
ARTICLE.md                       the story, both builds, every trap and why it happens
configs/kmscon.conf              /etc/kmscon/kmscon.conf
configs/autologin.conf           systemd drop-in for kmsconvt@tty1
configs/resilience.conf          systemd drop-in — restart kmscon after a transient SEGV
configs/tmux.conf                ~/.tmux.conf (the two lines that matter under kmscon)
configs/bashrc-hook.sh           the console-launch hook (the portable version)
configs/61-kmscon-v3d-offseat.rules   udev rule — Pi 4 dual-DRM fix
configs/wifi-powersave-off.conf  NetworkManager - the glitchy-typing fix
scripts/build-kmscon-arm64.sh    source build for 64-bit Debian
scripts/install-nerd-font.sh     system-wide Nerd Font install + verification
scripts/assistant-tui.sh         the launcher the console actually runs
scripts/preflight.sh             13-point verification checklist
scripts/test-on-spare-vt.sh      exercise the real unit on tty4, never on tty1
scripts/preview-console.sh      try the font with a normal login on tty4
scripts/install-pi5-console.sh  back end for the Pi 5 boot-console option
scripts/grab-console.py          screenshot the live console via DRM + /dev/mem
assets/banner.png                the README banner, rendered on the console itself
assets/console-pi4.png           the pi-4 console at font-size 11
assets/console-pi4-font14.png    the same console at font-size 14
```

## Quick start

If you just want it working, run the installer. It works out what your board
needs, does it, and verifies the result:

```bash
git clone https://github.com/iantr/pi-tty-nerdfont-console.git
cd pi-tty-nerdfont-console
sudo bash install.sh
```

That single command installs kmscon (from apt where a package exists, from
source where it doesn't), installs and *verifies* the Nerd Font, writes the
config with a sensible font size for your board, applies the Pi 4 dual-DRM fix
only if your machine actually needs it, hands `tty1` over from getty, and then
runs the 13-point preflight so you find out about problems **before** you
reboot rather than after.

Useful flags:

```bash
sudo bash install.sh --dry-run          # show the whole plan, change nothing
sudo bash install.sh --user pi          # which account autologs in
sudo bash install.sh --font-size 14     # override the per-board default
sudo bash install.sh --force            # proceed on an untested board
```

Start with `--dry-run`. It prints every step it would take without touching the
machine.

When it finishes, edit `~/assistant-tui.sh` to launch whatever you want on the
screen, then `sudo reboot`.

### Doing it by hand

The installer only orchestrates the scripts and configs in this repo — nothing
is hidden inside it. If you'd rather drive each step yourself, or you're adapting
this to a board it doesn't know about:

**64-bit Pi (`pi-4`):**
```bash
sudo bash scripts/build-kmscon-arm64.sh
sudo bash scripts/install-nerd-font.sh
sudo install -m644 configs/61-kmscon-v3d-offseat.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=drm --action=change
```

**32-bit Pi (`pi-zero`):**
```bash
sudo apt-get install -y kmscon tmux fontconfig
sudo bash scripts/install-nerd-font.sh
```

Then the common part for either board:

```bash
sudo install -m644 configs/kmscon.conf /etc/kmscon/kmscon.conf
sudo mkdir -p /etc/systemd/system/kmsconvt@tty1.service.d
sudo install -m644 configs/autologin.conf /etc/systemd/system/kmsconvt@tty1.service.d/
install -m644 configs/tmux.conf ~/.tmux.conf
cat configs/bashrc-hook.sh >> ~/.bashrc
sudo systemctl daemon-reload
sudo systemctl disable getty@tty1.service
sudo systemctl enable  kmsconvt@tty1.service
bash scripts/preflight.sh          # verify BEFORE rebooting
```

Edit `--autologin <user>` in `configs/autologin.conf` to match your account, and
point the launcher at whatever TUI you want on the screen.

## Getting around in tmux

The console runs your TUI inside [tmux](https://github.com/tmux/tmux/wiki), and
that's doing real work for you. tmux keeps the session alive on the Pi itself, so
your program survives an SSH drop, a network blip, or a restart of the console
software. You can walk away and come back to exactly the screen you left.

If you've not used tmux before, here's just enough to get started.

Nearly every tmux command starts with a **prefix**: hold `Ctrl` and press `b`,
then let both go, then press one more key. It's two steps, not a chord. People
write it `Ctrl+B c`, meaning "prefix, then c".

| Keys | What it does |
|---|---|
| `Ctrl+B` then `c` | **C**reate a new window (a fresh shell alongside your TUI) |
| `Ctrl+B` then `n` | **N**ext window |
| `Ctrl+B` then `p` | **P**revious window |
| `Ctrl+B` then `w` | List all windows and pick one |
| `Ctrl+B` then `d` | **D**etach — leaves everything running, drops you to a plain shell |
| `Ctrl+B` then `?` | Every key binding there is |

Worth knowing separately: **`Ctrl+C` is not a tmux command.** It's the normal
Unix interrupt, and it stops whatever program is running in the current window.
Use it to break out of something that's stuck or scrolling forever. It doesn't
touch tmux itself, and it won't close the window.

To get back after detaching, or to reconnect over SSH:

```bash
tmux attach -t main
```

The bar along the bottom of the screen is tmux's, not your program's. The left
end lists your windows, and the one with an asterisk is the one you're looking
at.

One thing that catches people out: **tmux reads its config once, when the server
starts.** Editing `~/.tmux.conf` does nothing to a session that's already
running. Apply changes to a live session with:

```bash
tmux source-file ~/.tmux.conf
```

## A health signal worth knowing

```
tmux clients: /dev/pts/0: main [152x50 xterm-256color]
```

**152x50** means kmscon owns the display and is rendering at native resolution.
**80x23** means it isn't — that's the kernel framebuffer's default, which tells
you nothing took over the screen. The geometry alone tells you whether the build
worked, which is handy when you're checking remotely and can't see the panel.

The other one-line check is which unit owns tty1:

```bash
systemctl is-active kmsconvt@tty1 getty@tty1     # want: active / inactive
```

A **plain login prompt with a blinking cursor** on the console is not a neutral
state — it means kmscon died and `OnFailure=getty@tty1` replaced it. That prompt
is a failure indicator, not success.

## When kmscon crashes on its own

kmscon v9.0.0 segfaults intermittently a second or two after start. It isn't
reliably reproducible and it isn't caused by anything in this repo — it just
happens sometimes, including partway through boot.

That matters more than it sounds, because the stock unit has **no `Restart=`**
and does ship `OnFailure=getty@%i.service`. So a single crash permanently demotes
your console to a plain VT: stock font, blinking cursor, and nothing ever puts
kmscon back. From across the room it looks exactly like the Pi hung during boot.

`configs/resilience.conf` fixes that, and it deliberately uses `Restart=always`
rather than `Restart=on-failure`, because on-failure is not enough:

1. kmscon SEGVs → `OnFailure=` starts `getty@tty1`
2. getty takes ownership of tty1
3. `Restart=` fires, kmscon finds the VT busy, logs `destroying seat seat0 while
   still awake: -16` (EBUSY) and exits **status 0/SUCCESS**
4. status 0 isn't a failure, so on-failure doesn't retry — and getty has exited
   too (`Conflicts=`), so **nothing** owns tty1

For a console daemon, exiting cleanly is still wrong; it should run forever.
The burst limit stays generous so a genuinely broken kmscon eventually falls back
to getty rather than looping invisibly — a usable console beats a pretty one.

Verify it by injecting the real failure rather than trusting the config:

```bash
sudo kill -SEGV $(pgrep -f 'kmscon --vt=tty1')
# within ~6s: getty briefly takes tty1, then kmscon reclaims it with a NEW pid
systemctl is-active kmsconvt@tty1 getty@tty1     # active / inactive
```

A new pid is the proof — `rc=0` from `systemctl restart` would tell you nothing.

## Raspberry Pi 5: preview or install the console

The spare-console preview was tested on a **Pi 5 Model B Rev 1.1**, running
Debian 13 (trixie) arm64 with a Raspberry Pi 6.18 kernel and kmscon 10.0.4.
It uses the same CaskaydiaCove Nerd Font Mono as the Pi 4. Use the spare `tty4`
for a preview, or select `install.sh --pi5` to use the font on `tty1` at boot.
Both use a normal login prompt.

On Debian 13, enable [trixie-backports](https://backports.debian.org/Instructions/)
if it isn't already configured, then run:

```bash
sudo apt update
apt-get -s install --no-install-recommends kmscon/trixie-backports libtsm4/trixie-backports fontconfig
sudo apt-get install --no-install-recommends kmscon/trixie-backports libtsm4/trixie-backports fontconfig
# Skip the font installer if fc-match already resolves this exact family.
sudo bash scripts/install-nerd-font.sh
sudo bash scripts/preview-console.sh start 14
```

Select `libtsm4` from backports along with `kmscon`: trixie's base `libtsm4`
is too old for the tested package. Leave the packaged `autovt@` alias alone.

Press **Ctrl+Alt+F4** at the Pi and log in. To check a few glyphs, run
`printf '\u256d\u2500\u256e  \u276f  \ue0b0\n'` in Bash. With `tty4`
on screen, `sudo bash scripts/preview-console.sh status` over SSH checks that
kmscon holds the DRM device for a connected HDMI output. Log out of the
preview and return to the usual console (normally **Ctrl+Alt+F1**) before running
`sudo bash scripts/preview-console.sh stop`. The preview also goes away at
reboot; the installed packages and font remain.

On the tested Pi 5, kmscon set the connected VC4 HDMI output to its native
1680×1050 mode and loaded the Pango font. It also logged a dumb-buffer error
for the separate render-only V3D node. That error alone doesn't mean HDMI
failed. The Pi 4's udev seat rule was unnecessary for this preview.

### Make it the boot console

After installing the packages and font above, run:

```bash
sudo bash install.sh --pi5 --dry-run
sudo bash install.sh --pi5                 # optional: --font-size 16
```

The Pi 5 option is for the **Pi 5 Model B with trixie arm64**. It sets up a
normal `tty1` login and leaves the current session open. The change takes
effect on your next reboot. It preserves the packaged getty fallback and the
other virtual consoles; **Ctrl+Alt+F2** opens a stock console if needed.
To restore the stock `tty1` login for the next boot, run this from a spare
console or over SSH:

```bash
sudo bash install.sh --pi5 --rollback
```

## Other Raspberry Pi boards

The autologin and TUI installer was tested on the Pi Zero 2 W and Pi 4 Model B. On other
boards, use the spare-console preview first. Look for `cardN-HDMI-A-*` under
`/sys/class/drm/` to identify the display card, and use the foreground status
check to confirm kmscon opened it. See `ARTICLE.md` for the Pi 4 diagnosis.

## Licence

MIT — see [LICENSE](LICENSE).
