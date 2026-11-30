# Viewer pointer focus on v1.0.2-beta.11

## Behavior

- Opening or restoring a viewer, changing a device/display tab, or moving a window over a stationary local pointer must not capture the local pointer. Acquire relative input only after local pointer motion over the focused video surface. Preserve game-mouse mode and its release shortcut.
- A cursor report with no screen (`screen_id < 0`) is ambiguous, including when the visible remote pointer sits on a monitor not being streamed. It does not activate Smart relative input. Ignore peer restore coordinates unless the local viewer actually held a capture.
- Keep the existing absolute-coordinate mouse and drag paths. Gate relative input on the actual native grab, not merely the remote request for relative mode.

## Verification and versioning

1. Exercise the pointer activation policy in `windows_mouse/activation.rs` and the encoded cursor report path in `remote_cursor.rs`. Test idle, enter, leave, and replace, plus off-screen and in-screen hidden reports.
2. Use the fork's Windows Actions for formatting, locked tests and `cargo dist`. Attach the source commit and EXE checksum to the artifact; keep build products out of Git.
3. Manual acceptance: leave the remote cursor on monitor 2 while only monitor 1 is viewed; connect with the local cursor outside the video, then enter and leave each display tab. Repeat after reconnecting and switching devices in the shared window. Check that explicit game mouse still locks only over the video and can still be released. CI does not connect to live devices.
