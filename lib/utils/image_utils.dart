import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;

/// Converts a [CameraImage] to an [img.Image].
/// Handles YUV420 (Android) and BGRA8888 (iOS) formats.
/// Returns null if the format is unsupported.
img.Image? convertCameraImage(CameraImage cameraImage) {
  switch (cameraImage.format.group) {
    case ImageFormatGroup.yuv420:
      return _convertYUV420(cameraImage);
    case ImageFormatGroup.bgra8888:
      return _convertBGRA8888(cameraImage);
    default:
      return null;
  }
}

img.Image _convertBGRA8888(CameraImage image) {
  return img.Image.fromBytes(
    width: image.width,
    height: image.height,
    bytes: image.planes[0].bytes.buffer,
    order: img.ChannelOrder.bgra,
  );
}

img.Image _convertYUV420(CameraImage image) {
  final int width = image.width;
  final int height = image.height;

  final yPlane = image.planes[0];
  final uPlane = image.planes[1];
  final vPlane = image.planes[2];

  final yBytes = yPlane.bytes;
  final uBytes = uPlane.bytes;
  final vBytes = vPlane.bytes;

  final int yRowStride = yPlane.bytesPerRow;
  final int uvRowStride = uPlane.bytesPerRow;
  final int uvPixelStride = uPlane.bytesPerPixel ?? 1;

  // Build a flat RGB byte array
  final rgbBytes = Uint8List(width * height * 3);
  int outIdx = 0;

  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final int yIdx = y * yRowStride + x;
      final int uvIdx = (y ~/ 2) * uvRowStride + (x ~/ 2) * uvPixelStride;

      final int yVal = yBytes[yIdx];
      final int uVal = uBytes[uvIdx] - 128;
      final int vVal = vBytes[uvIdx] - 128;

      rgbBytes[outIdx++] = (yVal + 1.370705 * vVal).round().clamp(0, 255);
      rgbBytes[outIdx++] =
          (yVal - 0.698001 * vVal - 0.337633 * uVal).round().clamp(0, 255);
      rgbBytes[outIdx++] = (yVal + 1.732446 * uVal).round().clamp(0, 255);
    }
  }

  return img.Image.fromBytes(
    width: width,
    height: height,
    bytes: rgbBytes.buffer,
    order: img.ChannelOrder.rgb,
    numChannels: 3,
  );
}

/// Rotates [image] by [sensorOrientation] degrees to correct camera sensor tilt.
img.Image rotateCameraImage(img.Image image, int sensorOrientation) {
  switch (sensorOrientation) {
    case 90:
      return img.copyRotate(image, angle: 90);
    case 180:
      return img.copyRotate(image, angle: 180);
    case 270:
      return img.copyRotate(image, angle: 270);
    default:
      return image;
  }
}
