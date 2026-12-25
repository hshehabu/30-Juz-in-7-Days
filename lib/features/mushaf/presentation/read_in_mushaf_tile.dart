import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/quran_data.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/locale_keys.g.dart';
import '../../../core/theme/app_colors.dart';
import '../../challenge/domain/entities/day_portion.dart';
import '../data/mushaf.dart';
import 'mushaf_page_view.dart';

/// Where the mushaf opens for a day: its first unread page; its last page
/// once all is read but the day isn't finished; its start when finished.
int resumePage(DayPortion portion) {
  if (portion.isCompleted) return portion.startPage;
  if (portion.pagesLeft == 0) return portion.endPage;
  return portion.continueFromPage ?? portion.startPage;
}

/// The exact place a day's reading goes on: its page, and the ayah when that
/// is not simply the first on the page: after the one stopped at, or where a
/// reading starts partway down (Friday's Al-Kahf).
({int page, int? ayah}) readingPlace(Mushaf? mushaf, DayPortion portion) {
  final page = resumePage(portion);
  final start = page == portion.startPage ? portion.startAyah : null;
  final stop = portion.stopPage == page ? portion.validStop : null;
  final next = stop == null ? null : mushaf?.ayahAfter(page, stop);
  if (next == null) return (page: page, ayah: start);
  return (page: page, ayah: start != null && start > next ? start : next);
}

/// The ayah a day's reading goes on from, by name: "An-Naml 5".
String? readingPlaceName(Mushaf mushaf, DayPortion portion, {required bool isAr}) {
  final (:page, :ayah) = readingPlace(mushaf, portion);
  final at = ayah ?? mushaf.ayahsOn(page).firstOrNull;
  return at == null ? null : '${QuranData.surah(AyahKey(at).surah).name(isAr)} ${AyahKey(at).ayah}';
}

/// "Read in the mushaf": a soft tile on the day's card, with the first words
/// of where the reading continues, in the mushaf's own script.
class ReadInMushafTile extends ConsumerWidget {
  const ReadInMushafTile({super.key, required this.portion, required this.onTap});

  final DayPortion portion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final mushaf = ref.watch(mushafProvider).whenOrNull(data: (m) => m);
    // Partway down a page: the ayah to read from, by name and first words.
    final (:page, ayah: next) = readingPlace(mushaf, portion);
    final started = portion.pagesReadHere > 0 || portion.validStop != null;
    final preview = mushaf?.opening(page, from: next);
    final subtitle = portion.isCompleted
        ? LocaleKeys.mushaf.reread.tr()
        : next != null
        ? (started ? LocaleKeys.mushaf.continue_ayah : LocaleKeys.mushaf.start_ayah).tr(
            args: [
              '${QuranData.surah(AyahKey(next).surah).name(AppLanguage.isArabic(context))} ${AyahKey(next).ayah}',
              '$page',
            ],
          )
        : started
        ? LocaleKeys.mushaf.continue_page.tr(args: ['$page'])
        : LocaleKeys.mushaf.start_page.tr(args: ['$page']);
    final radius = BorderRadius.circular(AppColors.listRadius);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('read_in_mushaf'),
        onTap: onTap,
        borderRadius: radius,
        child: Ink(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(gradient: AppColors.softGradient, borderRadius: radius),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: AppColors.paper, shape: BoxShape.circle),
                    child: Icon(Icons.auto_stories_rounded, size: 19, color: AppColors.dustyGreenDark),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          LocaleKeys.mushaf.read.tr(),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: AppColors.dustyGreenDark,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
              // A glimpse of the page: its first words, fading out.
              if (preview != null && preview.isNotEmpty) ...[
                const SizedBox(height: 8),
                ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => const LinearGradient(
                    begin: Alignment.centerRight,
                    end: Alignment.centerLeft,
                    colors: [Colors.black, Colors.black, Colors.transparent],
                    stops: [0, 0.55, 1],
                  ).createShader(rect),
                  child: Text(
                    preview,
                    // The whole words that fit: unwrapped, a longer line would
                    // lose its beginning.
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontFamily: MushafFonts.hafs, fontSize: 22, height: 1.7, color: MushafColors.ink),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
