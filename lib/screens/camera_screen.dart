import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import '../models/detection_result.dart';
import '../painters/bounding_box_painter.dart';
import '../services/detector_service.dart';
import '../utils/image_utils.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  // ── State ──────────────────────────────────────────────────────────────────
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _cameraIndex = 0; // 0 = back, 1 = front

  final DetectorService _detector = DetectorService();
  List<DetectionResult> _detections = [];

  bool _isDetecting = false;
  bool _isLoading = true;
  String? _errorMessage;

  // FPS counter
  int _frameCount = 0;
  double _fps = 0;
  DateTime _lastFpsUpdate = DateTime.now();

  // Confidence threshold slider
  double _threshold = 0.35;

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    _detector.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;

    if (state == AppLifecycleState.inactive) {
      ctrl.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _initCamera(_cameras[_cameraIndex]);
    }
  }

  // ── Init ───────────────────────────────────────────────────────────────────

  Future<void> _initAll() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) throw Exception('No cameras found on this device.');
      await _detector.initialize();
      await _initCamera(_cameras[_cameraIndex]);
    } catch (e) {
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _initCamera(CameraDescription description) async {
    final previous = _controller;
    if (previous != null) {
      await previous.stopImageStream().catchError((_) {});
      await previous.dispose();
    }

    final ctrl = CameraController(
      description,
      ResolutionPreset.medium, // 720p – good balance of speed and quality
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );

    _controller = ctrl;

    try {
      await ctrl.initialize();
      await ctrl.startImageStream(_onFrame);
      setState(() => _isLoading = false);
    } catch (e) {
      setState(() {
        _errorMessage = 'Camera init failed: $e';
        _isLoading = false;
      });
    }
  }

  // ── Frame processing ───────────────────────────────────────────────────────

  void _onFrame(CameraImage frame) {
    if (_isDetecting) return;
    _isDetecting = true;

    // Run conversion + inference asynchronously so the stream isn't blocked.
    Future(() => _processFrame(frame)).then((results) {
      if (!mounted) return;
      setState(() => _detections = results);

      // Update FPS counter
      _frameCount++;
      final now = DateTime.now();
      final elapsed = now.difference(_lastFpsUpdate).inMilliseconds;
      if (elapsed >= 1000) {
        _fps = _frameCount * 1000 / elapsed;
        _frameCount = 0;
        _lastFpsUpdate = now;
      }
    }).whenComplete(() => _isDetecting = false);
  }

  List<DetectionResult> _processFrame(CameraImage frame) {
    img.Image? image = convertCameraImage(frame);
    if (image == null) return [];

    // Correct camera sensor rotation so the model sees an upright image
    final sensorOrientation =
        _cameras[_cameraIndex].sensorOrientation;
    image = rotateCameraImage(image, sensorOrientation);

    // Mirror front-camera horizontally so left/right match what the user sees
    if (_cameras[_cameraIndex].lensDirection == CameraLensDirection.front) {
      image = img.flipHorizontal(image);
    }

    _detector.confidenceThreshold = _threshold;
    return _detector.detect(image);
  }

  // ── Camera flip ────────────────────────────────────────────────────────────

  Future<void> _flipCamera() async {
    if (_cameras.length < 2) return;
    setState(() => _isLoading = true);
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    await _initCamera(_cameras[_cameraIndex]);
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Colors.white),
            SizedBox(height: 16),
            Text('Loading model…',
                style: TextStyle(color: Colors.white70, fontSize: 14)),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.redAccent, size: 48),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _errorMessage = null;
                    _isLoading = true;
                  });
                  _initAll();
                },
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) {
      return const SizedBox.shrink();
    }

    // Native frame size after rotation
    final sensorOrientation = _cameras[_cameraIndex].sensorOrientation;
    final isRotated = sensorOrientation == 90 || sensorOrientation == 270;
    final previewSize = isRotated
        ? Size(ctrl.value.previewSize!.height, ctrl.value.previewSize!.width)
        : ctrl.value.previewSize!;

    return Stack(
      fit: StackFit.expand,
      children: [
        // ── Camera preview ───────────────────────────────────────────────────
        FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: previewSize.width,
            height: previewSize.height,
            child: CameraPreview(ctrl),
          ),
        ),

        // ── Detection overlay ────────────────────────────────────────────────
        LayoutBuilder(builder: (context, constraints) {
          return CustomPaint(
            painter: BoundingBoxPainter(
              detections: _detections,
              previewSize: previewSize,
              screenSize:
                  Size(constraints.maxWidth, constraints.maxHeight),
            ),
          );
        }),

        // ── Top bar ──────────────────────────────────────────────────────────
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: _buildTopBar(),
        ),

        // ── Bottom bar ───────────────────────────────────────────────────────
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: _buildBottomBar(),
        ),
      ],
    );
  }

  Widget _buildTopBar() {
    return Container(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 8,
        left: 16,
        right: 16,
        bottom: 8,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // FPS badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white24),
            ),
            child: Text(
              '${_fps.toStringAsFixed(1)} fps',
              style: const TextStyle(
                  color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),

          // Detection count badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white24),
            ),
            child: Text(
              '${_detections.length} object${_detections.length == 1 ? '' : 's'}',
              style: const TextStyle(
                  color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),

          // Flip camera button
          IconButton(
            onPressed: _cameras.length > 1 ? _flipCamera : null,
            icon: const Icon(Icons.flip_camera_ios, color: Colors.white, size: 28),
            tooltip: 'Flip camera',
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).padding.bottom + 12,
        left: 16,
        right: 16,
        top: 12,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Text(
                'Confidence',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
              Expanded(
                child: Slider(
                  value: _threshold,
                  min: 0.1,
                  max: 0.95,
                  divisions: 17,
                  activeColor: const Color(0xFF4ECDC4),
                  inactiveColor: Colors.white24,
                  onChanged: (v) => setState(() => _threshold = v),
                ),
              ),
              SizedBox(
                width: 38,
                child: Text(
                  '${(_threshold * 100).round()}%',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
          // Live detection list
          if (_detections.isNotEmpty)
            SizedBox(
              height: 28,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _detections.length,
                separatorBuilder: (context, index) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final d = _detections[i];
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white30),
                    ),
                    child: Text(
                      '${d.label} ${(d.confidence * 100).round()}%',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w500),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
