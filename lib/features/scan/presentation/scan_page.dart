import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/khatmah_plan.dart';
import '../../../core/constants/quran_data.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/locale_keys.g.dart';
import '../../../core/services/haptics.dart';
import '../../../core/theme/app_colors.dart';
import '../../mushaf/data/mushaf.dart';
import '../../mushaf/presentation/page_scrubber.dart';
import '../data/page_camera.dart';
import '../data/scan_engine.dart';
import '../domain/scanned_page.dart';

/// The scanner, alive while the camera is open.
final pageScannerProvider = FutureProvider.autoDispose<PageScanner>((ref) async {
  final mushaf = await ref.watch(mushafProvider.future);
  final shapes = await rootBundle.load('assets/scan/letter_shapes.bin');
  final other = await rootBundle.load('assets/scan/other_layout.bin');
  final scanner = ScanEngine(
    mushaf: mushaf,
    shapes: Uint8List.sublistView(shapes),
    otherLayout: Uint8List.sublistView(other),
  );
  ref.onDispose(scanner.close);
  return scanner;
});

final pageCameraProvider = Provider<PageCamera>((ref) => PageCamera());

/// The camera on a paper mushaf: hold the page in view, and once it is known
/// for certain the mushaf opens there by itself. The button takes a sharp
/// photo, for a page the live picture is not clear enough for.
class ScanPage extends ConsumerStatefulWidget {
  const ScanPage({super.key, this.within});

  /// The pages being read: any other page found is asked about first.
  final PageRange? within;

  static bool get isSupported => debugSupported ?? (!kIsWeb && Platform.isAndroid);

  @visibleForTesting
  static bool? debugSupported;

  /// The page found, or null when the reader went back.
  static Future<int?> open(BuildContext context, {PageRange? within}) => Navigator.of(context).push<int>(
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, _, _) => ScanPage(within: within),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
    ),
  );

  @override
  ConsumerState<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends ConsumerState<ScanPage> {
  late final PageCamera _camera = ref.read(pageCameraProvider);
  late final AppLifecycleListener _lifecycle;
  CameraPicture? _picture;
  CameraRefusal? _refusal;
  bool _broken = false;
  bool _lit = false;
  bool _taking = false;
  bool _missed = false;
  bool _away = false;

  /// What the last look found, and the page being opened.
  Glimpse _seen = Glimpse.nothing;
  ScannedPage? _found;

  /// A page outside the portion the reader chose not to open: the live
  /// picture does not bring it up again.
  int? _passedOver;

  bool get _outside => switch ((_found, widget.within)) {
    (final found?, final within?) => found.page < within.start || found.page > within.end,
    _ => false,
  };

  /// Which opening is current: an answer to an earlier one is ignored.
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    // Gets ready while the reader aims.
    ref.listenManual(pageScannerProvider, (_, _) {});
    _camera
      ..onTurned = (turns) {
        if (mounted) setState(() => _picture = _picture?.turned(turns));
      }
      ..onLost = () {
        if (mounted && !_away) setState(() => (_picture = null, _broken = true));
      };
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _away = true;
        _turn++;
        if (mounted) setState(() => _picture = null);
        _quietly(_camera.close());
      },
      onResume: () {
        if (!_away) return;
        _away = false;
        _open(ask: false);
      },
    );
    _open(ask: true);
  }

  @override
  void dispose() {
    _turn++;
    _lifecycle.dispose();
    _camera
      ..onTurned = null
      ..onLost = null;
    _quietly(_camera.close());
    super.dispose();
  }

  static void _quietly(Future<void> call) => call.catchError((Object e) => debugPrint('scan: $e')).ignore();

  Future<void> _open({required bool ask}) async {
    final turn = ++_turn;
    try {
      final picture = await _camera.open(ask: ask);
      if (!mounted || turn != _turn) return;
      setState(() {
        _picture = picture;
        _refusal = null;
        _broken = false;
        _lit = false;
        _seen = Glimpse.nothing;
      });
      if (picture.hasFrames) unawaited(_watch(turn));
    } on CameraRefused catch (e) {
      if (!mounted || turn != _turn) return;
      // Coming back without asking says only "denied"; "blocked" still holds.
      setState(() => _refusal = !ask && _refusal != null ? _refusal : e.refusal);
    } catch (e) {
      if (!mounted || turn != _turn) return;
      debugPrint('scan: the camera did not open: $e');
      setState(() => _broken = true);
    }
  }

  /// Looks at what the camera sees, again and again, until a page is certain.
  Future<void> _watch(int turn) async {
    bool live() => mounted && turn == _turn && _found == null;
    while (live()) {
      final started = DateTime.now();
      if (!_taking) {
        try {
          final (pixels, width, height) = await _camera.frame();
          if (!live()) return;
          final seen = await (await ref.read(pageScannerProvider.future)).look(pixels, width, height);
          if (!live()) return;
          if (!_taking) {
            setState(() => _seen = seen);
            if (seen.page case final page? when page.page != _passedOver) return _goTo(page);
          }
        } catch (e) {
          debugPrint('scan: no look at the camera: $e');
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      final rest = const Duration(milliseconds: 250) - DateTime.now().difference(started);
      await Future<void>.delayed(rest > Duration.zero ? rest : Duration.zero);
    }
  }

  /// The page is certain: shown for a moment, then opened. One outside the
  /// portion waits for the reader to say so.
  Future<void> _goTo(ScannedPage page) async {
    if (_found != null) return;
    Haptics.tap().ignore();
    setState(() => (_found = page, _taking = false));
    if (_outside) {
      Haptics.twice().ignore();
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (mounted) Navigator.of(context).pop(page.page);
  }

  /// Leaves the page found, to look for another.
  void _again() {
    setState(() {
      _passedOver = _found?.page;
      _found = null;
      _seen = Glimpse.nothing;
      _missed = false;
    });
    _quietly(_camera.resume());
    if (_picture?.hasFrames ?? false) unawaited(_watch(++_turn));
  }

  Future<void> _take() async {
    if (_taking || _picture == null || _found != null) return;
    setState(() {
      _taking = true;
      _missed = false;
    });
    ScannedPage? page;
    try {
      final near = _seen.outline;
      final photo = await _camera.take();
      try {
        final (pixels, width, height) = await _pixelsOf(photo);
        final scanner = await ref.read(pageScannerProvider.future);
        page = await scanner.scan(pixels, width, height, near: near);
      } finally {
        // Never kept: only the page number is.
        photo.delete().ignore();
      }
    } catch (e) {
      debugPrint('scan: could not read the photo: $e');
    }
    if (!mounted) return;
    if (page != null) return _goTo(page);
    _quietly(_camera.resume());
    setState(() {
      _taking = false;
      _missed = true;
    });
  }

  /// Sharp enough for the letters of a page that fills only part of the photo.
  static const _shortSide = 2160;

  static Future<(Uint8List, int, int)> _pixelsOf(File photo) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(photo.path);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final scale = math.min(1.0, _shortSide / math.min(w, h));
        return ui.TargetImageSize(width: (w * scale).round(), height: (h * scale).round());
      },
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    try {
      final data = await image.toByteData();
      return (data!.buffer.asUint8List(), image.width, image.height);
    } finally {
      image.dispose();
    }
  }

  /// Where the frame goes, in shares of the picture: onto the page once seen.
  Rect? get _outline {
    if (_found case final page?) {
      final b = page.bounds;
      return Rect.fromLTWH(b.left, b.top, b.width, b.height).inflate(0.015);
    }
    final o = _seen.outline;
    return o == null ? null : Rect.fromLTWH(o.left, o.top, o.width, o.height);
  }

  String get _word {
    if (_found case final page?) {
      final surah = QuranData.surahAtTopOf(page.page).name(AppLanguage.isArabic(context));
      return '$surah · ${LocaleKeys.common.page_number.tr(args: ['${page.page}'])}';
    }
    if (_taking) return LocaleKeys.scan.reading.tr();
    if (_missed) return LocaleKeys.scan.missed.tr();
    final within = widget.within;
    return _passedOver != null && within != null
        ? LocaleKeys.scan.aim_pages.tr(args: ['${within.start}', '${within.end}'])
        : LocaleKeys.scan.aim.tr();
  }

  @override
  Widget build(BuildContext context) {
    final picture = _picture;
    final refusal = _refusal;
    final found = _found != null;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF0E1311),
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (picture != null)
              Center(
                child: AspectRatio(
                  aspectRatio: picture.uprightAspect,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RotatedBox(
                        quarterTurns: picture.turns,
                        child: Texture(textureId: picture.texture),
                      ),
                      LayoutBuilder(
                        builder: (context, box) => TweenAnimationBuilder<Rect?>(
                          tween: RectTween(end: _outline ?? _FramePainter.resting(box.biggest)),
                          duration: const Duration(milliseconds: 320),
                          curve: Curves.easeOutCubic,
                          builder: (context, area, _) => TweenAnimationBuilder<double>(
                            tween: Tween(end: found ? 1 : 0),
                            duration: const Duration(milliseconds: 360),
                            curve: Curves.easeInOutCubic,
                            builder: (context, t, _) => CustomPaint(
                              size: box.biggest,
                              painter: _FramePainter(area!, t, warn: _outside),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.topStart,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: _GlassButton(
                    key: const ValueKey('scan_close'),
                    icon: Icons.close_rounded,
                    label: MaterialLocalizations.of(context).closeButtonTooltip,
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ),
            ),
            if (refusal != null || _broken)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: _CameraNote(
                    text: _broken ? LocaleKeys.scan.no_camera.tr() : LocaleKeys.scan.allow.tr(),
                    action: _broken
                        ? null
                        : refusal == CameraRefusal.blocked
                        ? LocaleKeys.permissions.open_settings.tr()
                        : LocaleKeys.scan.allow_button.tr(),
                    onAction: () =>
                        refusal == CameraRefusal.blocked ? _quietly(_camera.openSettings()) : _open(ask: true),
                  ),
                ),
              ),
            if (_outside)
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  minimum: const EdgeInsets.all(14),
                  child: _OutsidePanel(
                    page: _found!.page,
                    within: widget.within!,
                    onAgain: _again,
                    onOpen: () => Navigator.of(context).pop(_found!.page),
                  ),
                ),
              )
            else if (picture != null)
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  minimum: const EdgeInsets.only(bottom: 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 240),
                          child: _Word(_word, found: found, key: ValueKey(_word)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const SizedBox(width: 48),
                          const SizedBox(width: 30),
                          _Shutter(busy: _taking || found, onTap: _take),
                          const SizedBox(width: 30),
                          if (picture.hasLight)
                            _GlassButton(
                              icon: _lit ? Icons.flashlight_on_rounded : Icons.flashlight_off_outlined,
                              label: LocaleKeys.scan.light.tr(),
                              onTap: () {
                                setState(() => _lit = !_lit);
                                _quietly(_camera.light(on: _lit));
                              },
                            )
                          else
                            const SizedBox(width: 48),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The page found is not in the portion: which pages are, and what to do.
class _OutsidePanel extends StatelessWidget {
  const _OutsidePanel({required this.page, required this.within, required this.onAgain, required this.onOpen});

  final int page;
  final PageRange within;
  final VoidCallback onAgain;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey('scan_outside'),
      constraints: const BoxConstraints(maxWidth: 460),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: AppColors.paper, borderRadius: BorderRadius.circular(AppColors.cardRadius)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 22, color: AppColors.terracotta),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  LocaleKeys.mushaf.outside_page.tr(args: ['$page']),
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 32),
            child: Text(
              LocaleKeys.mushaf.portion_pages.tr(args: ['${within.start}', '${within.end}']),
              style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('scan_open_outside'),
                  onPressed: onOpen,
                  child: Text(LocaleKeys.scan.open_page.tr()),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  key: const ValueKey('scan_again'),
                  onPressed: onAgain,
                  child: Text(LocaleKeys.scan.again.tr()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  const _GlassButton({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SoftGlass(
    radius: 24,
    opacity: 0.9,
    child: IconButton(
      tooltip: label,
      onPressed: onTap,
      icon: Icon(icon, size: 22, color: AppColors.signalBlack),
    ),
  );
}

/// One line of what to do, or the page found.
class _Word extends StatelessWidget {
  const _Word(this.text, {super.key, required this.found});

  final String text;
  final bool found;

  @override
  Widget build(BuildContext context) => SoftGlass(
    radius: 22,
    opacity: 0.92,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (found) ...[
            Icon(Icons.check_circle_rounded, size: 18, color: AppColors.dustyGreenDark),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: found ? AppColors.dustyGreenDark : AppColors.signalBlack,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Shutter extends StatelessWidget {
  const _Shutter({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: LocaleKeys.scan.button.tr(),
    child: GestureDetector(
      key: const ValueKey('scan_shutter'),
      onTap: busy ? null : onTap,
      child: AnimatedOpacity(
        opacity: busy ? 0.5 : 1,
        duration: const Duration(milliseconds: 180),
        child: Container(
          width: 70,
          height: 70,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
          ),
          child: const DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white),
          ),
        ),
      ),
    ),
  );
}

class _CameraNote extends StatelessWidget {
  const _CameraNote({required this.text, required this.action, required this.onAction});

  final String text;
  final String? action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.photo_camera_outlined, size: 34, color: Color(0xFFB9D4C6)),
      const SizedBox(height: 14),
      Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 15.5, height: 1.45),
      ),
      if (action != null) ...[const SizedBox(height: 18), ElevatedButton(onPressed: onAction, child: Text(action!))],
    ],
  );
}

/// Four soft corners around [area], a share of the picture. As [found] goes to
/// 1 they meet in one line around the page, and everything else dims.
class _FramePainter extends CustomPainter {
  const _FramePainter(this.area, this.found, {this.warn = false});

  final Rect area;
  final double found;

  /// The page found is not one of those being read.
  final bool warn;

  static const _green = Color(0xFF7FB89C);
  static const _amber = Color(0xFFE0A15E);

  /// Where to fit the page before any is seen: shaped like one, in the middle.
  static Rect resting(Size size) {
    if (size.isEmpty) return const Rect.fromLTWH(0.1, 0.05, 0.8, 0.9);
    const page = 1.45;
    final height = math.min(size.height * 0.88, size.width * 0.88 * page);
    return Rect.fromCenter(
      center: const Offset(0.5, 0.5),
      width: height / page / size.width,
      height: height / size.height,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final frame = Rect.fromLTRB(
      area.left * size.width,
      area.top * size.height,
      area.right * size.width,
      area.bottom * size.height,
    );
    final round = math.min(22.0, frame.shortestSide * 0.12), arm = round;
    if (found > 0) {
      canvas.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRRect(RRect.fromRectAndRadius(frame, Radius.circular(round))),
        Paint()..color = Colors.black.withValues(alpha: 0.4 * found),
      );
    }
    double reach(double length) => round + arm + (length / 2 - round - arm) * found;
    final corner = Path()
      ..moveTo(0, reach(frame.height))
      ..lineTo(0, round)
      ..arcToPoint(Offset(round, 0), radius: Radius.circular(round))
      ..lineTo(reach(frame.width), 0);
    // A light line on a shadow shows on paper and on a dark table alike.
    for (final (color, width) in [
      (Colors.black.withValues(alpha: 0.22), 6.0),
      (Color.lerp(Colors.white, warn ? _amber : _green, found)!, 3.0 + found),
    ]) {
      final pen = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width
        ..color = color;
      for (final (at, x, y) in [
        (frame.topLeft, 1.0, 1.0),
        (frame.topRight, -1.0, 1.0),
        (frame.bottomLeft, 1.0, -1.0),
        (frame.bottomRight, -1.0, -1.0),
      ]) {
        canvas
          ..save()
          ..translate(at.dx, at.dy)
          ..scale(x, y)
          ..drawPath(corner, pen)
          ..restore();
      }
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.area != area || old.found != found || old.warn != warn;
}
