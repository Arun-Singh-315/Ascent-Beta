import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/thought_wall/thought_wall_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  test(
    'quick categories persist including an intentionally empty list',
    () async {
      SharedPreferences.setMockInitialValues({
        'feature_guide_v1_Thought Wall': true,
      });
      final prefs = await SharedPreferences.getInstance();
      ProviderContainer create() => ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      var container = create();
      await container
          .read(thoughtCategoryShortcutsProvider.notifier)
          .toggle('bugs');
      await container
          .read(thoughtCategoryShortcutsProvider.notifier)
          .toggle('suggestions');
      container.dispose();
      container = create();
      expect(container.read(thoughtCategoryShortcutsProvider), isEmpty);
      await container
          .read(thoughtCategoryShortcutsProvider.notifier)
          .toggle('general');
      expect(prefs.getStringList(thoughtCategoryShortcutsKey), ['general']);
      container.dispose();
    },
  );
}
