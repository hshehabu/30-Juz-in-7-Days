import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/khatmah_plan.dart';
import '../../../core/constants/quran_data.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/locale_keys.g.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/reading_format.dart';
import '../../challenge/domain/entities/day_portion.dart';
import '../../challenge/presentation/notifiers/challenge_providers.dart';
import '../../challenge/presentation/widgets/reading_plan.dart';
import '../data/mushaf.dart';
import 'mushaf_index_page.dart';
import 'mushaf_page_view.dart';
import 'page_turn_physics.dart';
import 'read_in_mushaf_tile.dart';

/// The mushaf, opened on a day's portion: where the reader stopped, or its
/// first page. Reading on from the first unread page moves the day's "I
/// stopped at" bookmark, so the Today card and the sittings follow by
/// themselves. The whole mushaf stays one swipe, one slide or one search away.
class MushafReaderPage extends ConsumerStatefulWidget {
  const MushafReaderPage({super.key, required this.dayNumber, this.onFinish});

  final int dayNumber;

  /// Called after the reader closes from "Finish day", to complete the day
  /// where its undo toast can be seen.
  final VoidCallback? onFinish;

  /// The day the reader is open on, if it is.
  static int? _openDay;

  static String _routeName(int day) => 'mushaf_day_$day';

  /// Opens with a soft fade and a slight rise. If the reader is already open
  /// on this day, it comes back to it as it was left.
  static Future<void> open(BuildContext context, {required int dayNumber, VoidCallback? onFinish}) async {
    final name = _routeName(dayNumber);
    if (_openDay == dayNumber) {
      Navigator.of(context).popUntil((route) => route.settings.name == name || route.isFirst);
      return;
    }
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        settings: RouteSettings(name: name),
        transitionDuration: const Duration(milliseconds: 360),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, _, _) => MushafReaderPage(dayNumber: dayNumber, onFinish: onFinish),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(scale: Tween(begin: 0.97, end: 1.0).animate(curved), child: child),
          );
        },
      ),
    );
  }

  /// The day's new "I stopped at" page once [page] was read and turned, or
  /// null to leave it. Only the first unread page of an unfinished day moves
  /// it, so pages skipped by jumping ahead are never counted as read
  /// ([pending] is a bookmark not saved yet).
  static int? bookmarkAfter(DayPortion portion, int page, {int? pending}) {
    if (portion.isCompleted) return null;
    if (page < portion.startPage || page > portion.endPage) return null;
    final now = pending == null ? portion : portion.copyWith(bookmarkPage: pending);
    if (now.pagesLeft == 0) return null;
    return page == (now.continueFromPage ?? now.startPage) ? page : null;
  }

  @override
  ConsumerState<MushafReaderPage> createState() => _MushafReaderPageState();
}

class _MushafReaderPageState extends ConsumerState<MushafReaderPage> {
  PageController? _controller;
  final _turn = PageTurn();
  late int _page;

  bool _bars = true;
  Timer? _hideBars;
  Timer? _save;
  int? _pendingBookmark;

  /// The page under the finger on the juz slider.
  int? _scrub;

  /// A sitting just finished, shown for a moment at the top.
  String? _toast;
  Timer? _toastTimer;

  DayPortion? get _saved {
    final challenge = ref.read(challengeStateProvider).challenge;
    for (final p in challenge?.portions ?? const <DayPortion>[]) {
      if (p.dayNumber == widget.dayNumber) return p;
    }
    return null;
  }

  /// The day as the reader sees it, with a bookmark not saved yet.
  DayPortion? get _portion {
    final saved = _saved;
    final pending = _pendingBookmark;
    return saved == null || pending == null ? saved : saved.copyWith(bookmarkPage: pending);
  }

  @override
  void initState() {
    super.initState();
    MushafReaderPage._openDay = widget.dayNumber;
    final portion = _saved;
    _page = portion == null ? 1 : resumePage(portion);
    // The bars greet the reader, then step aside for the page.
    _hideBars = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _bars = false);
    });
  }

  @override
  void dispose() {
    if (MushafReaderPage._openDay == widget.dayNumber) MushafReaderPage._openDay = null;
    _hideBars?.cancel();
    _toastTimer?.cancel();
    _flushBookmark();
    _controller?.dispose();
    super.dispose();
  }

  void _toggleBars() {
    _hideBars?.cancel();
    setState(() => _bars = !_bars);
  }

  void _onPageChanged(int index) {
    final previous = _page;
    setState(() => _page = index + 1);
    // Moving on from a page means it was read.
    if (_page == previous + 1) _passed(previous);
  }

  void _passed(int page) {
    final saved = _saved;
    if (saved == null) return;
    final next = MushafReaderPage.bookmarkAfter(saved, page, pending: _pendingBookmark);
    if (next == null) return;
    final before = _portion!.readPartIndexes;
    _pendingBookmark = next;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 700), _flushBookmark);

    // A sitting read through just now (not one ticked before).
    final parts = saved.parts;
    final done = _portion!.readPartIndexes.difference(before);
    if (parts.length > 1 && done.isNotEmpty) {
      _showToast(ReadingPlan.labelFor(done.reduce(math.max), parts.length));
    }
  }

  void _flushBookmark() {
    _save?.cancel();
    final page = _pendingBookmark;
    if (page == null) return;
    _pendingBookmark = null;
    ref.read(challengeStateProvider.notifier).setBookmark(widget.dayNumber, page);
  }

  void _showToast(String sitting) {
    HapticFeedback.selectionClick().ignore();
    _toastTimer?.cancel();
    setState(() => _toast = LocaleKeys.mushaf.sitting_done.tr(args: [sitting]));
    _toastTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _goTo(int page) {
    final controller = _controller;
    if (controller == null || page == _page) return;
    // A short way slides; a long one jumps, rather than flicking through many pages.
    if ((page - _page).abs() <= 2) {
      controller.animateToPage(page - 1, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
    } else {
      controller.jumpToPage(page - 1);
    }
  }

  Future<void> _openIndex({bool search = false, bool juz = false}) async {
    _hideBars?.cancel();
    final target = await MushafIndexPage.open(context, page: _page, search: search, juz: juz);
    if (target != null && mounted) _goTo(target);
  }

  void _onScrub(int page) {
    _hideBars?.cancel();
    if (page != _scrub) {
      HapticFeedback.selectionClick().ignore();
      setState(() => _scrub = page);
    }
  }

  void _onScrubEnd() {
    final page = _scrub;
    setState(() => _scrub = null);
    if (page != null) _goTo(page);
  }

  void _finish() {
    _flushBookmark();
    Navigator.of(context).pop();
    widget.onFinish?.call();
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild when the day changes (bookmark saved, day completed elsewhere).
    ref.watch(challengeStateProvider.select((s) => s.challenge));
    final mushaf = ref.watch(mushafProvider);
    final portion = _portion;
    final insets = MediaQuery.paddingOf(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: MushafColors.paper,
        body: mushaf.when(
          loading: () => const _Opening(),
          error: (_, _) => const _Opening(),
          data: (mushaf) {
            if (_controller == null) {
              MushafPageView.measure(mushaf);
              _controller = PageController(initialPage: _page - 1);
            }
            final open = portion != null && !portion.isCompleted;
            final inPortion = portion != null && _page >= portion.startPage && _page <= portion.endPage;
            final canFinish = open && _page == portion.endPage;
            return Stack(
              children: [
                // The mushaf: right to left, whatever the app's language.
                Directionality(
                  textDirection: TextDirection.rtl,
                  child: PageView.builder(
                    controller: _controller,
                    pageSnapping: false,
                    physics: PageTurnPhysics(_turn, parent: const ClampingScrollPhysics()),
                    itemCount: Mushaf.pageCount,
                    onPageChanged: _onPageChanged,
                    itemBuilder: (context, index) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleBars,
                      child: _Page(
                        number: index + 1,
                        insets: insets,
                        child: MushafPageView(mushaf: mushaf, pageNumber: index + 1),
                      ),
                    ),
                  ),
                ),

                // What's read of today, a hairline along the top.
                if (open && inPortion)
                  Positioned(
                    top: insets.top,
                    left: 0,
                    right: 0,
                    height: 2,
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _ReadPainter(portion: portion, page: _page, thin: true),
                      ),
                    ),
                  ),

                // Top bar: close, where we are, search and index.
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _Slide(
                    visible: _bars,
                    fromTop: true,
                    child: _TopBar(
                      page: _scrub ?? _page,
                      onClose: () => Navigator.of(context).maybePop(),
                      onSearch: () => _openIndex(search: true),
                      onIndex: _openIndex,
                    ),
                  ),
                ),

                // Bottom: today's progress (or the way back to it), and the
                // whole mushaf on a slider.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _Slide(
                    visible: _bars,
                    fromTop: false,
                    child: _BottomBar(
                      children: [
                        if (canFinish)
                          Center(
                            child: _FinishButton(day: widget.dayNumber, active: _bars, onTap: _finish),
                          )
                        else if (open)
                          inPortion
                              ? _DayPanel(portion: portion, page: _page)
                              : Center(child: _BackPill(onTap: () => _goTo(resumePage(portion)))),
                        _JuzSlider(
                          page: _page,
                          scrub: _scrub,
                          today: open ? portion.pageRange : null,
                          onScrub: _onScrub,
                          onEnd: _onScrubEnd,
                          onPickJuz: () => _openIndex(juz: true),
                        ),
                      ],
                    ),
                  ),
                ),

                // On the portion's last page with the bars away: finish the
                // day from the page's footer.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: insets.bottom + 4,
                  height: _footer,
                  child: Center(
                    child: AnimatedScale(
                      scale: canFinish && !_bars ? 1 : 0.8,
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutBack,
                      child: AnimatedOpacity(
                        opacity: canFinish && !_bars ? 1 : 0,
                        duration: const Duration(milliseconds: 220),
                        child: IgnorePointer(
                          ignoring: !canFinish || _bars,
                          child: _FinishButton(day: widget.dayNumber, active: canFinish && !_bars, onTap: _finish),
                        ),
                      ),
                    ),
                  ),
                ),

                // "After Fajr read": a moment of encouragement.
                Positioned(
                  top: insets.top + 64,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 280),
                        transitionBuilder: (child, a) => FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween(begin: const Offset(0, -0.4), end: Offset.zero).animate(a),
                            child: child,
                          ),
                        ),
                        child: _toast == null ? const SizedBox.shrink() : _Toast(_toast!, key: ValueKey(_toast)),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.page, required this.onClose, required this.onSearch, required this.onIndex});

  final int page;
  final VoidCallback onClose;
  final VoidCallback onSearch;
  final VoidCallback onIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    final surah = QuranData.surahAtTopOf(page);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [MushafColors.paper, MushafColors.paper, Color(0x00FCFAF4)],
          stops: [0, 0.72, 1],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 22),
          child: Row(
            children: [
              IconButton(
                tooltip: LocaleKeys.mushaf.close.tr(),
                onPressed: onClose,
                style: IconButton.styleFrom(backgroundColor: AppColors.controlSurface),
                icon: const Icon(Icons.close_rounded, color: AppColors.signalBlack),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      surah.name(isAr),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${LocaleKeys.mushaf.juz.tr(args: ['${juzAt(page)}'])} · ${LocaleKeys.common.page_number.tr(args: ['$page'])}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('mushaf_search'),
                tooltip: LocaleKeys.mushaf.search.tr(),
                onPressed: onSearch,
                icon: const Icon(Icons.search_rounded, color: AppColors.signalBlack),
              ),
              IconButton(
                key: const ValueKey('mushaf_index'),
                tooltip: LocaleKeys.mushaf.index.tr(),
                onPressed: onIndex,
                icon: const Icon(Icons.format_list_bulleted_rounded, color: AppColors.signalBlack),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bottom bars, on paper that fades into the page above them.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [MushafColors.paper, MushafColors.paper, Color(0x00FCFAF4)],
          stops: [0, 0.75, 1],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 28, 16, MediaQuery.paddingOf(context).bottom + 4),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

/// What's left of today, where we are in it, and a track of what's read.
class _DayPanel extends StatelessWidget {
  const _DayPanel({required this.portion, required this.page});

  final DayPortion portion;
  final int page;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = portion.pagesLeft;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        gradient: AppColors.softGradient,
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  left == 0
                      ? LocaleKeys.home.all_read.tr()
                      : LocaleKeys.mushaf.pages_left.tr(args: [ReadingFormat.pages(left)]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted, fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                LocaleKeys.mushaf.today_progress.tr(args: ['${page - portion.startPage + 1}', '${portion.pageCount}']),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: AppColors.dustyGreenDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 14,
            child: CustomPaint(
              painter: _ReadPainter(portion: portion, page: page),
            ),
          ),
        ],
      ),
    );
  }
}

/// Today's pages from right to left, like the mushaf: the read ones filled
/// and a dot where each sitting ends (filled once read). [thin] draws only
/// the read pages, as a hairline.
class _ReadPainter extends CustomPainter {
  _ReadPainter({required this.portion, required this.page, this.thin = false});

  final DayPortion portion;
  final int page;
  final bool thin;

  @override
  void paint(Canvas canvas, Size size) {
    final total = portion.pageCount;
    if (total <= 0) return;
    final y = size.height / 2;
    final stroke = thin ? size.height : 6.0;
    final inset = thin ? 0.0 : stroke / 2;
    final span = size.width - inset * 2;
    // Right to left: the portion's first page starts at the right edge.
    double x(num p) => size.width - inset - (p - portion.startPage) / total * span;
    Paint line(Color color) => Paint()
      ..color = color
      ..strokeWidth = stroke
      ..strokeCap = thin ? StrokeCap.butt : StrokeCap.round;

    if (!thin) {
      canvas.drawLine(Offset(inset, y), Offset(size.width - inset, y), line(AppColors.secondaryNeutral));
    }
    final ink = line(thin ? AppColors.dustyGreenLight.withValues(alpha: 0.75) : AppColors.ink);
    for (final r in portion.readRanges) {
      canvas.drawLine(Offset(x(r.start), y), Offset(x(r.end + 1), y), ink);
    }
    if (thin) return;

    final parts = portion.parts;
    final read = portion.readPartIndexes;
    for (final part in parts.take(parts.length - 1)) {
      final done = read.contains(part.index);
      final c = Offset(x(part.endPage + 1), y);
      canvas.drawCircle(c, 5, Paint()..color = done ? AppColors.ink : AppColors.paper);
      canvas.drawCircle(
        c,
        5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = done ? AppColors.paper : AppColors.secondaryBorder,
      );
    }
  }

  @override
  bool shouldRepaint(_ReadPainter old) => old.page != page || old.thin != thin || !identical(old.portion, portion);
}

/// Outside today's pages: a small way back to them.
class _BackPill extends StatelessWidget {
  const _BackPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.softTint,
      shape: const StadiumBorder(side: BorderSide(color: AppColors.mistGray)),
      child: InkWell(
        key: const ValueKey('mushaf_back_to_today'),
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 16, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.bookmark_rounded, size: 16, color: AppColors.dustyGreenDark),
              const SizedBox(width: 6),
              Text(
                LocaleKeys.mushaf.back_to_today.tr(),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.dustyGreenDark, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The whole mushaf on one line, right to left, with a tick at each juz and
/// today's pages tinted. Slide to see where you'd land; let go to go there.
class _JuzSlider extends StatefulWidget {
  const _JuzSlider({
    required this.page,
    required this.scrub,
    required this.today,
    required this.onScrub,
    required this.onEnd,
    required this.onPickJuz,
  });

  final int page;
  final int? scrub;
  final PageRange? today;
  final ValueChanged<int> onScrub;
  final VoidCallback onEnd;

  /// A tap on the handle: all thirty juz to choose from.
  final VoidCallback onPickJuz;

  @override
  State<_JuzSlider> createState() => _JuzSliderState();
}

class _JuzSliderState extends State<_JuzSlider> {
  static const _handle = Size(72, 30);

  /// Room for the handle to stay whole on the first and last page.
  static const _pad = 54.0;

  /// The finger went down on the handle and hasn't moved yet.
  bool _onHandle = false;

  /// From the finger to the handle's middle, so grabbing its edge doesn't
  /// jump pages.
  double _grab = 0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final span = width - _pad * 2;
          int pageAt(double dx) {
            final t = ((width - _pad - dx) / span).clamp(0.0, 1.0);
            return 1 + (t * (Mushaf.pageCount - 1)).round();
          }

          final active = widget.scrub != null;
          final shown = widget.scrub ?? widget.page;
          final x = width - _pad - (shown - 1) / (Mushaf.pageCount - 1) * span;
          bool touches(double dx) => (dx - x).abs() <= _handle.width / 2 + 6;
          return GestureDetector(
            key: const ValueKey('mushaf_slider'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) {
              final dx = d.localPosition.dx;
              _onHandle = false;
              _grab = touches(dx) ? x - dx : 0;
              widget.onScrub(pageAt(dx + _grab));
            },
            onHorizontalDragUpdate: (d) => widget.onScrub(pageAt(d.localPosition.dx + _grab)),
            onHorizontalDragEnd: (_) => widget.onEnd(),
            onHorizontalDragCancel: () {
              if (!_onHandle) widget.onEnd();
            },
            onTapDown: (d) {
              final dx = d.localPosition.dx;
              _onHandle = touches(dx);
              if (!_onHandle) widget.onScrub(pageAt(dx));
            },
            onTapUp: (_) => _onHandle ? widget.onPickJuz() : widget.onEnd(),
            onTapCancel: () {
              if (!_onHandle) widget.onEnd();
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(painter: _TrackPainter(x: x, today: widget.today, active: active, pad: _pad)),
                ),
                Positioned(
                  left: x - _handle.width / 2,
                  top: (46 - _handle.height) / 2,
                  width: _handle.width,
                  height: _handle.height,
                  child: AnimatedScale(
                    scale: active ? 1.08 : 1,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.dustyGreen,
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: AppColors.paper, width: 2, strokeAlign: BorderSide.strokeAlignOutside),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              LocaleKeys.mushaf.juz.tr(args: ['${juzAt(shown)}']),
                              maxLines: 1,
                              textScaler: TextScaler.noScaling,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (active)
                  Positioned(
                    left: (x - 60).clamp(0.0, width - 120),
                    width: 120,
                    bottom: 42,
                    child: _Bubble(page: widget.scrub!),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The whole mushaf as one soft bar, right to left: filled up to the page
/// shown, today's portion a little deeper.
class _TrackPainter extends CustomPainter {
  _TrackPainter({required this.x, required this.today, required this.active, required this.pad});

  final double x;
  final PageRange? today;
  final bool active;
  final double pad;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final span = size.width - pad * 2;
    double at(num page) => size.width - pad - (page - 1) / (Mushaf.pageCount - 1) * span;
    void bar(double from, double to, Color color) => canvas.drawLine(
      Offset(from, y),
      Offset(to, y),
      Paint()
        ..color = color
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round,
    );

    const edge = 24.0;
    bar(edge, size.width - edge, AppColors.secondaryNeutral);
    bar(x, size.width - edge, AppColors.secondaryBorder);
    final range = today;
    if (range != null) {
      // The first and last pages reach the bar's own ends.
      bar(
        range.start == 1 ? size.width - edge : at(range.start),
        range.end == Mushaf.pageCount ? edge : at(range.end),
        AppColors.dustyGreenLight,
      );
    }
    // While sliding, where each juz begins.
    if (active) {
      final dot = Paint()..color = AppColors.paper;
      for (var juz = 2; juz <= KhatmahPlan.totalJuz; juz++) {
        canvas.drawCircle(Offset(at(KhatmahPlan.juzStartPage(juz)), y), 1.3, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_TrackPainter old) => old.x != x || old.active != active || old.today != today;
}

/// Where the slider would land: juz, page and surah.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.page});

  final int page;

  @override
  Widget build(BuildContext context) {
    final isAr = AppLanguage.isArabic(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.forestCharcoal,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$page',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16, height: 1.2),
          ),
          Text(
            '${LocaleKeys.mushaf.juz.tr(args: ['${juzAt(page)}'])} · ${QuranData.surahAtTopOf(page).name(isAr)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFFB9D4C6), fontSize: 11, height: 1.3),
          ),
        ],
      ),
    );
  }
}

/// "Finish day N", plainly a button: filled, raised, with a soft ring that
/// keeps opening from it while it waits.
class _FinishButton extends StatefulWidget {
  const _FinishButton({required this.day, required this.active, required this.onTap});

  final int day;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_FinishButton> createState() => _FinishButtonState();
}

class _FinishButtonState extends State<_FinishButton> with SingleTickerProviderStateMixin {
  late final _ring = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void initState() {
    super.initState();
    if (widget.active) _ring.repeat();
  }

  @override
  void didUpdateWidget(_FinishButton old) {
    super.didUpdateWidget(old);
    if (widget.active && !_ring.isAnimating) _ring.repeat();
    if (!widget.active && _ring.isAnimating) _ring.stop();
  }

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final button = DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(22)),
        gradient: LinearGradient(colors: [AppColors.dustyGreenLight, AppColors.dustyGreenDark]),
        boxShadow: [BoxShadow(color: Color(0x4D2E4B3E), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey('mushaf_finish_day'),
          onTap: widget.onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 18, 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle_rounded, size: 20, color: Colors.white),
                const SizedBox(width: 8),
                Text(
                  LocaleKeys.mushaf.finish_day.tr(args: ['${widget.day}']),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return AnimatedBuilder(
      animation: _ring,
      builder: (context, child) {
        final t = Curves.easeOut.transform(_ring.value);
        return CustomPaint(painter: _RingPainter(t), child: child);
      },
      child: button,
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final grow = 10 * t;
    final rect = Rect.fromLTRB(-grow, -grow, size.width + grow, size.height + grow);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2 + grow)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = AppColors.dustyGreen.withValues(alpha: 0.45 * (1 - t)),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.t != t;
}

/// A note that comes and goes; nothing to tap.
class _Toast extends StatelessWidget {
  const _Toast(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
      decoration: BoxDecoration(
        color: AppColors.forestCharcoal,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 14, offset: Offset(0, 4))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle_rounded, size: 18, color: Color(0xFFB9D4C6)),
          const SizedBox(width: 8),
          Text(
            text,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

/// Height of the strip under each page: the page number, or the finish pill.
const double _footer = 48;

/// A page with its margins, its page number and the stacked edges of a mushaf.
class _Page extends StatelessWidget {
  const _Page({required this.number, required this.insets, required this.child});

  final int number;
  final EdgeInsets insets;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Odd pages sit on the right of a spread: their outer edge is on the right.
    final edgeOnLeft = number.isEven;
    final edge = SizedBox(width: 4, child: CustomPaint(painter: _EdgePainter()));
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (edgeOnLeft) edge,
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(6, insets.top + 10, 6, insets.bottom + 4),
              child: Column(
                children: [
                  Expanded(
                    child: Directionality(textDirection: TextDirection.rtl, child: child),
                  ),
                  // Room for the page number, or the finish pill in its place.
                  SizedBox(
                    height: _footer,
                    child: Center(
                      child: Text(
                        '$number',
                        style: const TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.4),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!edgeOnLeft) edge,
        ],
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = MushafColors.edge
      ..strokeWidth = 0.6;
    for (final x in const [0.5, 2.0, 3.5]) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) => false;
}

/// Slides a bar in from its edge and fades it, without taking taps when hidden.
class _Slide extends StatelessWidget {
  const _Slide({required this.visible, required this.fromTop, required this.child});

  final bool visible;
  final bool fromTop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : Offset(0, fromTop ? -0.35 : 0.35),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(opacity: visible ? 1 : 0, duration: const Duration(milliseconds: 220), child: child),
      ),
    );
  }
}

/// Shown for the moment the mushaf takes to open the first time.
class _Opening extends StatelessWidget {
  const _Opening();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        LocaleKeys.mushaf.loading.tr(),
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
      ),
    );
  }
}
