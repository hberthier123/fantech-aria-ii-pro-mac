# Aria Control

An unofficial native macOS utility for the Fantech Aria II Pro (XD7V2P). Connect the StrikeSpeed Pro receiver, wake the mouse and open **Aria Control**. It reads the current onboard profile. Edit the settings and click **Apply** to write them to the mouse. Click **Refresh** after switching stages with the physical DPI button.

- Configure up to four DPI stages, choose the active stage, and set sensitivity from 50 to 26,000 DPI in steps of 50.
- Choose 125, 250, 500, 1,000, 2,000, 4,000 or 8,000 Hz on the 8K receiver.
- Adjust click debounce (0–20 ms), lift-off distance (1 or 2 mm), Motion Sync, angle snapping and ripple control.
- Read the battery percentage and charging status when the device supplies them.

The app checks the device identity, re-reads the profile before writing, and verifies changes against onboard settings. If a transfer is interrupted, use **Refresh** to see which edits reached the mouse. You can quit the app after applying changes.

## Build and open

Requires macOS 13 or later and a Swift 5.9+ toolchain to build. The build script produces a locally signed app for the build Mac’s architecture.

```sh
./scripts/build-app.sh
```

Copy `dist/Aria Control.app` to Applications and open that copy. If macOS requests Input Monitoring, enable **Aria Control** in **System Settings → Privacy & Security → Input Monitoring**, then quit and reopen the app. The permission lets the app read configuration replies from the mouse. Verify it in the app window by checking that the DPI and polling rate appear.

If the switch is already on after installing a new local build and the app keeps asking, macOS may still have the previous build’s signature on file. Quit Aria Control, run `tccutil reset ListenEvent local.aria-control.app`, then reopen the Applications copy and enable its new entry. This resets only Aria Control’s Input Monitoring permission.

The default build uses an ad hoc signature. If you have an Apple code-signing identity, set `ARIA_SIGNING_IDENTITY` to its name or fingerprint when building and use the same identity for updates. A Terminal connection check is available with `swift run AriaControl --status`. The standalone app has its own permission.

## Hardware coverage

Tested on macOS with the StrikeSpeed Pro USB receiver (`3554:f523`). Direct USB (`3554:f5a5`) is recognized from the Windows driver and still needs a hardware test. Connect one endpoint at a time. Bluetooth configuration, macros, button remapping and firmware updates are outside this version.

The settings layout, sensor encoding, model IDs and supported controls were obtained from the Fantech XD7V2P V1.1 Windows package. Report framing was cross-checked against the [OpenMouse CompX implementation](https://github.com/OpenMouse-Project/mouse-protocol/blob/00da21e02165e3ddc67ee330bdf39a6fa29e89f7/src/teevolution/index.ts). The app communicates through macOS IOKit and has no third-party runtime dependencies.

## Verification

Run `swift test` for offline protocol checks. With the mouse awake, `ARIA_TEST_MOUSE=1 swift test` also temporarily changes the DPI, stage selection, polling rate and tracking controls, verifies them through a fresh device session, and restores the initial settings. The test checks the configured rate stored on the device. Measuring USB report timing under motion is a separate test.

## License

[MIT](LICENSE)
