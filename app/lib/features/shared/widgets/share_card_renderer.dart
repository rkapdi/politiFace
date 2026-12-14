import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart' show XFile;

/// Captures a [RenderRepaintBoundary] mounted off-screen (via OverlayPortal
/// from a result screen) into a 1080x1920 PNG and writes it to a
/// shareable temp file.
///
/// The share cards use the typefaces bundled with the app, so there is no
/// font to wait for before capturing.
///
/// All failure modes (capture failure, file-system errors) surface as
/// thrown exceptions; the caller is responsible for the user-facing
/// fallback (a snack bar, or copying the result as text). See
/// `endless_result_screen` for the catch-and-fallback path.
class ShareCardRenderer {
  ShareCardRenderer({
    required this.boundaryKey,
    required this.dateLabel,
  });

  final GlobalKey boundaryKey;

  /// "2026-05-26": used for the output filename so iMessage shows a clean
  /// attachment label.
  final String dateLabel;

  /// 3.0 = iPhone @3x Retina. 360pt-wide widget -> 1080 physical px wide.
  static const double pixelRatio = 3;

  /// Min byte floor that catches the "toImage returned an empty image"
  /// failure mode silently. A blank 1080x1920 canvas encodes to about
  /// 12KB; the sparsest real card (an Endless run with a one-digit streak)
  /// to about 60KB, and a mock result card to about 150KB.
  static const int minimumValidBytes = 50 * 1024;

  Future<XFile> render() async {
    final context = boundaryKey.currentContext;
    if (context == null || !context.mounted) {
      throw StateError(
        'ShareCardRenderer.render() called before the share-card '
        'RepaintBoundary mounted; did the OverlayPortal open?',
      );
    }
    final boundary =
        context.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      throw StateError(
        'ShareCardRenderer.render() found no RenderRepaintBoundary at the '
        'boundary key; check the widget tree.',
      );
    }

    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) {
      throw StateError('toByteData returned null: PNG encode failed.');
    }
    final bytes = byteData.buffer.asUint8List();
    if (bytes.length < minimumValidBytes) {
      throw StateError(
        'Rendered PNG is suspiciously small (${bytes.length} bytes); '
        'the off-screen capture likely produced a near-empty image.',
      );
    }

    final dir = await getTemporaryDirectory();
    final filename = 'politiface-daily-$dateLabel.png';
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);

    return XFile(
      file.path,
      mimeType: 'image/png',
      name: filename,
    );
  }
}
