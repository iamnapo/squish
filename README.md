# Squish

> Shrink screen recordings to fit Slack, GitLab & co.

[![build](https://badges.iamnapo.me/ci/iamnapo/squish)](https://github.com/iamnapo/squish/actions) [![style](https://badges.iamnapo.me/style)](https://iamnapo.me)

<p align="center"><img src="screenshot.png" width="900" alt="The Squish window"></p>

## Install

You need macOS 26 or later. Download `Squish.zip` from the [latest release](https://github.com/iamnapo/squish/releases/latest) and move `Squish.app` to `~/Applications`, or build it yourself with the Xcode Command Line Tools:

```console
git clone https://github.com/iamnapo/squish.git
cd squish
make install
```

This builds `Squish.app` and copies it to `~/Applications`. The same app runs on Apple silicon and Intel Macs, so you can copy it to another Mac. If you downloaded or copied it, clear the download flag there once:

```console
xattr -dr com.apple.quarantine ~/Applications/Squish.app
```

## Usage

Pick a size at the bottom of the window first. Then drop a video on the window, or on the Squish icon in the Dock or menu bar. You can also press ⌘O, click one of your recent screen recordings, or right-click a video in Finder and pick Services → Squish Video.

The window plays your video at high speed while it squishes, and the icons fill up as it goes. When it's done, the new file is already on your clipboard, so you can paste it straight into Slack. It's saved as `<name>-<size>MB.mp4` next to the original, with a number added if that name is taken. To use it somewhere else, drag it out of the window or click share.

The gear icon opens Settings. That's where you can save to Downloads instead, or hide the Dock icon and run Squish from the menu bar.

## How it works

Squish re-encodes with the H.264 encoder built into macOS, so there's no ffmpeg to install. The video bitrate is `size × 8,000,000 × 0.95 / duration`, minus 64 kbit/s for audio. Output is capped at 1920px wide and 30 fps. If the file still comes out too big, Squish encodes it again at a lower bitrate. When a lower bitrate stops making the file smaller, it lowers the resolution too, and it gives up after four tries.

## Development

```console
make test # needs ffmpeg to generate test videos
make app  # builds Squish.app in the repo
make icon # redraws Icon.icns from Sources/Squish/Logo.swift
```
