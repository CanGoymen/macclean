<p align="center"><img src="docs/ikon.png" width="128" alt="MacClean"></p>
<h1 align="center">MacClean</h1>
<p align="center">A tiny, free Mac cleaner that lives in your MacBook's notch.</p>
<p align="center">English · <a href="README.tr.md">Türkçe</a></p>
<p align="center"><a href="https://github.com/CanGoymen/macclean/releases/latest"><b>⬇︎ Download the DMG</b></a></p>

<p align="center"><img src="docs/en/panel.png" width="500" alt="Small panel opened from the notch"></p>

Move the pointer to the notch and it slides down and grows. You see free space, CPU, GPU and memory use, chip temperature,
and the menu bar icons that are stuck behind the notch. While closed it uses about 10 MB of memory.

| Largest files | Memory, CPU and GPU | Drag, drop, quit |
|---|---|---|
| ![Largest files](docs/en/files.png) | ![Memory list](docs/en/memory.png) | ![Broom](docs/en/drag.png) |

<sub>Screenshots use sample data.</sub>

## Install

1. Download the DMG from the [latest release](https://github.com/CanGoymen/macclean/releases/latest) and drag MacClean to Applications.
2. Open it and move the pointer to the notch. There is no Dock or menu bar icon.
3. To start it with your Mac: click the panel, then **⋯ > Open at Login**.

Requires macOS 13 or later, Apple Silicon or Intel. On Macs without a notch it sits at the top center of the screen.

The interface follows your Mac's language, English or Turkish. To change it for MacClean only: System Settings > General >
Language & Region > Applications.

## What it does

- **Click free space:** the 50 largest files over 50 MB in your home folder. Start dragging one and a broom slides up; drop
  the file on it to move it to Trash. You can also drag files from Finder to the notch.
- **Clean:** deletes app caches and Xcode DerivedData.
- **Click CPU, GPU or RAM:** the apps using the most. Drop an app on the broom to quit it.
- **Unused apps:** suggests apps you have not used for an hour that take over 500 MB of memory, or at least 5% CPU or GPU, and
  quits them with one button.
- **Hidden icons:** shows menu bar icons that are behind the notch. Click to open them, ⌘-drag to reorder.

## What it deletes, and what it doesn't

- **Clean deletes permanently**, but only recognized app caches in `~/Library/Caches` and DerivedData. Running apps, Apple's
  caches and unrecognized folders are skipped. The list is in [Core.swift](Sources/Core.swift).
- Files are moved to Trash, never deleted. System folders and main folders such as Documents are protected.
- Apps are asked to quit normally first, so they can prompt you about unsaved work. If an app is still open after 5 seconds,
  dropping it again force quits it. Command line processes end without asking.
- Nothing is deleted or quit on its own.

## Permissions and privacy

MacClean does not connect to the network or collect data. Both permissions are optional:

- **Accessibility:** to find and click the hidden icons.
- **Screen Recording:** to show their real menu bar symbols. MacClean asks once, the first time it finds hidden
  icons. Only those small icon windows are
  captured, and nothing is written to disk. Without it you see app icons instead.

While looking for large files, macOS may also ask about folders such as Documents and Downloads. The GPU list and temperature
come from interfaces Apple does not document, so a macOS update may break them.

## Build from source

No dependencies; the Xcode command line tools are enough. Code comments are in Turkish.

    ./build.sh      # build/MacClean.app
    ./test.sh       # runs only in a temporary folder

Not affiliated with iMobie's product of the same name.

[MIT](LICENSE)
