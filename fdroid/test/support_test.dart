import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:original_bible/core/review_prompt_service.dart';
import 'package:original_bible/core/support_service.dart';

import 'support/fake_support_store.dart';

/// F-Droid build: the tip jar and the store review prompt are compiled in,
/// but their plugins are not, so both must stay inert.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('the F-Droid build never offers a tip', () async {
    final store = FakeSupportStore();
    final service = SupportService(purchasePlatform: store);
    addTearDown(service.dispose);

    await service.load();

    expect(store.available, isFalse);
    expect(service.state.hasProducts, isFalse);
    expect(service.state.thanked, isFalse);
    expect(service.state.buying, isFalse);
    expect(service.state.error, isNotNull);
  });

  test('the F-Droid build never starts a purchase', () async {
    final store = FakeSupportStore();
    final service = SupportService(purchasePlatform: store);
    addTearDown(service.dispose);

    await service.load();
    await service.buy(SupportTier.small);

    expect(store.buyCalls, 0);
    expect(service.state.thanked, isFalse);
  });

  test('the F-Droid build never asks for a store review', () async {
    expect(await ReviewPromptService.record(ReviewMoment.peak), isFalse);
  });
}
