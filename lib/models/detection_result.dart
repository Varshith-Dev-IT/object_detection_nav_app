import 'dart:ui';

class DetectionResult {
  final String label;
  final double confidence;

  /// Normalized bounding box [left, top, right, bottom] in range 0.0–1.0.
  /// Coordinates are relative to the image width/height.
  final Rect boundingBox;

  const DetectionResult({
    required this.label,
    required this.confidence,
    required this.boundingBox,
  });

  @override
  String toString() =>
      'DetectionResult(label: $label, confidence: ${(confidence * 100).toStringAsFixed(1)}%, box: $boundingBox)';
}
