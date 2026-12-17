# Desktop image clipboard

Native implementation of the `silique.notes/clipboard` method channel for the
desktop runners. Android keeps its own `SiliqueClipboard.kt` implementation of
the same channel; the contract below is the common Dart-facing one.

The channel is only used for explicit user actions: a paste gesture/menu calls
`read`, and "Copy image" calls `writeImage`. No platform implementation listens
to clipboard changes, reads the clipboard in the background, writes image bytes
to disk, or logs image content.

## Contract

Channel name: `silique.notes/clipboard`. Standard method codec.

### `read`

Result is one of:

- `{}` (empty map) - the clipboard holds no image. Dart falls back to its own
  text clipboard read. `text` is intentionally not included by the native side.
- `{media: [{bytes: Uint8List, mimeType: String}], hasUnsupportedMedia: false}`
  - exactly one image item. `mimeType` is `image/png` on Linux GTK3/GTK4 and
  macOS. Windows returns `image/png` for the registered `PNG` format and
  `image/bmp` for `CF_DIB`/`CF_DIBV5` (a BMP file header is added; see below).
  Dart accepts both MIME types and re-encodes on import.
- `{media: [], hasUnsupportedMedia: true}` - the clipboard carries an image but
  it cannot be read/decoded within the limits, or the platform format is not
  supported. Dart must not fall back to a textual representation in this case.

Limits, identical to Dart (`NativeImageClipboard.maxBytes/maxPixels`):

- at most 10 MiB of image bytes (`read` reports the image as unsupported when
  the encoded image exceeds the limit);
- at most 16,777,216 pixels (16M), checked from the PNG IHDR on Linux/macOS/
  Windows and from the decoded `GdkTexture`/`GdkPixbuf` on Linux.

A clipboard containing both text and an image returns the image (matching
Android, where `text` is `null` when media is present). Reading text is not
implemented natively; the Dart layer handles text-only paste with its existing
clipboard path.

### `writeImage`

Arguments: `{bytes: Uint8List, mimeType: "image/png"}`. Result: `null`.

The bytes must be a PNG (signature, first chunk `IHDR`, non-zero dimensions, at
most 16M pixels, at most 10 MiB). Both Linux runners and Windows additionally
decode/validate the PNG stream before writing (Windows validates the chunk
framing through `IEND`; the GTK runners decode with GdkTexture/GdkPixbuf).
macOS validates the header and best-effort decodes the PNG for its extra TIFF
representation. Errors are returned as `PlatformException`:

| code | meaning |
| --- | --- |
| `invalid_arguments` | missing/incorrect map, `mimeType`, or `bytes` |
| `unsupported_mime` | `mimeType` is not `image/png` |
| `too_large` | more than 10 MiB or more than 16M pixels |
| `invalid_image` | empty bytes, not a PNG, or a PNG that fails decoding |
| `clipboard_unavailable` | the system clipboard could not be opened/written |

Other methods (for example Android's `readUri`) respond with
`notImplemented`.

## Platform implementations

### Linux GTK4 (`linux-gtk4/`, release runner)

`linux-gtk4/runner/my_application.cc` registers the channel right after
`fl_register_plugins()`, once the `FlView` has an engine, using
`fl_view_get_engine()`/`fl_engine_get_binary_messenger()`. The channel is kept
alive by the engine's binary messenger, so the runner does not store it. The
implementation is in `linux/runner/clipboard_channel.cc` (shared with the GTK3
runner, selected with `GTK_MAJOR_VERSION`; `linux-gtk4/runner/CMakeLists.txt`
compiles that file and adds its directory to the include path).

- `read`: inspects `GdkClipboard` formats. If they contain `GDK_TYPE_TEXTURE`
  or any `image/*` MIME type, it calls `gdk_clipboard_read_texture_async()`;
  on success it checks the texture dimensions, converts with
  `gdk_texture_save_to_png_bytes()`, and validates the result. Read errors or
  oversized images become `hasUnsupportedMedia: true`. No image formats -> empty
  map. The callback holds references to the `FlMethodCall` and `GdkClipboard`
  and responds exactly once from the GLib main loop.
- `writeImage`: checks the PNG header/limits, converts to a `GdkTexture` with
  `gdk_texture_new_from_bytes()` (validating the full stream), then calls
  `gdk_clipboard_set_texture()`. GTK serializes the texture as `image/png`,
  `image/tiff`, and `image/jpeg` for consumers that need different formats.
- Requires gtk4 >= 4.14 (the runner's CMake check); the clipboard texture APIs
  used here exist since GTK 4.6.

### Linux GTK3 (`linux/`)

`linux/runner/my_application.cc` registers the same channel the same way. The
GTK3 branch uses `GtkClipboard` (`GDK_SELECTION_CLIPBOARD`):

- `read`: checks advertised targets first with `gtk_clipboard_wait_for_targets()`
  so a text-only clipboard does not wait on an image request. Any `image/*`
  target marks the clipboard as image-bearing; `gtk_clipboard_wait_for_image()`
  decodes the best image format GdkPixbuf supports, then
  `gdk_pixbuf_save_to_bufferv(..., "png", ...)` produces the result. A failed
  decode for an image-bearing clipboard reports `hasUnsupportedMedia: true`.
  These GTK3 APIs are synchronous (they use a nested main loop while waiting);
  the GTK3 runner is a parity/fallback runner, not the release runner.
- `writeImage`: decodes the PNG with `gdk_pixbuf_new_from_stream()` and calls
  `gtk_clipboard_set_image()`, which lets GTK serve the image targets GdkPixbuf
  can generate.

### macOS (`macos/Runner/MainFlutterWindow.swift`)

The channel is registered next to the language/storage/keys channels. All work
runs on the platform (main) thread and responds exactly once.

- `read`: uses `NSPasteboard.general`. Preference order:
  1. `public.png` data, validated for signature/IHDR/size/pixels;
  2. `public.tiff` data converted with `NSBitmapImageRep` to PNG;
  3. other image types through `NSImage(pasteboard:)`/`NSBitmapImageRep`;
  4. otherwise `hasUnsupportedMedia: true` when the pasteboard advertises an
     image type (`NSImage.imageTypes`);
  5. otherwise `{}` (Dart reads text).
- `writeImage`: validates the PNG signature/IHDR and limits, calls
  `clearContents()`, writes `public.png`, and adds a best-effort `public.tiff`
  representation for older consumers (the TIFF is created only if the PNG
  decodes with `NSBitmapImageRep`; the PNG write itself is the contract).

### Windows (`windows/runner/flutter_window.cpp`)

The channel is registered in `FlutterWindow::OnCreate()` through the engine
messenger, next to `silique.notes/updates`. The handler lives on the UI thread.
`windows/runner/clipboard_image.h` contains the pure PNG/DIB helpers; the Win32
clipboard code is in `flutter_window.cpp`. The `MethodChannel` object is local
to `OnCreate`: it only registers the handler with the engine's binary
messenger, which owns it, so the existing `OnDestroy` teardown order and the
Windows shutdown contract tests are unchanged.

- `read`: `OpenClipboard` (with a bounded retry), then:
  1. registered `"PNG"` format (`RegisterClipboardFormatW(L"PNG")`): passed
     through as `image/png` after PNG chunk/limits validation;
  2. `CF_DIBV5`/`CF_DIB`: a correct `BITMAPFILEHEADER` is prepended to the DIB
     and the result is returned as `image/bmp`. `BITMAPINFOHEADER` (40) and
     V2/V3/V4/V5 headers are supported for 1/4/8/16/24/32 bpp with `BI_RGB`,
     `BI_BITFIELDS`, and `BI_ALPHABITFIELDS`; palette and inline mask sizes are
     accounted for in `bfOffBits`. JPEG/PNG-compressed DIBs and unknown
     compression schemes are rejected;
  3. `CF_BITMAP` is not converted directly. Windows normally synthesizes
     `CF_DIB` for bitmap-only clipboards; if neither a PNG nor a DIB is
     available but `CF_BITMAP` is, the result is `hasUnsupportedMedia: true`;
  4. otherwise `{}`.
- `writeImage`: validates the PNG and writes it as the registered `"PNG"`
  format (`GlobalAlloc`/`GlobalLock`/`SetClipboardData`, with `EmptyClipboard`
  first and `CloseClipboard` on every path). The block is freed only when
  `SetClipboardData` fails.

DIB-to-PNG conversion is deliberately not implemented on Windows: it would
require WIC/GDI+ (a new dependency and build surface that cannot be compiled or
tested on the AiBrain host). CF_DIB images are therefore returned as BMP, which
Flutter decodes and the Dart layer re-encodes. Two Windows limitations follow:

- A clipboard application that only understands `CF_DIB`/`CF_BITMAP` and does
  not read the registered `PNG` format will not see images copied by Silique.
- A clipboard that exposes only `CF_BITMAP` without a synthesized `CF_DIB` is
  reported as unsupported media rather than converted.

## Verification status (2026-12-17, AiBrain host)

Verified:

- `linux/runner/clipboard_channel.cc` compiles with `-std=c++14 -Wall -Werror`
  for GTK3 and GTK4 against real GTK headers (`pkg-config` version 3.24.49 and
  4.18.6) and the Flutter Linux public headers from the local toolchain
  (GTK4 build with `-Wno-deprecated-declarations`, matching the runner CMake).
- Both `linux/runner/my_application.cc` and
  `linux-gtk4/runner/my_application.cc` compile against those headers (with a
  stub `flutter/generated_plugin_registrant.h`; the real generated registrant is
  produced by `flutter build`).
- Both runner `CMakeLists.txt` files configure in a minimal CMake harness (the
  GTK4 one resolves `clipboard_channel.cc` from `linux/runner` and adds the
  include directory; CMake 3.22 is not the release toolchain, but path and
  source wiring are exercised).
- `windows/runner/flutter_window.cpp` passes a MinGW-w64 (GCC 14, C++17) syntax
  and type check of the complete translation unit, with `-Wall -Wextra
  -Werror` and the Flutter Windows client wrapper headers (no MSVC, no
  linking, no Win32 runtime behavior). This is a compile check only; MSVC `/W4
  /WX` is still the authoritative build.
- `windows/runner/clipboard_image.h` was compiled on the host with
  `g++ -std=c++17 -Wall -Wextra -Werror` (also `-Wconversion
  -Wsign-conversion`) and exercised with synthetic inputs: PNG parsing (valid,
  trailing data, truncated, bad signature, oversized IHDR) and DIB-to-BMP
  conversion (24 bpp, 32 bpp bitfields, 8 bpp palette, explicit palette with
  32 bpp, top-down, V5 header; oversized pixels/bytes, compressed DIB, and
  malformed-header rejection). The produced BMP headers and pixel offsets were
  inspected with a script.
- The existing portable native tests that read these files
  (`tool/test_native_language.py`, `tool/test_windows_shutdown.py`,
  `tool/test_keychain_label_migration.py`, `tool/test_branding_compatibility.py`,
  and `tool/test_linux_native_dependencies.py` with the Android SDK's CMake on
  `PATH`) were rerun and pass.

Not verified on this host (no macOS/Windows/GTK4 build or real clipboard):

- Linking or running the Linux GTK3/GTK4 runners; the GTK4 engine is a patched
  fork, so its real build still has to be made with `tool/build_linux_gtk4.sh`.
- Compiling the Windows runner (no MSVC/Windows SDK) and the macOS runner (no
  Xcode/Swift). Real clipboard round-trips on any platform.
- The Dart-side payload validation, size limits and text fallback, the
  full-screen viewer and the Copy menu are covered by the widget tests; only
  the native round-trips remain unverified on this host.
