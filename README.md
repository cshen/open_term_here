# OpenTermHere

OpenTermHere is a small macOS menu-bar app that replaces a Finder shortcut
with opening an iTerm2 tab in Finder's current folder. The default shortcut is
`Cmd+T`.

It only intercepts the configured shortcut when Finder is the frontmost
application. That shortcut is left alone in every other application.

## Requirements

- macOS 13 or newer
- iTerm2
- Swift 5.9 or newer to build

## Build

```sh
chmod +x scripts/build-app.sh
./scripts/build-app.sh
```

The app is written to `dist/OpenTermHere.app`. Move it to `/Applications`,
then launch it.

## First launch

1. OpenTermHere shows a permissions window if Accessibility or Input Monitoring
   access is missing. Use its **Open Accessibility Settings…** and
   **Open Input Monitoring Settings…** buttons to enable OpenTermHere.
   Accessibility may be called **Device Control and Data Access** on your Mac.
2. The first time the app opens iTerm2, macOS may ask for permission to control
   Finder and iTerm2. Allow both. If access is denied, OpenTermHere shows an
   **Open Automation Settings…** button and a **Try Again** button.
3. Open a Finder window and press `Cmd+T`.

The terminal icon in the menu bar shows whether the shortcut is active. Its
menu also contains **Open Current Finder Folder** for testing the Finder and
iTerm2 integration without using the shortcut.

The permissions window updates every two seconds and closes once the required
access is granted. **Later** dismisses it without repeated reminders during the
same missing-permission state. If a granted permission is revoked, it appears
again. Use **Check Permissions…** in the menu to reopen the window at any time.

If an older build already has access but the shortcut still does not work,
quit the app, remove its old entries in Accessibility and Input Monitoring
settings, and add the rebuilt app from the location where you will run it.
The permissions window displays that location. Relaunch the app.
Local builds now use a stable signing requirement so subsequent rebuilds keep
the same permission identity.

For a command-line diagnostic report without changing settings, run:

```sh
./dist/OpenTermHere.app/Contents/MacOS/OpenTermHere --diagnose
```

The report includes `accessibilityGranted` and `activeEventTapAvailable`.
These values apply to the diagnostic process. When launched from a terminal,
macOS may attribute its permission checks to that terminal; use the running
app's **Check Permissions…** window to check the app's own permission state.

## Focus on hover

OpenTermHere can focus supported terminal windows after the pointer has hovered
over them and stopped moving for two seconds. Hover focus applies only to iTerm2,
Apple Terminal, kitty, and Ghostty windows; hovering over any other window does
not change focus. The pointer must be directly over an exposed part of the
terminal: another app's window, floating panel, menu, or dialog blocks hover
activation. A system-wide Accessibility hit test verifies the app under the
pointer before activation; if it cannot identify the window, focus stays put.
Use **Focus Window on Hover** in the menu to turn this behavior
on or off. The delay can be changed in the configuration file.

## Configuration

On first launch, OpenTermHere creates:

```text
~/Library/Application Support/OpenTermHere/config.json
```

The default file is:

```json
{
  "hoverFocus": {
    "enabled": true,
    "delay": 2
  },
  "shortcut": {
    "key": "T",
    "modifiers": ["command"]
  }
}
```

`hoverFocus.delay` is measured in seconds and must be between `0.5` and `10`.
Changing **Focus Window on Hover** in the menu updates `hoverFocus.enabled` in
the configuration file. Existing configuration files without a `hoverFocus`
section continue to use a two-second delay with hover focus enabled.

Choose **Open Configuration File…** from the menu, edit the file, then choose
**Reload Configuration**. For example, this changes the shortcut to
`Ctrl+Option+K`:

```json
{
  "shortcut": {
    "key": "K",
    "modifiers": ["control", "option"]
  }
}
```

Modifiers can be `command`, `control`, `option`, or `shift`. Common aliases
such as `cmd`, `ctrl`, and `alt` are also accepted. The shortcut matches the
listed modifiers exactly, so `command` and `command+shift` are different
bindings.

The key can be a letter, number, an unshifted punctuation key such as `-`, `=`,
`[`, or `/`, `F1` through `F20`, or a named key such as `Return`, `Space`,
`Delete`, `Escape`, `Home`, `End`, `PageUp`, `PageDown`, or an arrow key such
as `LeftArrow`. Letter and punctuation bindings use the standard ANSI key
positions.

## How it works

The app installs a macOS event tap for key-down events. When it sees the
configured shortcut while Finder is frontmost, it consumes the event and runs
an AppleScript that:

1. Reads the target folder of the frontmost Finder window.
2. Activates iTerm2, creating a window first if iTerm2 has none.
3. Creates a new tab and sends `cd -- <shell-quoted-path>` to its session.

Accessibility and Input Monitoring access are checked before the shortcut
monitor starts. The app checks the tap every two seconds and re-enables or
recreates it if it stops working. Finder and iTerm2 automation are controlled
separately under Privacy & Security > Automation.

## Support

If you find OpenTermHere useful, you can support its development:

<a href="https://buymeacoffee.com/chhshenq">
  <img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy me a coffee" width="217">
</a>
