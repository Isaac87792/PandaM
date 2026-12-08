PandaM
======

A small, native [Pandora](https://www.pandora.com/) player for the Mac. It lives in your menu bar, shows a compact player while you work, and opens into a full window when you want your stations and history.

PandaM is an unofficial app. It is not made by, endorsed by or affiliated with Pandora Media, LLC. You need your own Pandora account to use it.

![The expanded window: stations, now playing and recently played](Documentation/Screenshots/expanded-dark.png)

| Compact player | Menu bar |
|---|---|
| ![Compact player](Documentation/Screenshots/compact-dark.png) | ![Menu bar panel](Documentation/Screenshots/menubar-panel-dark.png) |

Features
--------

- **Three ways to listen.** A compact player that stays out of the way, an expanded window with your stations, the song playing and your recently played songs, and a panel in the menu bar. Hide every window and the music keeps playing.
- **Your stations.** Play, filter, create, rename, edit and delete stations, and change a station's mode. Click the station name in the compact player to switch stations from there. Stations sort by recently played, or by name or date.
- **Rate as you go.** Like, dislike, or mark a song "tired of it" (Pandora skips it for a month). Rate songs you heard earlier from the recently played list.
- **Fits the Mac.** Dark and light mode, media keys and Now Playing in Control Center, optional notifications, open at login, keep the player on top, and a menu-bar-only mode with no Dock icon.
- **Private by design.** Your password is kept in your Mac's keychain. PandaM talks only to Pandora.

Requirements
------------

- macOS 13 Ventura or later
- Apple silicon or Intel Mac
- A Pandora account (free or paid)

Install
-------

1. Download the latest `PandaM-x.y.z.dmg` from the [Releases](../../releases) page.
2. Open the DMG and drag **PandaM** into **Applications**.
3. Open PandaM. The app isn't notarized by Apple, so the first time macOS says it can't check it. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.
4. Sign in with your Pandora email and password.

When PandaM first reads your saved password, macOS may ask for your Mac's password. Click **Always Allow** so it doesn't ask again. Each new version of PandaM asks once.

Keyboard shortcuts
------------------

| Shortcut | Action |
|---|---|
| Space | Play or pause |
| ⌘→ | Next song |
| ⌘L | Like |
| ⌘D | Dislike |
| ⌘T | Tired of this song |
| ⌘N | New station |
| ⌘O | Open the player |
| ⌘E | Switch between the compact player and the expanded window |
| ⌘, | Settings |

Build from source
-----------------

You need Xcode on macOS.

    git clone <this repository>
    cd PandaM
    make                            # Debug build in ./build/Debug
    make CONFIGURATION=Release      # Release build in ./build/Release

Or open `PandaM.xcodeproj` in Xcode and run the **PandaM** scheme. The unit tests run with **Product › Test** (⌘U).

The interface is SwiftUI (`Sources/UI/`) on top of the original Objective-C playback and Pandora code. `Documentation/` has notes on the audio streamer, station modes and contributing.

Coming from Hermes or ApolloGene
--------------------------------

The first time PandaM starts, it copies your settings, saved Pandora sign-in and saved stations from Hermes or ApolloGene. The old copies are left where they were.

Credits and licence
-------------------

PandaM is based on [ApolloGene](https://github.com/dtseto/Hermes-master) by David Seto, a fork of [Hermes](https://github.com/HermesApp/Hermes) by Alex Crichton, Nicholas Riley, Winston Weinert and other contributors. It is released under the same MIT licence; see [`LICENSE`](LICENSE). The upstream README is kept in [`Documentation/Upstream-README.md`](Documentation/Upstream-README.md).

Pandora is a trademark of Pandora Media, LLC. PandaM is not connected with it.
