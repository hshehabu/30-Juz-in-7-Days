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

  /// Switches to [mode], cross-fading from the current look.
  Future<void> set(AppThemeMode mode) async {
    if (mode == state) return;
    await ThemeFade.capture();
    state = mode;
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

/// Wraps the app so a theme change cross-fades instead of flashing: the old
/// look is captured and fades out over the new one.
class ThemeFade extends StatefulWidget {
  const ThemeFade({super.key, required this.child});

  final Widget child;

  static _ThemeFadeState? _current;

  /// Captures the screen as it is now, to fade from on the next change.
  static Future<void> capture() async => _current?._capture();

  @override
  State<ThemeFade> createState() => _ThemeFadeState();
}

class _ThemeFadeState extends State<ThemeFade>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  ui.Image? _shot;

  @override
  void initState() {
    super.initState();
    ThemeFade._current = this;
  }

  @override
  void dispose() {
    if (ThemeFade._current == this) ThemeFade._current = null;
    _fade.dispose();
    _shot?.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !mounted) return;
    try {
      final image = await box.toImage(
        pixelRatio: View.of(context).devicePixelRatio,
      );
      if (!mounted) return image.dispose();
      _shot?.dispose();
      setState(() => _shot = image);
      _fade.forward(from: 0).whenComplete(() {
        if (!mounted) return;
        setState(() {
          _shot?.dispose();
          _shot = null;
        });
      });
    } catch (_) {
      // No capture: the change simply happens at once.
    }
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
              child: FadeTransition(
                opacity: ReverseAnimation(
                  CurvedAnimation(parent: _fade, curve: Curves.easeInOut),
                ),
                child: RawImage(image: shot, fit: BoxFit.fill),
              ),
            ),
        ],
      ),
    );
  }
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
