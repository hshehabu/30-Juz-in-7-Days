import 'package:flutter_test/flutter_test.dart';
import 'package:thirty_juz_in_7_days/features/challenge/presentation/widgets/challenge_completed_sheet.dart';
import 'test_helper.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initTestLocalization();
  });

  testWidgets('Completion sheet offers Share when a handler is provided', (
    tester,
  ) async {
    var shared = false;
    await tester.pumpWidget(
      wrapWithLocalization(
        ChallengeCompletedSheet(
          onStartAnother: () {},
          onDismiss: () {},
          onShare: () => shared = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    expect(shared, isTrue);
  });
}
