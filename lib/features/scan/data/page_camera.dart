import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// What the live camera shows, and how to draw it upright.
class CameraPicture {
  const CameraPicture({
    required this.texture,
    required this.aspect,
    required this.turns,
    required this.hasLight,
    this.hasFrames = false,
  });

  final int texture;

  /// The texture's width over its height, before [turns].
  final double aspect;

  /// Clockwise quarter turns that make it upright.
  final int turns;
  final bool hasLight;

  /// Small live pictures can be had, to find the page while the reader aims.
  final bool hasFrames;

  /// Width over height as seen on the screen.
  double get uprightAspect => turns.isOdd ? 1 / aspect : aspect;

  CameraPicture turned(int turns) =>
      CameraPicture(texture: texture, aspect: aspect, turns: turns, hasLight: hasLight, hasFrames: hasFrames);
}

enum CameraRefusal {
  /// Refused, but may be asked again.
  denied,

  /// Only the phone's settings can allow it now.
  blocked,
}

class CameraRefused implements Exception {
  const CameraRefused(this.refusal);

  final CameraRefusal refusal;
}

/// The app's own camera, for scanning a page in one tap: a small piece of
/// Android code, PageCamera.kt. One screen uses it at a time.
class PageCamera {
  static const _channel = MethodChannel('khatmah/page_camera');

  /// Elsewhere the phone's own camera app is used.
  bool get isSupported => Platform.isAndroid;

  /// The phone was turned: the picture's new quarter turns.
  void Function(int turns)? onTurned;

  /// Another app took the camera.
  VoidCallback? onLost;

  /// Throws [CameraRefused] when the reader does not allow the camera; only
  /// asks them if [ask] is set. Any other error means it cannot be used.
  Future<CameraPicture> open({required bool ask}) async {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'turns':
          onTurned?.call(call.arguments as int);
        case 'lost':
          onLost?.call();
      }
    });
    try {
      final about = (await _channel.invokeMapMethod<String, Object?>('open', ask))!;
      return CameraPicture(
        texture: about['texture']! as int,
        aspect: about['aspect']! as double,
        turns: about['turns']! as int,
        hasLight: about['light']! as bool,
        hasFrames: about['frames'] as bool? ?? false,
      );
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'denied' => const CameraRefused(CameraRefusal.denied),
        'blocked' => const CameraRefused(CameraRefusal.blocked),
        _ => e,
      };
    }
  }

  /// The photo, in the app's temporary folder. The picture then stands still
  /// until [resume].
  Future<File> take() async => File((await _channel.invokeMethod<String>('take'))!);

  /// What the camera sees now, small and upright as on the screen: RGBA pixels, width and height.
  Future<(Uint8List, int, int)> frame() async {
    final about = (await _channel.invokeMapMethod<String, Object?>('frame'))!;
    return (about['pixels']! as Uint8List, about['width']! as int, about['height']! as int);
  }

  Future<void> resume() => _channel.invokeMethod('resume');

  Future<void> light({required bool on}) => _channel.invokeMethod('light', on);

  Future<void> close() => _channel.invokeMethod('close');

  /// This app's page in the phone's settings, where the camera can be allowed.
  Future<void> openSettings() => _channel.invokeMethod('settings');
}
