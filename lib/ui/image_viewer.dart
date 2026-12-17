import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_language.dart';
import '../services/notebook.dart';
import '../storage/native_image_clipboard.dart';
import 'image_attachment_provider.dart';
import 'menu_route.dart';
import 'menus.dart';
import 'theme.dart';

/// A resolved note image that can be displayed and copied.
///
/// [readBytes] returns the original encoded bytes (not a decoded bitmap), so
/// copying always re-encodes the complete image as PNG.
@immutable
class SiliqueImageViewerSource {
  const SiliqueImageViewerSource({
    required this.image,
    required this.readBytes,
    this.semanticLabel,
    this.sensitive = false,
  });

  final ImageProvider<Object> image;
  final Future<Uint8List> Function() readBytes;
  final String? semanticLabel;

  /// Whether the image belongs to a hidden note. A sensitive viewer closes
  /// immediately when its owner asks it to (hidden lock / leaving the folder)
  /// and on app backgrounding.
  final bool sensitive;
}

final Uint8List _placeholderPixels = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jWZkAAAAASUVORK5CYII=',
);

/// 1x1 placeholder for destinations the note renderer cannot display.
ImageProvider<Object> siliqueImagePlaceholder() =>
    MemoryImage(_placeholderPixels);

/// Decodes a supported base64 `data:` image URI.
///
/// Rejects malformed, oversized and unsupported payloads without logging or
/// echoing any part of the destination. Returns `null` for anything the
/// viewer cannot safely display.
Uint8List? siliqueDataImageBytes(String destination) {
  if (!destination.startsWith('data:')) return null;
  final comma = destination.indexOf(',');
  if (comma < 0) return null;
  // Reject an obviously oversized payload before allocating the decoded
  // buffer; base64 expands by 4/3.
  final payloadLength = destination.length - comma - 1;
  if (payloadLength > (NativeImageClipboard.maxBytes * 4 + 2) ~/ 3) {
    return null;
  }
  final uri = Uri.tryParse(destination);
  final data = uri?.data;
  if (uri?.scheme != 'data' || data == null || !data.isBase64) return null;
  final mime = data.mimeType.toLowerCase();
  if (!NativeImageClipboard.mimeTypes.contains(mime)) return null;
  final Uint8List bytes;
  try {
    bytes = data.contentAsBytes();
  } on FormatException {
    return null;
  }
  if (bytes.isEmpty || bytes.length > NativeImageClipboard.maxBytes) {
    return null;
  }
  return bytes;
}

/// Returns a bytes loader for [destination], or `null` when unsupported.
///
/// Intended for the inline image context menu, which only needs the original
/// bytes. No image cache entry is created here.
Future<Uint8List> Function()? siliqueImageBytesReader({
  required String destination,
  required Notebook notebook,
  required String vaultId,
}) {
  final attachment = _attachmentId(destination);
  if (attachment != null) {
    return () => notebook.imageBytes(vaultId, attachment);
  }
  final bytes = siliqueDataImageBytes(destination);
  if (bytes != null) return () async => bytes;
  return null;
}

String? _attachmentId(String destination) {
  final match = imageReferencePattern.firstMatch(destination);
  if (match == null || match.start != 0 || match.end != destination.length) {
    return null;
  }
  return match.group(1);
}

/// Resolves a supported Markdown image destination into a viewer source.
///
/// [track] lets the owner register the produced provider for cache eviction
/// (hidden notes must not leave decoded pixels behind).
SiliqueImageViewerSource? resolveSiliqueImageSource({
  required String destination,
  required Notebook notebook,
  required String vaultId,
  required ImageProvider<Object> Function(ImageProvider<Object>) track,
  String? alt,
  bool sensitive = false,
}) {
  final attachment = _attachmentId(destination);
  if (attachment != null) {
    return SiliqueImageViewerSource(
      image: track(AttachmentImage(notebook, vaultId, attachment)),
      readBytes: () => notebook.imageBytes(vaultId, attachment),
      semanticLabel: alt,
      sensitive: sensitive,
    );
  }
  final bytes = siliqueDataImageBytes(destination);
  if (bytes != null) {
    return SiliqueImageViewerSource(
      image: track(MemoryImage(bytes)),
      readBytes: () async => bytes,
      semanticLabel: alt,
      sensitive: sensitive,
    );
  }
  return null;
}

/// Outcome of an image copy request, used for user-facing feedback.
enum SiliqueImageCopyResult { copied, failed, unsupported }

/// Converts any decodable image to PNG within the clipboard's size and pixel
/// limits. Throws when the source is not a supported image or the result is
/// too large; callers turn that into a generic message, never a byte dump.
Future<Uint8List> encodeSiliqueImageAsPng(Uint8List source) async {
  if (source.isEmpty || source.length > NativeImageClipboard.maxBytes) {
    throw const FormatException('Unsupported clipboard image');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(source);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width <= 0 ||
          descriptor.height <= 0 ||
          descriptor.width * descriptor.height >
              NativeImageClipboard.maxPixels) {
        throw const FormatException('Image dimensions are too large');
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
  final codec = await ui.instantiateImageCodec(source);
  try {
    final frame = await codec.getNextFrame();
    try {
      if (frame.image.width <= 0 || frame.image.height <= 0) {
        throw const FormatException('Image could not be decoded');
      }
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw const FormatException('Image could not be encoded');
      }
      if (data.lengthInBytes > NativeImageClipboard.maxBytes) {
        throw const FormatException('Image is too large');
      }
      return Uint8List.fromList(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Future<SiliqueImageCopyResult> _copyImageToClipboard(
  Future<Uint8List> Function() readBytes,
) async {
  if (!NativeImageClipboard.supportsImageWrite) {
    return SiliqueImageCopyResult.unsupported;
  }
  try {
    final png = await encodeSiliqueImageAsPng(await readBytes());
    await const NativeImageClipboard().writeImage(png);
    return SiliqueImageCopyResult.copied;
  } catch (_) {
    // Deliberately generic: never surface image bytes, destinations or
    // platform payloads in logs or UI.
    return SiliqueImageCopyResult.failed;
  }
}

String _copyResultMessage(SiliqueImageCopyResult result) => switch (result) {
  SiliqueImageCopyResult.copied => tr(
    'Skopiowano obraz do schowka.',
    'Image copied to the clipboard.',
  ),
  SiliqueImageCopyResult.failed => tr(
    'Nie udało się skopiować obrazu.',
    'Could not copy the image.',
  ),
  SiliqueImageCopyResult.unsupported => tr(
    'Nie można skopiować tego obrazu.',
    'This image cannot be copied.',
  ),
};

void _reportCopyResult(
  BuildContext context,
  SiliqueImageCopyResult result,
  ValueChanged<SiliqueImageCopyResult>? onResult,
) {
  if (onResult != null) {
    onResult(result);
    return;
  }
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.showSnackBar(SnackBar(content: Text(_copyResultMessage(result))));
}

enum SiliqueImageMenuAction { copy }

/// Reusable image context menu (currently "Copy" / "Kopiuj").
///
/// Shows the menu at [position], copies the image as PNG via
/// [NativeImageClipboard.writeImage] when chosen, and reports the outcome
/// through [onResult] or a SnackBar. Returns `null` when dismissed or when the
/// platform has no image write support (Android), in which case no menu is
/// shown at all.
///
/// [canCopy] is re-checked after the user chooses "Copy" and before any bytes
/// are read. The owner uses it to revoke a copy whose note became private
/// (hidden lock) while the menu was open; when it returns false nothing is
/// read or written and the result is [SiliqueImageCopyResult.unsupported].
Future<SiliqueImageCopyResult?> showSiliqueImageMenu({
  required BuildContext context,
  required RelativeRect position,
  required Future<Uint8List> Function() readBytes,
  ValueChanged<SiliqueImageCopyResult>? onResult,
  bool Function()? canCopy,
}) async {
  if (!NativeImageClipboard.supportsImageWrite) return null;
  final messenger = onResult == null && context.mounted
      ? ScaffoldMessenger.maybeOf(context)
      : null;
  final action = await showSiliqueMenu<SiliqueImageMenuAction>(
    context: context,
    position: position,
    items: [
      SiliquePopupItem<SiliqueImageMenuAction>(
        value: SiliqueImageMenuAction.copy,
        icon: Icons.copy_outlined,
        child: LanguageBuilder(builder: (_) => Text(tr('Kopiuj', 'Copy'))),
      ),
    ],
  );
  if (action != SiliqueImageMenuAction.copy) return null;
  if (canCopy != null && !canCopy()) {
    const result = SiliqueImageCopyResult.unsupported;
    if (onResult != null) {
      onResult(result);
    } else {
      messenger?.showSnackBar(
        SnackBar(content: Text(_copyResultMessage(result))),
      );
    }
    return result;
  }
  final result = await _copyImageToClipboard(readBytes);
  if (onResult != null) {
    onResult(result);
  } else {
    messenger?.showSnackBar(
      SnackBar(content: Text(_copyResultMessage(result))),
    );
  }
  return result;
}

/// Entry point for a right-click on an image inside a note.
///
/// Resolves [destination] (attachment reference or base64 `data:` URI), maps
/// [globalPosition] to the overlay and delegates to [showSiliqueImageMenu].
/// The owning screen wires this to the editor's `onImageContextMenu`.
Future<SiliqueImageCopyResult?> showSiliqueImageMenuForDestination({
  required BuildContext context,
  required Notebook notebook,
  required String vaultId,
  required String destination,
  required String alt,
  required Offset globalPosition,
  ValueChanged<SiliqueImageCopyResult>? onResult,
  bool Function()? canCopy,
}) async {
  if (!NativeImageClipboard.supportsImageWrite) return null;
  final readBytes = siliqueImageBytesReader(
    destination: destination,
    notebook: notebook,
    vaultId: vaultId,
  );
  if (readBytes == null) {
    _reportCopyResult(context, SiliqueImageCopyResult.unsupported, onResult);
    return SiliqueImageCopyResult.unsupported;
  }
  final overlay = Overlay.of(context).context.findRenderObject();
  if (overlay is! RenderBox || !overlay.hasSize) return null;
  return showSiliqueImageMenu(
    context: context,
    position: RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
      Offset.zero & overlay.size,
    ),
    readBytes: readBytes,
    onResult: onResult,
    canCopy: canCopy,
  );
}

/// Opens the full-screen image viewer above the current route.
///
/// [closeWhen] is an optional owner signal (for example hidden-lock/leave
/// events); when it notifies, the viewer and any menu above it are dismissed
/// immediately. Sensitive viewers use no reverse transition so hidden content
/// never lingers while the route closes.
Future<void> showSiliqueImageViewer(
  BuildContext context, {
  required SiliqueImageViewerSource source,
  Listenable? closeWhen,
}) {
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      settings: const RouteSettings(name: 'silique-image-viewer'),
      opaque: true,
      transitionDuration: const Duration(milliseconds: 160),
      reverseTransitionDuration: source.sensitive
          ? Duration.zero
          : const Duration(milliseconds: 120),
      pageBuilder: (context, animation, secondaryAnimation) =>
          SiliqueImageViewer(source: source, closeWhen: closeWhen),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

/// Full-screen image preview: tap outside closes, tap on the image keeps it
/// open, Escape/back closes, right-click on the image offers "Copy".
class SiliqueImageViewer extends StatefulWidget {
  const SiliqueImageViewer({super.key, required this.source, this.closeWhen});

  final SiliqueImageViewerSource source;
  final Listenable? closeWhen;

  @override
  State<SiliqueImageViewer> createState() => _SiliqueImageViewerState();
}

class _SiliqueImageViewerState extends State<SiliqueImageViewer>
    with WidgetsBindingObserver {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageInfo? _info;
  Object? _error;
  String? _message;
  Timer? _messageTimer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.closeWhen?.addListener(_close);
    // Resolve after the first frame so synchronous cache hits never call
    // setState while the route is still mounting.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closing) _resolveImage();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.source.sensitive && state != AppLifecycleState.resumed) {
      _close();
    }
  }

  @override
  void didUpdateWidget(covariant SiliqueImageViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.closeWhen != widget.closeWhen) {
      oldWidget.closeWhen?.removeListener(_close);
      widget.closeWhen?.addListener(_close);
    }
    if (oldWidget.source.image != widget.source.image) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_closing) _resolveImage();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.closeWhen?.removeListener(_close);
    _messageTimer?.cancel();
    _messageTimer = null;
    _detach();
    _info?.dispose();
    _info = null;
    super.dispose();
  }

  void _detach() {
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  void _resolveImage() {
    if (_closing) return;
    _detach();
    _info?.dispose();
    _info = null;
    _error = null;
    final image = widget.source.image;
    final stream = image.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (imageInfo, synchronousCall) {
        if (!mounted) {
          imageInfo.dispose();
          return;
        }
        final next = imageInfo.clone();
        setState(() {
          _error = null;
          _info?.dispose();
          _info = next;
        });
      },
      onError: (Object error, StackTrace? stackTrace) {
        if (!mounted) return;
        setState(() {
          _error = error;
          _info?.dispose();
          _info = null;
        });
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  String get _semanticLabel {
    final alt = widget.source.semanticLabel?.trim() ?? '';
    return alt.isEmpty ? tr('Obraz', 'Image') : alt;
  }

  void _close() {
    if (_closing || !mounted) return;
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (route == null || !route.isActive) return;
    _closing = true;
    // A context menu may sit above the viewer. Pop everything up to and
    // including the viewer so hidden content cannot survive behind a menu.
    navigator.popUntil((candidate) => candidate == route);
    if (navigator.canPop()) navigator.pop();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _close();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _openMenu(Offset globalPosition) async {
    if (!NativeImageClipboard.supportsImageWrite) return;
    final overlay = Overlay.of(context).context.findRenderObject();
    if (overlay is! RenderBox || !overlay.hasSize) return;
    await showSiliqueImageMenu(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      readBytes: widget.source.readBytes,
      onResult: _showCopyResult,
    );
  }

  void _showCopyResult(SiliqueImageCopyResult result) {
    if (!mounted) return;
    _messageTimer?.cancel();
    setState(() => _message = _copyResultMessage(result));
    _messageTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _message = null);
    });
  }

  Widget _content() {
    if (_error != null) {
      final message = tr(
        'Nie udało się wczytać obrazu.',
        'Could not load the image.',
      );
      return Center(
        child: Semantics(
          key: const Key('image-viewer-error'),
          container: true,
          label: message,
          child: ExcludeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white54,
                  size: 48,
                ),
                const SizedBox(height: 12),
                Text(
                  message,
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final info = _info;
    if (info == null) {
      return Center(
        child: CircularProgressIndicator(
          key: const Key('image-viewer-loading'),
          color: accent,
          semanticsLabel: tr('Ładowanie obrazu…', 'Loading image…'),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final intrinsic = Size(
          info.image.width.toDouble(),
          info.image.height.toDouble(),
        );
        final fitted = applyBoxFit(
          BoxFit.contain,
          intrinsic,
          constraints.biggest,
        );
        final size = fitted.destination;
        return Center(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: GestureDetector(
              key: const Key('image-viewer-image'),
              behavior: HitTestBehavior.opaque,
              // Consume primary taps on the image so only the background
              // closes the viewer; the secondary tap opens the copy menu.
              onTap: () {},
              onSecondaryTapDown: (details) =>
                  _openMenu(details.globalPosition),
              child: Semantics(
                image: true,
                label: _semanticLabel,
                child: RawImage(
                  image: info.image,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _messageBubble() {
    final message = _message;
    if (message == null) return const SizedBox.shrink();
    return Positioned(
      left: 24,
      right: 24,
      bottom: 24,
      child: SafeArea(
        top: false,
        child: AbsorbPointer(
          child: Center(
            child: Material(
              color: snackbarBg,
              shape: menuShape,
              elevation: 6,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Text(
                  message,
                  key: const Key('image-viewer-message'),
                  style: const TextStyle(color: textStrong, fontSize: 13),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: tr('Podgląd obrazu', 'Image preview'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _close,
          child: Material(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _content(),
                Positioned(
                  top: 0,
                  right: 0,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: IconButton(
                        key: const Key('image-viewer-close'),
                        tooltip: tr('Zamknij', 'Close'),
                        onPressed: _close,
                        icon: const Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                    ),
                  ),
                ),
                _messageBubble(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
