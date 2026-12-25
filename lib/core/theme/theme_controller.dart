import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/challenge/presentation/notifiers/challenge_providers.dart';

/// Light, dark, or following the phone.
enum AppThemeMode { system, light, dark }

class ThemeModeNotifier extends StateNotifier<AppThemeMode> {
  ThemeModeNotifier(this._save, AppThemeMode initial) : super(initial);

  final Future<bool> Function(String) _save;

  /// Switches to [mode]. When that changes the look, the new one floods in
  /// like a wave [from] where it was tapped.
  Future<void> set(AppThemeMode mode, {Offset? from}) async {
    if (mode == state) return;
    final phone = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (isDarkFor(mode, phone) == isDarkFor(state, phone)) {
      state = mode;
    } else {
      await ThemeWave.over(() => state = mode, from: from);
    }
    await _save(mode.name);
  }
}

final themeModeProvider =
    StateNotifierProvider<ThemeModeNotifier, AppThemeMode>((ref) {
      final storage = ref.watch(storageServiceProvider);
      final saved = AppThemeMode.values.firstWhere(
        (m) => m.name == storage.themeMode,
        orElse: () => AppThemeMode.system,
      );
      return ThemeModeNotifier(storage.setThemeMode, saved);
    });

/// Whether [mode] shows dark, given the phone's own setting.
bool isDarkFor(AppThemeMode mode, Brightness platform) => switch (mode) {
  AppThemeMode.dark => true,
  AppThemeMode.light => false,
  AppThemeMode.system => platform == Brightness.dark,
};

/// Wraps the app so a theme change floods in like a wave: the new look runs
/// over the old one from where it was tapped until it covers the screen.
class ThemeWave extends StatefulWidget {
  const ThemeWave({super.key, required this.child});

  final Widget child;

  static _ThemeWaveState? _current;

  /// Makes [change], which switches the look, with the wave coming [from] a
  /// point of the screen (the middle of its lower edge when not given).
  static Future<void> over(VoidCallback change, {Offset? from}) async {
    final wave = _current;
    if (wave == null) return change();
    await wave._run(change, from);
  }

  @override
  State<ThemeWave> createState() => _ThemeWaveState();
}

class _ThemeWaveState extends State<ThemeWave>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );
  ui.Image? _shot;
  Offset _from = Offset.zero;

  @override
  void initState() {
    super.initState();
    ThemeWave._current = this;
    _wave.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      setState(() {
        _shot?.dispose();
        _shot = null;
      });
    });
  }

  @override
  void dispose() {
    if (ThemeWave._current == this) ThemeWave._current = null;
    _wave.dispose();
    _shot?.dispose();
    super.dispose();
  }

  Future<void> _run(VoidCallback change, Offset? from) async {
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary ||
        MediaQuery.maybeDisableAnimationsOf(context) == true) {
      return change();
    }
    final ui.Image image;
    try {
      image = await box.toImage(pixelRatio: View.of(context).devicePixelRatio);
    } catch (_) {
      // No picture: the change simply happens at once.
      return change();
    }
    if (!mounted) {
      image.dispose();
      return change();
    }
    _wave.value = 0;
    setState(() {
      _shot?.dispose();
      _shot = image;
      _from = from ?? Offset(box.size.width / 2, box.size.height);
    });
    change();
    // The whole app is built anew under the old picture; the wave sets off
    // only then, so that it runs smoothly.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _shot != image) return;
    _wave.forward();
  }

  @override
  Widget build(BuildContext context) {
    final shot = _shot;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(key: _boundary, child: widget.child),
          if (shot != null)
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(painter: _WavePainter(shot, _from, _wave)),
              ),
            ),
        ],
      ),
    );
  }
}

/// The old look, washed away by a wave spreading [from] a point.
class _WavePainter extends CustomPainter {
  _WavePainter(this.shot, this.from, this.wave) : super(repaint: wave);

  final ui.Image shot;
  final Offset from;
  final Animation<double> wave;

  @override
  void paint(Canvas canvas, Size size) {
    final t = wave.value;
    final all = Offset.zero & size;
    final far = [
      all.topLeft,
      all.topRight,
      all.bottomLeft,
      all.bottomRight,
    ].map((corner) => (corner - from).distance).reduce(math.max);
    final reach = Curves.easeInOutSine.transform(t) * far * 1.1;
    // How high the edge swells: always low for its size, so it stays round.
    final swell = math.min(far * 0.03, reach * 0.06);

    final washed = _edge(reach, swell, t);
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(all)
          ..addPath(washed, Offset.zero),
      )
      ..drawImageRect(
        shot,
        Offset.zero & Size(shot.width.toDouble(), shot.height.toDouble()),
        all,
        Paint(),
      )
      ..restore();
    if (t <= 0 || t >= 1) return;
    // The foam: soft lines along the edge, thinning out behind it.
    final fade = math.sin(math.pi * t);
    for (final (back, width, opacity) in [
      (0.0, 5.0, 0.30),
      (9.0, 13.0, 0.14),
      (24.0, 20.0, 0.07),
    ]) {
      if (reach <= back) continue;
      canvas.drawPath(
        _edge(reach - back, swell, t),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = const Color(0xFF7FB89C).withValues(alpha: opacity * fade),
      );
    }
  }

  /// A circle of [radius] whose edge rises and falls, moving with [t].
  Path _edge(double radius, double swell, double t) {
    final path = Path();
    const steps = 120;
    for (var i = 0; i < steps; i++) {
      final angle = 2 * math.pi * i / steps;
      final r = math.max(
        0.0,
        radius +
            swell *
                (0.7 * math.sin(angle * 5 + t * 5) +
                    0.3 * math.sin(angle * 9 - t * 7)),
      );
      final at = from + Offset.fromDirection(angle, r);
      i == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.shot != shot || old.from != from;
}

/// Marks every widget under [root] to rebuild, so colors read from the
/// palette pick up a theme change even in widgets that would otherwise be
/// reused as they are.
void rebuildAll(Element root) {
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  root.visitChildren(mark);
}
