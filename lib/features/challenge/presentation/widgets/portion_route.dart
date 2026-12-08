import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/quran_data.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/locale_keys.g.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../domain/entities/day_portion.dart';

/// Where the day's reading starts and where it ends, like two stops on a
/// route: the surah, and its page at the side.
class PortionRoute extends StatelessWidget {
  final DayPortion portion;

  const PortionRoute({super.key, required this.portion});

  @override
  Widget build(BuildContext context) {
    final isAr = AppLanguage.isArabic(context);
    return Column(
      children: [
        _stop(
          isAr,
          QuranData.surahAtTopOf(portion.startPage),
          portion.startPage,
          true,
        ),
        _stop(
          isAr,
          QuranData.surahAtPage(portion.endPage),
          portion.endPage,
          false,
        ),
      ],
    );
  }

  Widget _stop(bool isAr, SurahInfo surah, int page, bool start) {
    final line = Container(width: 2, color: AppColors.secondaryNeutral);
    final name = surah.name(isAr);
    return Semantics(
      label:
          '${(start ? LocaleKeys.common.from : LocaleKeys.common.to).tr()} '
          '$name, ${LocaleKeys.common.page_number.tr(args: ['$page'])}',
      excludeSemantics: true,
      child: IntrinsicHeight(
        child: Row(
          children: [
            SizedBox(
              width: 14,
              child: Column(
                children: [
                  Expanded(child: start ? const SizedBox() : line),
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: start ? null : AppColors.dustyGreenDark,
                      border: Border.all(
                        color: AppColors.dustyGreenDark,
                        width: 2.5,
                      ),
                    ),
                  ),
                  Expanded(child: start ? line : const SizedBox()),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                // A long name shrinks rather than wraps.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    name,
                    style: isAr
                        ? AppTypography.arabicSurahTitle(AppColors.ink, 24)
                        : const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            color: AppColors.signalBlack,
                            height: 1.25,
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              LocaleKeys.common.page_number.tr(args: ['$page']),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.dustyGreenDark,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
