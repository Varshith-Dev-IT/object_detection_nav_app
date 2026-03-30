import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import '../models/detection_result.dart';

/// Wraps a TFLite object detection model.
///
/// Default: EfficientDet Lite0 (COCO 80 classes, input 320×320)
///   Input  : [1, inputSize, inputSize, 3]  uint8
///   Output 0: detection_boxes   [1, maxDetections, 4]  float32  (ymin,xmin,ymax,xmax) normalised
///   Output 1: detection_classes [1, maxDetections]     float32
///   Output 2: detection_scores  [1, maxDetections]     float32  0.0–1.0
///   Output 3: num_detections    [1]                    float32
///
/// To switch models (e.g. Open Images SSD for door detection):
///   1. Replace assets/models/efficientdet_lite0.tflite with the new model file
///   2. Replace assets/labels/coco_labels.txt with the new label file
///   3. Change inputSize below if the new model uses a different resolution
///   4. Change maxDetections if the new model outputs a different count
class DetectorService {
  static const String _modelAsset = 'assets/models/efficientdet_lite0.tflite';
  static const String _labelsAsset = 'assets/labels/coco_labels.txt';

  Interpreter? _interpreter;
  List<String> _labels = [];
  bool _isInitialized = false;

  bool get isInitialized => _isInitialized;

  double confidenceThreshold = 0.35;

  // Resolved at init time from the model's tensor metadata
  int _inputSize = 320;
  int _maxDetections = 25;

  Future<void> initialize() async {
    final interpreterOptions = InterpreterOptions()..threads = 4;
    _interpreter = await Interpreter.fromAsset(
      _modelAsset,
      options: interpreterOptions,
    );
    _interpreter!.allocateTensors();

    // Auto-detect input size from the model's input tensor shape: [1, H, W, 3]
    final inputShape = _interpreter!.getInputTensor(0).shape;
    if (inputShape.length == 4) {
      _inputSize = inputShape[1]; // height == width for square models
    }

    // Auto-detect max detections from the scores output tensor shape: [1, N]
    final scoresShape = _interpreter!.getOutputTensor(2).shape;
    if (scoresShape.length == 2) {
      _maxDetections = scoresShape[1];
    }

    final raw = await rootBundle.loadString(_labelsAsset);
    _labels = raw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    _isInitialized = true;
  }

  List<DetectionResult> detect(img.Image image) {
    if (!_isInitialized || _interpreter == null) return [];

    final resized =
        img.copyResize(image, width: _inputSize, height: _inputSize);

    final input = [
      List.generate(
        _inputSize,
        (h) => List.generate(_inputSize, (w) {
          final p = resized.getPixel(w, h);
          return [p.r.toInt(), p.g.toInt(), p.b.toInt()];
        }),
      )
    ];

    final outputBoxes = List.generate(
        1, (_) => List.generate(_maxDetections, (_) => List.filled(4, 0.0)));
    final outputClasses =
        List.generate(1, (_) => List.filled(_maxDetections, 0.0));
    final outputScores =
        List.generate(1, (_) => List.filled(_maxDetections, 0.0));
    final numDetections = List.filled(1, 0.0);

    final outputs = <int, Object>{
      0: outputBoxes,
      1: outputClasses,
      2: outputScores,
      3: numDetections,
    };

    _interpreter!.runForMultipleInputs([input], outputs);

    final count = numDetections[0].toInt().clamp(0, _maxDetections);
    final results = <DetectionResult>[];

    for (int i = 0; i < count; i++) {
      final score = (outputScores[0] as List)[i] as double;
      if (score < confidenceThreshold) continue;

      final classIdx = ((outputClasses[0] as List)[i] as double).toInt();
      final label = (classIdx >= 0 && classIdx < _labels.length)
          ? _labels[classIdx]
          : 'Unknown';

      // Skip gap-placeholder labels from the Open Images / COCO labelmap
      if (label == '???') continue;

      final box = (outputBoxes[0] as List)[i] as List;
      final ymin = (box[0] as double).clamp(0.0, 1.0);
      final xmin = (box[1] as double).clamp(0.0, 1.0);
      final ymax = (box[2] as double).clamp(0.0, 1.0);
      final xmax = (box[3] as double).clamp(0.0, 1.0);

      results.add(DetectionResult(
        label: label,
        confidence: score,
        boundingBox: Rect.fromLTRB(xmin, ymin, xmax, ymax),
      ));
    }

    return results;
  }

  void dispose() {
    _interpreter?.close();
    _interpreter = null;
    _isInitialized = false;
  }
}
