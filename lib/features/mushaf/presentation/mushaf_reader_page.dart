import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/khatmah_plan.dart';
import '../../../core/constants/quran_data.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/locale_keys.g.dart';
import '../../../core/services/haptics.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/reading_format.dart';
import '../../challenge/domain/entities/day_portion.dart';
import '../../challenge/presentation/notifiers/challenge_notifier.dart';
import '../../challenge/presentation/notifiers/challenge_providers.dart';
import '../../challenge/presentation/widgets/reading_plan.dart';
import '../../kahf/kahf_friday.dart';
import '../../scan/presentation/scan_page.dart';
import '../data/mushaf.dart';
import 'mushaf_index_page.dart';
import 'mushaf_page_view.dart';
import 'page_scrubber.dart';
import 'page_turn_physics.dart';
import 'read_in_mushaf_tile.dart';

/// The mushaf, opened on a day's portion: where the reader stopped, or its
/// first page. Reading on from the first unread page moves the day's "I
/// stopped at" bookmark, so the Today card and the sittings follow by
/// themselves. Holding an ayah marks it as the one to continue from. The whole
/// mushaf stays one swipe, one slide or one search away.
class MushafReaderPage extends ConsumerStatefulWidget {
  const MushafReaderPage({
    super.key,
    required this.dayNumber,
    this.onFinish,
    this.marking = false,
    this.page,
    this.onMarked,
  });

  /// A day of the khatmah, or [KahfFriday.dayNumber] for Friday's Al-Kahf.
  final int dayNumber;

  /// Opened to say where reading stopped: one tap on the ayah to continue from
  /// saves it and closes the mushaf again.
  final bool marking;

  /// The page to open at, instead of where reading continues.
  final int? page;

  /// Told, while [marking], how the day was before an ayah was marked.
  final ValueChanged<DayPortion>? onMarked;

  /// Called after the reader closes from "Finish day", to complete the day
  /// where its undo toast can be seen.
  final VoidCallback? onFinish;

  /// The day the reader is open on, if it is.
  static int? _openDay;

  static String _routeName(int day) => 'mushaf_day_$day';

  /// Opens with a soft fade and a slight rise. If the reader is already open
  /// on this day, it comes back to it as it was left.
  static Future<void> open(
    BuildContext context, {
    required int dayNumber,
    VoidCallback? onFinish,
    bool marking = false,
    int? page,
    ValueChanged<DayPortion>? onMarked,
  }) async {
    final name = _routeName(dayNumber);
    if (_openDay == dayNumber && !marking) {
      Navigator.of(context).popUntil((route) => route.settings.name == name || route.isFirst);
      return;
    }
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        settings: RouteSettings(name: marking ? 'mushaf_marking' : name),
        transitionDuration: const Duration(milliseconds: 360),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, _, _) => MushafReaderPage(
          dayNumber: dayNumber,
          onFinish: onFinish,
          marking: marking,
          page: page,
          onMarked: onMarked,
        ),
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

  /// Where to look for the ayah to continue from: the page already marked, or
  /// the one after the next sitting, which is where most readers stop.
  static int markingPage(DayPortion portion, {required bool planOn}) {
    final parts = portion.parts;
    if (portion.validStop == null && planOn && parts.length > 1) {
      final read = portion.readPartIndexes;
      for (final part in parts) {
        if (!read.contains(part.index)) return math.min(part.endPage + 1, portion.endPage);
      }
    }
    return resumePage(portion);
  }

  @override
  ConsumerState<MushafReaderPage> createState() => _MushafReaderPageState();
}

/// A short word in the strip under the page, with one thing to do about it.
typedef _Note = ({String text, IconData icon, String? action, VoidCallback? onAction});

class _MushafReaderPageState extends ConsumerState<MushafReaderPage> with SingleTickerProviderStateMixin {
  PageController? _controller;
  final _turn = PageTurn();
  late int _page;

  bool _bars = true;
  Timer? _hideBars;
  Timer? _save;
  int? _pendingBookmark;

  /// The page slider, woken by holding the page number: the page it points
  /// at, and the page it was opened on (null while closed).
  final _scrubPage = ValueNotifier(1);
  int? _scrubOrigin;

  /// After a jump with the slider: the page to go back to, for a moment.
  int? _returnTo;
  Timer? _returnTimer;

  /// A jump, not a page turned by reading: it counts nothing as read.
  bool _jumping = false;

  _Note? _note;
  Timer? _noteTimer;

  /// The ayah just marked, on a band for a moment.
  int? _flash;
  Timer? _flashTimer;
  Timer? _closeTimer;

  /// Raised each time an ayah outside the portion is tapped, to stir the word on it.
  int _nudges = 0;

  /// Where reading continues after a stop, softly marked until the reader
  /// moves on from its page.
  bool _showContinue = true;

  // The bars never cover a line: the page draws its lines closer together to
  // leave them room, by as much as they measure.
  final _room = ValueNotifier(EdgeInsets.zero);
  late final AnimationController _roomMove;
  EdgeInsets _roomFrom = EdgeInsets.zero;
  EdgeInsets? _roomTo;
  double _topBar = 0;
  double _bottomBar = 0;

  bool get _marking => widget.marking;
  bool get _isKahf => widget.dayNumber == KahfFriday.dayNumber;
  bool get _planOn => !_isKahf && ref.read(challengeStateProvider).isReadingPlanOn;

  /// While marking, the bars are part of it: they only leave for the slider.
  bool get _showBars => _marking ? _scrubOrigin == null : _bars;

  DayPortion? get _saved {
    if (_isKahf) return ref.read(kahfFridayProvider.notifier).portion;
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
    return saved == null || pending == null ? saved : saved.copyWith(bookmarkPage: pending, clearStop: true);
  }

  @override
  void initState() {
    super.initState();
    if (!_marking) MushafReaderPage._openDay = widget.dayNumber;
    _roomMove = AnimationController(vsync: this, duration: const Duration(milliseconds: 300))
      ..addListener(() {
        final t = Curves.easeOutCubic.transform(_roomMove.value);
        _room.value = EdgeInsets.lerp(_roomFrom, _roomTo, t)!;
      });
    final portion = _saved;
    _page = widget.page != null
        ? widget.page!
        : portion == null
        ? 1
        : _marking
        ? MushafReaderPage.markingPage(portion, planOn: _planOn)
        : resumePage(portion);
    if (_marking) return;
    // The bars greet the reader, then step aside for the page.
    _hideBars = Timer(const Duration(milliseconds: 2600), () {
      if (!mounted) return;
      setState(() => _bars = false);
      _hintOnce();
    });
  }

  @override
  void dispose() {
    if (!_marking && MushafReaderPage._openDay == widget.dayNumber) MushafReaderPage._openDay = null;
    for (final timer in [_hideBars, _noteTimer, _returnTimer, _flashTimer, _closeTimer]) {
      timer?.cancel();
    }
    _scrubPage.dispose();
    _roomMove.dispose();
    _room.dispose();
    _flushBookmark();
    _controller?.dispose();
    super.dispose();
  }

  // ---- Saving: to the khatmah's day, or to Friday's Al-Kahf ----

  Future<void> _change(DayPortion Function(DayPortion) kahf, Future<void> Function(ChallengeNotifier) khatmah) {
    if (!_isKahf) return khatmah(ref.read(challengeStateProvider.notifier));
    final notifier = ref.read(kahfFridayProvider.notifier);
    return notifier.save(kahf(notifier.portion));
  }

  void _flushBookmark() {
    _save?.cancel();
    final page = _pendingBookmark;
    if (page == null) return;
    _pendingBookmark = null;
    _change(
      (p) => p.copyWith(bookmarkPage: page, clearStop: true),
      (n) => n.setBookmark(widget.dayNumber, page),
    ).ignore();
  }

  // ---- Where reading stopped ----

  String _ayahName(int key) {
    final ayah = AyahKey(key);
    return '${QuranData.surah(ayah.surah).name(AppLanguage.isArabic(context))} ${ayah.ayah}';
  }

  /// An ayah held (or tapped, when that is what the mushaf was opened for) is
  /// the one to continue from: what comes before it is read. The other way
  /// round, someone who holds the next ayah would never read it. Saved at
  /// once; "Undo" takes it back.
  Future<void> _mark(Mushaf mushaf, int page, int ayah) async {
    final before = _portion;
    if (before == null || before.isCompleted) return;
    if (page < before.startPage || page > before.endPage) {
      Haptics.twice().ignore();
      if (_marking) {
        setState(() => _nudges++);
      } else {
        _showNote(
          LocaleKeys.mushaf.outside.tr(),
          icon: Icons.info_outline_rounded,
          action: LocaleKeys.mushaf.to_portion.tr(),
          onAction: _toPortion,
        );
      }
      return;
    }
    _save?.cancel();
    _pendingBookmark = null;
    Haptics.tap().ignore();
    // Kept as the last ayah read: the one before, or none at the very start.
    final start = before.startAyah ?? mushaf.ayahsOn(before.startPage).first;
    final onPage = mushaf.ayahsOn(page);
    final at = onPage.indexOf(ayah);
    final (int read, int readPage) = at > 0
        ? (onPage[at - 1], page)
        : (page > 1 ? mushaf.ayahsOn(page - 1).last : ayah, page - 1);
    final last = at <= 0;
    setState(() {
      _flash = ayah;
      _showContinue = true;
    });
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 1300), () {
      if (mounted && !_marking) setState(() => _flash = null);
    });
    if (_marking) {
      widget.onMarked?.call(before);
      // Time to see it, or to tap another ayah instead.
      _closeTimer?.cancel();
      _closeTimer = Timer(const Duration(milliseconds: 1100), _closeMarking);
    } else {
      _showNote(
        LocaleKeys.mushaf.stopped_at.tr(args: [_ayahName(ayah)]),
        icon: Icons.bookmark_rounded,
        action: LocaleKeys.confirmation.undo_action.tr(),
        onAction: () => _unmark(before),
      );
    }
    if (ayah <= start) {
      await _change((p) => p.copyWith(clearBookmark: true, clearStop: true, readParts: const []), (n) async {
        await n.markUnreadFrom(widget.dayNumber, before.startPage);
        await n.setBookmark(widget.dayNumber, null);
      });
      return;
    }
    await _change(
      (p) => stoppedAt(p, ayah: read, page: readPage, lastOnPage: last),
      (n) => n.setStop(widget.dayNumber, ayah: read, page: readPage, lastOnPage: last),
    );
  }

  void _unmark(DayPortion before) {
    Haptics.tick().ignore();
    _noteTimer?.cancel();
    setState(() {
      _note = null;
      _flash = null;
    });
    _change((_) => before, (n) => n.restoreDay(before)).ignore();
  }

  void _closeMarking() {
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  /// Back to the pages of the portion, where reading continues.
  void _toPortion() {
    final portion = _portion;
    if (portion == null) return;
    _noteTimer?.cancel();
    setState(() => _note = null);
    final page = _marking ? MushafReaderPage.markingPage(portion, planOn: _planOn) : resumePage(portion);
    _goTo(page);
  }

  /// Finds the reader's page with the camera; the ayah is one tap from there.
  Future<void> _scan() async {
    final portion = _portion;
    final page = await ScanPage.open(
      context,
      within: portion == null ? null : PageRange(portion.startPage, portion.endPage),
    );
    if (page != null && mounted) _jumpTo(page);
  }

  // ---- Bars and notes ----

  /// Reading on down a wide page: the bars step aside.
  bool _onWideScroll(UserScrollNotification scroll) {
    if (_bars && !_marking && scroll.metrics.axis == Axis.vertical && scroll.direction != ScrollDirection.idle) {
      _hideBars?.cancel();
      setState(() => _bars = false);
    }
    return false;
  }

  /// The surah a page is known by: the one being read, on the page where it
  /// starts partway down (Al-Kahf's), else the one at its top.
  SurahInfo _surahOn(int page) {
    final portion = _saved;
    final start = page == portion?.startPage ? portion?.startAyah : null;
    return start == null ? QuranData.surahAtTopOf(page) : QuranData.surah(AyahKey(start).surah);
  }

  void _toggleBars() {
    if (_marking) return;
    _hideBars?.cancel();
    setState(() {
      _bars = !_bars;
      if (_bars) _note = null;
    });
  }

  /// A word in the strip under the page; the bars step aside for it.
  void _showNote(String text, {required IconData icon, String? action, VoidCallback? onAction}) {
    _noteTimer?.cancel();
    _hideBars?.cancel();
    setState(() {
      _bars = false;
      _returnTo = null;
      _note = (text: text, icon: icon, action: action, onAction: onAction);
    });
    _noteTimer = Timer(Duration(milliseconds: action == null ? 2400 : 5000), () {
      if (mounted) setState(() => _note = null);
    });
  }

  /// Said once: that an ayah can be held.
  void _hintOnce() {
    final portion = _portion;
    if (portion == null || portion.isCompleted) return;
    final storage = ref.read(storageServiceProvider);
    if (storage.isHoldHintSeen) return;
    storage.setHoldHintSeen().ignore();
    _showNote(LocaleKeys.mushaf.hold_hint.tr(), icon: Icons.touch_app_rounded);
  }

  /// Moves the page's lines to leave room for the bars, or take it back.
  void _makeRoom() {
    if (!mounted) return;
    final insets = MediaQuery.paddingOf(context);
    final to = _showBars
        ? EdgeInsets.only(
            top: math.max(0, _topBar - insets.top - _pageTop),
            bottom: math.max(0, _bottomBar - insets.bottom - _pageBottom - _footer),
          )
        : EdgeInsets.zero;
    if (to == _roomTo) return;
    final first = _roomTo == null;
    _roomFrom = _room.value;
    _roomTo = to;
    if (first) {
      _room.value = to;
    } else {
      _roomMove.forward(from: 0);
    }
  }

  // ---- Turning pages ----

  void _onPageChanged(int index) {
    final previous = _page;
    setState(() {
      _page = index + 1;
      if (_page != previous) {
        // The soft mark where reading continues goes once its page is left.
        final day = _saved;
        _showContinue = _showContinue && day != null && _page == resumePage(day);
        _flash = null;
      }
    });
    // Moving on from a page means it was read; looking for one does not.
    if (_page == previous + 1 && !_jumping && !_marking) {
      _passed(previous);
      _crossed(previous);
    }
  }

  void _passed(int page) {
    final saved = _saved;
    if (saved == null) return;
    final next = MushafReaderPage.bookmarkAfter(saved, page, pending: _pendingBookmark);
    if (next == null) return;
    _pendingBookmark = next;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 700), _flushBookmark);
  }

  /// Turned past the last page of a sitting or of the day: a tap that can be
  /// felt (twice for the day), for those reciting without looking, and a word.
  void _crossed(int page) {
    final portion = _portion;
    if (portion == null || portion.isCompleted) return;
    if (page == portion.endPage) {
      Haptics.twice().ignore();
      _showNote(
        _isKahf ? LocaleKeys.kahf.read.tr() : LocaleKeys.mushaf.day_end.tr(),
        icon: _isKahf ? Icons.check_circle_rounded : Icons.flag_rounded,
      );
      return;
    }
    final parts = portion.parts;
    if (!_planOn || parts.length < 2) return;
    for (final part in parts.take(parts.length - 1)) {
      if (part.endPage != page) continue;
      final label = ReadingPlan.labelFor(part.index, parts.length);
      final read = portion.readPartIndexes.contains(part.index);
      Haptics.tap().ignore();
      _showNote(
        read ? LocaleKeys.mushaf.sitting_done.tr(args: [label]) : LocaleKeys.mushaf.sitting_end.tr(args: [label]),
        icon: read ? Icons.check_circle_rounded : Icons.flag_rounded,
      );
      return;
    }
  }

  /// The page "not read" would take back: this one if it counts as read, or
  /// the one just turned past.
  int? _unreadTarget(DayPortion portion) {
    bool read(int p) => portion.readRanges.any((r) => p >= r.start && p <= r.end);
    if (portion.isCompleted) return null;
    if (read(_page)) return _page;
    if (_page - 1 >= portion.startPage && read(_page - 1)) return _page - 1;
    return null;
  }

  /// "Page N not read": takes back what was counted from that page on.
  Future<void> _markUnread(int page) async {
    _flushBookmark();
    Haptics.tap().ignore();
    await _change(
      (p) => page > p.startPage
          ? p.copyWith(bookmarkPage: page - 1, clearStop: true)
          : p.copyWith(clearBookmark: true, clearStop: true),
      (n) => n.markUnreadFrom(widget.dayNumber, page),
    );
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

  void _openScrubber() {
    _hideBars?.cancel();
    Haptics.tap().ignore();
    _scrubPage.value = _page;
    setState(() {
      _scrubOrigin = _page;
      _returnTo = null;
      _note = null;
      _bars = false;
    });
  }

  void _scrubTo(int page) {
    if (page == _scrubPage.value) return;
    // A tick at every new surah, and when back at the page being read.
    if (page == _scrubOrigin || QuranData.surahAtTopOf(page) != QuranData.surahAtTopOf(_scrubPage.value)) {
      Haptics.tick().ignore();
    }
    _scrubPage.value = page;
  }

  void _closeScrubber() => setState(() => _scrubOrigin = null);

  /// Let go: turn to the page the slider points at, with a way back.
  void _releaseScrubber() {
    final origin = _scrubOrigin;
    if (origin == null) return;
    final page = _scrubPage.value;
    _closeScrubber();
    if (page == origin) return;
    _jumpTo(page);
    // While marking, the sittings are the way back.
    if (_marking) return;
    setState(() => _returnTo = origin);
    _returnTimer?.cancel();
    _returnTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _returnTo = null);
    });
  }

  void _jumpTo(int page) {
    _jumping = true;
    _controller?.jumpToPage(page - 1);
    _jumping = false;
  }

  ScrubHandle _scrubHandle(Widget child) => ScrubHandle(
    onStart: _openScrubber,
    onMove: (pressX, x) {
      final origin = _scrubOrigin;
      if (origin == null) return;
      _scrubTo(pageUnderHeldFinger(origin: origin, pressX: pressX, x: x, width: MediaQuery.sizeOf(context).width));
    },
    // Held and let go without choosing a page: the slider stays, to be dragged.
    onEnd: () {
      if (_scrubPage.value != _scrubOrigin) _releaseScrubber();
    },
    child: child,
  );

  void _finish() {
    _flushBookmark();
    if (_isKahf) ref.read(kahfFridayProvider.notifier).setRead(true).ignore();
    Navigator.of(context).pop();
    widget.onFinish?.call();
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild when the day changes (bookmark saved, day completed elsewhere).
    ref.watch(challengeStateProvider.select((s) => s.challenge));
    if (_isKahf) ref.watch(kahfFridayProvider);
    final mushaf = ref.watch(mushafProvider);
    final portion = _portion;
    final insets = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height;
    WidgetsBinding.instance.addPostFrameCallback((_) => _makeRoom());

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (AppColors.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: MushafColors.paper,
      ),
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
            final stop = portion?.validStop;
            final carry = open ? readingPlace(mushaf, portion) : null;
            final inPortion = portion != null && _page >= portion.startPage && _page <= portion.endPage;
            final canFinish = open && !_marking && _page == portion.endPage;
            final canScan = ref.read(storageServiceProvider).isScanEnabled && ScanPage.isSupported;
            final finishLabel = _isKahf
                ? LocaleKeys.kahf.read.tr()
                : LocaleKeys.mushaf.finish_day.tr(args: ['${widget.dayNumber}']);
            final note = _note;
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
                    itemBuilder: (_, index) {
                      final number = index + 1;
                      final here = carry?.page == number
                          ? carry?.ayah ?? (stop == null ? null : mushaf.ayahsOn(number).first)
                          : null;
                      final page = MushafPageView(
                        mushaf: mushaf,
                        pageNumber: number,
                        // A wide page scrolls clear of the bars instead.
                        room: wide ? null : _room,
                        stop: stop,
                        highlight: _flash ?? (_showContinue ? here : null),
                        onAyahPress: (ayah) => _mark(mushaf, number, ayah),
                        onAyahTap: _marking ? (ayah) => _mark(mushaf, number, ayah) : null,
                      );
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _toggleBars,
                        child: wide
                            ? NotificationListener<UserScrollNotification>(
                                onNotification: _onWideScroll,
                                child: _WidePage(
                                  number: number,
                                  surah: _surahOn(number),
                                  insets: insets,
                                  textDirection: Directionality.of(context),
                                  bottomBar: _bottomBar,
                                  topOf: here == null
                                      ? null
                                      : (size) => MushafPageView.topOf(mushaf, number, here, size),
                                  lines: mushaf.page(number).lines.length,
                                  finish: canFinish && number == _page && !_bars
                                      ? _FinishButton(label: finishLabel, active: true, onTap: _finish)
                                      : null,
                                  handle: _scrubHandle,
                                  child: page,
                                ),
                              )
                            : _Page(number: number, insets: insets, handle: _scrubHandle, child: page),
                      );
                    },
                  ),
                ),

                // What's read of today, a hairline along the top.
                if (open && inPortion && !_marking)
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

                // Top bar: close, where we are, search and index; or, while
                // marking, what to do.
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _Slide(
                    visible: _showBars,
                    fromTop: true,
                    child: _Measured(
                      onHeight: (height) {
                        _topBar = height;
                        _makeRoom();
                      },
                      child: _marking
                          ? _MarkingBar(
                              marked: _flash == null ? null : _ayahName(_flash!),
                              onClose: () => Navigator.of(context).maybePop(),
                            )
                          : _TopBar(
                              page: _page,
                              surah: _surahOn(_page),
                              onClose: () => Navigator.of(context).maybePop(),
                              onSearch: () => _openIndex(search: true),
                              onIndex: _openIndex,
                              handle: _scrubHandle,
                            ),
                    ),
                  ),
                ),

                // Bottom: today's progress, or the way back to it; while
                // marking, the page and the sittings to choose from.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _Slide(
                    visible: _showBars,
                    fromTop: false,
                    child: _Measured(
                      onHeight: (height) {
                        _bottomBar = height;
                        _makeRoom();
                        if (wide && mounted) setState(() {});
                      },
                      child: portion == null || !open
                          ? const SizedBox(width: double.infinity)
                          : _BottomBar(
                              child: _marking
                                  ? Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (!inPortion) ...[
                                          _OutsideCard(
                                            key: ValueKey('mushaf_outside_$_nudges'),
                                            page: _page,
                                            portion: portion,
                                            stir: _nudges > 0,
                                            onBack: _toPortion,
                                          ),
                                          const SizedBox(height: 10),
                                        ],
                                        _MarkingActions(
                                          wide: wide,
                                          places: _MarkingPlaces(
                                            page: _page,
                                            portion: portion,
                                            planOn: _planOn,
                                            handle: _scrubHandle,
                                            onPage: _openScrubber,
                                            onSitting: (part) => _jumpTo(part.startPage),
                                          ),
                                          action: _page == portion.endPage
                                              ? _FinishButton(label: finishLabel, active: true, onTap: _finish)
                                              : canScan
                                              ? _ScanButton(onTap: _scan)
                                              : null,
                                        ),
                                      ],
                                    )
                                  : canFinish
                                  ? Center(
                                      heightFactor: 1,
                                      child: _FinishButton(label: finishLabel, active: _bars, onTap: _finish),
                                    )
                                  : inPortion
                                  ? _DayPanel(
                                      portion: portion,
                                      page: _page,
                                      planOn: _planOn,
                                      unreadPage: _unreadTarget(portion),
                                      onUnread: _markUnread,
                                    )
                                  : Center(heightFactor: 1, child: _BackPill(onTap: () => _goTo(resumePage(portion)))),
                            ),
                    ),
                  ),
                ),

                // The strip under the page, in place of its number: a word on
                // what just happened, the way back, or "Finish day".
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: insets.bottom + _pageBottom,
                  height: _footer,
                  child: IgnorePointer(
                    ignoring: _showBars,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (child, shown) => FadeTransition(
                          opacity: shown,
                          child: ScaleTransition(scale: Tween(begin: 0.92, end: 1.0).animate(shown), child: child),
                        ),
                        child: _showBars || _scrubOrigin != null
                            ? const SizedBox.shrink()
                            : note != null
                            ? _NotePill(note, key: ValueKey(note.text))
                            : _returnTo != null
                            ? ReturnPill(
                                key: ValueKey(_returnTo),
                                page: _returnTo!,
                                onTap: () {
                                  final back = _returnTo!;
                                  setState(() => _returnTo = null);
                                  _jumpTo(back);
                                },
                              )
                            : canFinish && !wide
                            ? _FinishButton(label: finishLabel, active: true, onTap: _finish)
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),

                // Under the slider the page pales a little; a tap on it closes the slider.
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: _scrubOrigin == null,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _closeScrubber,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        color: MushafColors.paper.withValues(alpha: _scrubOrigin == null ? 0 : 0.6),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (child, shown) => FadeTransition(
                      opacity: shown,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(shown),
                        child: child,
                      ),
                    ),
                    child: _scrubOrigin == null
                        ? const SizedBox.shrink()
                        : PageScrubber(
                            page: _scrubPage,
                            origin: _scrubOrigin!,
                            onChanged: _scrubTo,
                            onReleased: _releaseScrubber,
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

/// Tells how tall its child is, whenever that changes.
class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasured(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) => renderObject.onHeight = onHeight;
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.onHeight);

  ValueChanged<double> onHeight;
  double? _told;

  @override
  void performLayout() {
    super.performLayout();
    if (size.height == _told) return;
    final height = _told = size.height;
    WidgetsBinding.instance.addPostFrameCallback((_) => onHeight(height));
  }
}

/// The places to choose from while marking, and the one thing to do: under
/// them, or beside them on a phone on its side, where height is short.
class _MarkingActions extends StatelessWidget {
  const _MarkingActions({required this.wide, required this.places, required this.action});

  final bool wide;
  final Widget places;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    if (action == null) return places;
    if (wide) {
      return Row(
        children: [
          Expanded(child: places),
          const SizedBox(width: 12),
          action,
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        places,
        const SizedBox(height: 10),
        if (action is _ScanButton) SizedBox(width: double.infinity, child: action) else action,
      ],
    );
  }
}

/// While marking: finds the page of a paper mushaf with the camera.
class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ElevatedButton.icon(
    key: const ValueKey('mushaf_scan'),
    onPressed: onTap,
    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 46)),
    icon: const Icon(Icons.document_scanner_outlined, size: 20),
    label: Text(LocaleKeys.scan.start.tr()),
  );
}

/// While marking, on a page the day does not have: which pages it does, and
/// the way to them. [stir]s when an ayah here was tapped all the same.
class _OutsideCard extends StatelessWidget {
  const _OutsideCard({super.key, required this.page, required this.portion, required this.stir, required this.onBack});

  final int page;
  final DayPortion portion;
  final bool stir;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: stir ? 0 : 1, end: 1),
      duration: const Duration(milliseconds: 420),
      builder: (context, t, child) =>
          Transform.translate(offset: Offset(math.sin(t * math.pi * 4) * 7 * (1 - t), 0), child: child),
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 10, 10),
        decoration: BoxDecoration(
          color: AppColors.warningTint,
          borderRadius: BorderRadius.circular(AppColors.listRadius),
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 20, color: AppColors.terracotta),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    LocaleKeys.mushaf.outside_page.tr(args: ['$page']),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.signalBlack,
                    ),
                  ),
                  Text(
                    LocaleKeys.mushaf.portion_pages.tr(args: ['${portion.startPage}', '${portion.endPage}']),
                    style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _SoftChip(
              key: const ValueKey('mushaf_to_portion'),
              label: LocaleKeys.mushaf.to_portion.tr(),
              onTap: onBack,
            ),
          ],
        ),
      ),
    );
  }
}

/// The top bar while marking: what to do, then what was marked.
class _MarkingBar extends StatelessWidget {
  const _MarkingBar({required this.marked, required this.onClose});

  /// The ayah just marked, by name.
  final String? marked;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final marked = this.marked;
    return ColoredBox(
      color: MushafColors.paper,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 12, 4),
          child: Row(
            children: [
              IconButton(
                key: const ValueKey('mushaf_marking_close'),
                tooltip: LocaleKeys.mushaf.close.tr(),
                onPressed: onClose,
                style: IconButton.styleFrom(backgroundColor: AppColors.controlSurface),
                icon: Icon(Icons.close_rounded, color: AppColors.signalBlack),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      layoutBuilder: (current, previous) =>
                          Stack(alignment: AlignmentDirectional.centerStart, children: [...previous, ?current]),
                      child: Text(
                        marked == null
                            ? LocaleKeys.home.bookmark_title.tr()
                            : LocaleKeys.mushaf.stopped_at.tr(args: [marked]),
                        key: ValueKey(marked),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      LocaleKeys.mushaf.tap_ayah.tr(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// While marking: the page (hold or tap it for the slider), and the day's
/// sittings, each a tap away at its first page.
class _MarkingPlaces extends StatefulWidget {
  const _MarkingPlaces({
    required this.page,
    required this.portion,
    required this.planOn,
    required this.handle,
    required this.onPage,
    required this.onSitting,
  });

  final int page;
  final DayPortion portion;
  final bool planOn;
  final Widget Function(Widget child) handle;
  final VoidCallback onPage;
  final ValueChanged<ReadingSitting> onSitting;

  @override
  State<_MarkingPlaces> createState() => _MarkingPlacesState();
}

class _MarkingPlacesState extends State<_MarkingPlaces> {
  final _here = GlobalKey();

  @override
  void initState() {
    super.initState();
    _showHere();
  }

  @override
  void didUpdateWidget(_MarkingPlaces old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page) _showHere();
  }

  void _showHere() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final chip = _here.currentContext;
    if (chip != null) {
      Scrollable.ensureVisible(
        chip,
        alignment: 0.5,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  });

  @override
  Widget build(BuildContext context) {
    final parts = widget.portion.parts;
    final read = widget.portion.readPartIndexes;
    final page = widget.handle(
      _SoftChip(
        key: const ValueKey('mushaf_marking_page'),
        icon: Icons.unfold_more_rounded,
        turned: true,
        label: '${widget.page}',
        onTap: widget.onPage,
      ),
    );
    if (!widget.planOn || parts.length < 2) return Center(heightFactor: 1, child: page);
    return Row(
      children: [
        page,
        const SizedBox(width: 10),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final part in parts)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: _SoftChip(
                      key: ValueKey('mushaf_sitting_${part.index}'),
                      place: widget.page >= part.startPage && widget.page <= part.endPage ? _here : null,
                      icon: read.contains(part.index) ? Icons.check_rounded : null,
                      label: ReadingPlan.labelFor(part.index, parts.length),
                      selected: widget.page >= part.startPage && widget.page <= part.endPage,
                      onTap: () => widget.onSitting(part),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A small soft button with a word on it.
class _SoftChip extends StatelessWidget {
  const _SoftChip({
    super.key,
    this.place,
    this.icon,
    this.turned = false,
    required this.label,
    this.selected = false,
    required this.onTap,
  });

  final Key? place;
  final IconData? icon;

  /// The icon on its side.
  final bool turned;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected ? Colors.white : AppColors.dustyGreenDark;
    return Material(
      key: place,
      color: selected ? AppColors.dustyGreenDark : AppColors.softMark,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                RotatedBox(
                  quarterTurns: turned ? 1 : 0,
                  child: Icon(icon, size: 17, color: ink),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                maxLines: 1,
                style: TextStyle(fontSize: 13.5, height: 1.3, fontWeight: FontWeight.w700, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.page,
    required this.surah,
    required this.onClose,
    required this.onSearch,
    required this.onIndex,
    required this.handle,
  });

  final int page;
  final SurahInfo surah;

  /// Makes the title something to hold, for the page slider.
  final Widget Function(Widget child) handle;
  final VoidCallback onClose;
  final VoidCallback onSearch;
  final VoidCallback onIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    return ColoredBox(
      color: MushafColors.paper,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: Row(
            children: [
              IconButton(
                tooltip: LocaleKeys.mushaf.close.tr(),
                onPressed: onClose,
                style: IconButton.styleFrom(backgroundColor: AppColors.controlSurface),
                icon: Icon(Icons.close_rounded, color: AppColors.signalBlack),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: handle(
                  Column(
                    key: const ValueKey('mushaf_title'),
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
              ),
              IconButton(
                key: const ValueKey('mushaf_search'),
                tooltip: LocaleKeys.mushaf.search.tr(),
                onPressed: onSearch,
                icon: Icon(Icons.search_rounded, color: AppColors.signalBlack),
              ),
              IconButton(
                key: const ValueKey('mushaf_index'),
                tooltip: LocaleKeys.mushaf.index.tr(),
                onPressed: onIndex,
                icon: Icon(Icons.format_list_bulleted_rounded, color: AppColors.signalBlack),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bottom bar, on the page's own paper.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    return ColoredBox(
      color: MushafColors.paper,
      child: Padding(
        padding: EdgeInsets.fromLTRB(insets.left + 14, 6, insets.right + 14, insets.bottom + 8),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

/// Where we are: the sitting and what's left of it (or of the day, with no
/// reading plan), the page of the day, and a track of what's read. On a page
/// already counted as read, a small way to take that back.
class _DayPanel extends StatelessWidget {
  const _DayPanel({
    required this.portion,
    required this.page,
    required this.planOn,
    required this.unreadPage,
    required this.onUnread,
  });

  final DayPortion portion;
  final int page;
  final bool planOn;

  /// The page "not read" would take back, if any.
  final int? unreadPage;
  final ValueChanged<int> onUnread;

  /// The sitting [page] is in, when the day is split into sittings.
  ReadingSitting? get _sitting {
    final parts = portion.parts;
    if (!planOn || parts.length < 2) return null;
    for (final part in parts) {
      if (page >= part.startPage && page <= part.endPage) return part;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sitting = _sitting;
    final String where;
    if (sitting != null) {
      final label = ReadingPlan.labelFor(sitting.index, portion.parts.length);
      final left = sitting.endPage - page + 1;
      where = left <= 1
          ? LocaleKeys.mushaf.sitting_last.tr(args: [label])
          : LocaleKeys.mushaf.sitting_left.tr(args: [label, ReadingFormat.pages(left)]);
    } else {
      final left = portion.pagesLeft;
      where = left == 0
          ? LocaleKeys.home.all_read.tr()
          : LocaleKeys.mushaf.pages_left.tr(args: [ReadingFormat.pages(left)]);
    }
    final unread = unreadPage;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 10),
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
                  where,
                  key: const ValueKey('mushaf_where'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              // On a page already counted as read: a small way to take it back.
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 30),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: unread != null
                      ? _UnreadChip(page: unread, onTap: () => onUnread(unread))
                      : Padding(
                          padding: const EdgeInsetsDirectional.only(end: 4),
                          child: Text(
                            LocaleKeys.mushaf.today_progress.tr(
                              args: ['${page - portion.startPage + 1}', '${portion.pageCount}'],
                            ),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: AppColors.dustyGreenDark,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 14,
            child: CustomPaint(
              painter: _ReadPainter(
                portion: portion,
                page: page,
                sitting: sitting == null ? null : PageRange(sitting.startPage, sitting.endPage),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Not read yet", small but plainly a button.
class _UnreadChip extends StatelessWidget {
  const _UnreadChip({required this.page, required this.onTap});

  final int page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.paper,
      shape: StadiumBorder(side: BorderSide(color: AppColors.mistGray)),
      child: InkWell(
        key: const ValueKey('mushaf_not_read'),
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.undo_rounded, size: 14, color: AppColors.dustyGreenDark),
              const SizedBox(width: 4),
              Text(
                LocaleKeys.mushaf.not_read.tr(args: ['$page']),
                maxLines: 1,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.dustyGreenDark),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Today's pages from right to left, like the mushaf: the read ones filled
/// and a dot where each sitting ends (filled once read). [thin] draws only
/// the read pages, as a hairline.
class _ReadPainter extends CustomPainter {
  _ReadPainter({required this.portion, required this.page, this.thin = false, this.sitting});

  final DayPortion portion;
  final int page;
  final bool thin;

  /// The sitting we're in, shown as a soft band under what's read.
  final PageRange? sitting;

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
      final band = sitting;
      if (band != null) {
        canvas.drawLine(
          Offset(x(band.start), y),
          Offset(x(band.end + 1), y),
          line(AppColors.dustyGreenLight.withValues(alpha: 0.4)),
        );
      }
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
  bool shouldRepaint(_ReadPainter old) =>
      old.page != page || old.thin != thin || old.sitting != sitting || !identical(old.portion, portion);
}

/// Outside today's pages: a small way back to them.
class _BackPill extends StatelessWidget {
  const _BackPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.softTint,
      shape: StadiumBorder(side: BorderSide(color: AppColors.mistGray)),
      child: InkWell(
        key: const ValueKey('mushaf_back_to_today'),
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 16, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bookmark_rounded, size: 16, color: AppColors.dustyGreenDark),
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

/// "Finish day N", plainly a button: filled, raised, with a soft ring that
/// keeps opening from it while it waits.
class _FinishButton extends StatefulWidget {
  const _FinishButton({required this.label, required this.active, required this.onTap});

  final String label;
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
      decoration: BoxDecoration(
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
                  widget.label,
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

/// A word in the strip under the page, and at most one thing to do about it.
class _NotePill extends StatelessWidget {
  const _NotePill(this.note, {super.key});

  final _Note note;

  @override
  Widget build(BuildContext context) {
    final action = note.action;
    return Material(
      color: const Color(0xFF26362F),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: 14, end: action == null ? 18 : 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(note.icon, size: 18, color: const Color(0xFFB9D4C6)),
            const SizedBox(width: 8),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Text(
                  note.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14, height: 1.3),
                ),
              ),
            ),
            if (action != null)
              InkWell(
                key: const ValueKey('mushaf_note_action'),
                onTap: note.onAction,
                customBorder: const StadiumBorder(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Text(
                    action,
                    maxLines: 1,
                    style: const TextStyle(
                      color: Color(0xFFB9D4C6),
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Height of the strip under each page: the page number, or the finish pill.
const double _footer = 48;

/// A page's own margins, inside the status and navigation bars.
const double _pageTop = 10;
const double _pageBottom = 4;

/// The page number, on a faint capsule: it can be held.
class _PageNumber extends StatelessWidget {
  const _PageNumber(this.number);

  final int number;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey('mushaf_page_number_$number'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.secondaryNeutral.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text('$number', style: TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.4)),
    );
  }
}

/// The stacked page edges of a mushaf, on the page's outer edge: odd pages sit
/// on the right of a spread, so theirs is on the right.
class _PageEdge extends StatelessWidget {
  const _PageEdge({required this.number, required this.child});

  final int number;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final edge = SizedBox(width: 4, child: CustomPaint(painter: _EdgePainter()));
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (number.isEven) edge,
          Expanded(child: child),
          if (number.isOdd) edge,
        ],
      ),
    );
  }
}

/// A page with the phone on its side: the text fills the width at a large
/// size, between calm margins, and scrolls up and down.
class _WidePage extends StatefulWidget {
  const _WidePage({
    required this.number,
    required this.surah,
    required this.insets,
    required this.textDirection,
    required this.bottomBar,
    required this.lines,
    required this.handle,
    required this.child,
    this.topOf,
    this.finish,
  });

  final int number;
  final SurahInfo surah;
  final EdgeInsets insets;

  /// The app's own direction, for the heading: the mushaf is right to left.
  final TextDirection textDirection;

  /// How tall the bar at the bottom is: the page scrolls clear of it.
  final double bottomBar;

  /// Lines on the page: the two opening ones have fewer, and end after them.
  final int lines;

  /// Makes the heading and the page number something to hold.
  final Widget Function(Widget child) handle;

  /// How far down the page to open it, for the size it is drawn at.
  final double? Function(Size size)? topOf;

  /// In place of the page number.
  final Widget? finish;
  final Widget child;

  @override
  State<_WidePage> createState() => _WidePageState();
}

class _WidePageState extends State<_WidePage> {
  ScrollController? _scroll;

  /// The height of the 15 lines for a text width of 1: just enough that the
  /// width, not the height, sets the font size.
  static const _aspect = 1.85;

  /// Under the top bar, which is as tall: the surah, juz and page.
  static const _heading = 56.0;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final insets = widget.insets;
    final opening = widget.number <= 2;
    return _PageEdge(
      number: widget.number,
      child: LayoutBuilder(
        builder: (context, box) {
          final margin = math.max(box.maxWidth * 0.08, math.max(insets.left, insets.right) + 8);
          final size = Size(box.maxWidth - margin * 2, (box.maxWidth - margin * 2) * _aspect);
          final line = size.height / Mushaf.linesPerPage;
          // Where reading goes on, with a line before it.
          final to = widget.topOf?.call(size);
          final scroll = _scroll ??= ScrollController(
            initialScrollOffset: to == null || to < line * 1.5 ? 0 : _heading + to - line,
          );
          return SingleChildScrollView(
            controller: scroll,
            padding: EdgeInsets.fromLTRB(margin, insets.top, margin, 0),
            child: Column(
              children: [
                SizedBox(
                  height: _heading,
                  child: Directionality(
                    textDirection: widget.textDirection,
                    child: widget.handle(_Heading(widget.number, widget.surah)),
                  ),
                ),
                ClipRect(
                  clipBehavior: opening ? Clip.hardEdge : Clip.none,
                  child: Align(
                    heightFactor: opening ? (widget.lines + 1) / Mushaf.linesPerPage : 1,
                    child: SizedBox.fromSize(
                      size: size,
                      child: Directionality(textDirection: TextDirection.rtl, child: widget.child),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: math.max(widget.bottomBar, insets.bottom + _footer + 12)),
                  child: Padding(
                    padding: EdgeInsets.only(top: 10, bottom: insets.bottom),
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: 1,
                      child: widget.finish ?? widget.handle(_PageNumber(widget.number)),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The surah at one end, the juz and page at the other, over a wide page.
class _Heading extends StatelessWidget {
  const _Heading(this.page, this.surah);

  final int page;
  final SurahInfo surah;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 13, height: 1.3, color: AppColors.textMuted);
    return Row(
      children: [
        Expanded(
          child: Text(
            surah.name(AppLanguage.isArabic(context)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: muted.copyWith(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
        ),
        Text(
          '${LocaleKeys.mushaf.juz.tr(args: ['${juzAt(page)}'])} · ${LocaleKeys.common.page_number.tr(args: ['$page'])}',
          style: muted,
        ),
      ],
    );
  }
}

/// A page with its margins, its page number and the stacked edges of a mushaf.
class _Page extends StatelessWidget {
  const _Page({required this.number, required this.insets, required this.handle, required this.child});

  final int number;
  final EdgeInsets insets;

  /// Makes the page number something to hold, for the page slider.
  final Widget Function(Widget child) handle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _PageEdge(
      number: number,
      child: Padding(
        padding: EdgeInsets.fromLTRB(6, insets.top + _pageTop, 6, insets.bottom + _pageBottom),
        child: Column(
          children: [
            Expanded(
              child: Directionality(textDirection: TextDirection.rtl, child: child),
            ),
            // Room for the page number, or the finish pill in its place.
            SizedBox(
              height: _footer,
              child: Center(child: handle(_PageNumber(number))),
            ),
          ],
        ),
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
