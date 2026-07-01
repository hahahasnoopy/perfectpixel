# PerfectPixel Floating

Lightweight native macOS floating overlay for comparing a design image against any app or browser window.

## Run

```sh
./scripts/run.sh
```

## Use

- Drag an image onto the floating window, or use the status bar menu.
- Use Figma to import a selected node URL as an overlay image.
- Drag the dark handle to move the overlay.
- Drag the top comparison slider to make the passed area transparent.
- Adjust opacity and rotation from the compact controls.
- Enable click-through when you want the overlay to stop catching mouse input.
- Use the status bar menu to disable click-through again.

## Build

```sh
./scripts/build.sh
```

The generated app is `.build/PerfectPixel Floating.app`.

## Figma

Use the status bar menu or the control panel's Figma button, then paste a selected node URL and a Figma personal access token. Tokens are saved in macOS Keychain when enabled.

This project is intentionally native AppKit/Swift, not Electron.
