import 'package:flutter/material.dart';
import '../models/detection_result.dart';

/// Paints detection bounding boxes and labels on top of the camera preview.
///
/// [detections]       : list of results from the detector
/// [previewSize]      : native camera frame size (width × height) AFTER rotation
/// [screenSize]       : size of the widget this painter is drawing into
class BoundingBoxPainter extends CustomPainter {
  final List<DetectionResult> detections;
  final Size previewSize;
  final Size screenSize;

  BoundingBoxPainter({
    required this.detections,
    required this.previewSize,
    required this.screenSize,
  });

  // Colour palette — cycles through detections
  static const List<Color> _palette = [
    Color(0xFFFF6B6B),
    Color(0xFF4ECDC4),
    Color(0xFF45B7D1),
    Color(0xFF96CEB4),
    Color(0xFFFFEAA7),
    Color(0xFFDDA0DD),
    Color(0xFF98D8C8),
    Color(0xFFFFB347),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (detections.isEmpty) return;

    // Scale factor: map normalised [0-1] coords → screen pixels.
    // We cover the entire widget (BoxFit.cover behaviour).
    final double scaleX;
    final double scaleY;

    final double previewAspect = previewSize.width / previewSize.height;
    final double screenAspect = size.width / size.height;

    if (previewAspect > screenAspect) {
      // Preview is wider → letterbox on sides; height fills screen
      scaleY = size.height;
      scaleX = size.height * previewAspect;
    } else {
      // Preview is taller → letterbox on top/bottom; width fills screen
      scaleX = size.width;
      scaleY = size.width / previewAspect;
    }

    final double offsetX = (size.width - scaleX) / 2;
    final double offsetY = (size.height - scaleY) / 2;

    for (int i = 0; i < detections.length; i++) {
      final det = detections[i];
      final color = _palette[i % _palette.length];

      // Convert normalised coords to screen coords
      final left = det.boundingBox.left * scaleX + offsetX;
      final top = det.boundingBox.top * scaleY + offsetY;
      final right = det.boundingBox.right * scaleX + offsetX;
      final bottom = det.boundingBox.bottom * scaleY + offsetY;

      final rect = Rect.fromLTRB(left, top, right, bottom);

      // ── Draw box ──────────────────────────────────────────────────────────
      final boxPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawRect(rect, boxPaint);

      // ── Draw label background ─────────────────────────────────────────────
      final label =
          '${det.label}  ${(det.confidence * 100).toStringAsFixed(0)}%';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final labelRect = Rect.fromLTWH(
        left,
        top - tp.height - 4,
        tp.width + 8,
        tp.height + 4,
      );
      canvas.drawRect(labelRect, Paint()..color = color);

      // ── Draw label text ───────────────────────────────────────────────────
      tp.paint(canvas, Offset(left + 4, top - tp.height - 2));
    }
  }

  @override
  bool shouldRepaint(BoundingBoxPainter oldDelegate) =>
      oldDelegate.detections != detections;
}
