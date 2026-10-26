import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:findipro/models/user_model.dart';
import 'package:findipro/web/marketplace_page.dart';
import 'package:findipro/web/website_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final width in [375.0, 850.0, 1280.0]) {
    testWidgets('website navigation fits $width pixels', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpWidget(MaterialApp(
          home: WebsiteShell(
              index: 0, onDestination: (_) {}, child: const SizedBox())));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.binding.setSurfaceSize(null);
    });
  }
  for (final width in [375.0, 768.0, 1280.0]) {
    testWidgets('marketplace fits a $width pixel browser', (tester) async {
      tester.view.resetPhysicalSize();
      await tester.binding.setSurfaceSize(Size(width, 1100));
      final search = TextEditingController();
      final location = TextEditingController();
      final scroll = ScrollController();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: MarketplacePage(
        providers: const [
          UserModel(
              uid: 'provider',
              name: 'Local professional',
              email: '',
              category: 'Plumbing',
              location: 'Kampala')
        ],
        categories: const ['Plumbing', 'Cleaning'],
        selectedCategory: null,
        countryCode: 'UG',
        locationLabel: 'Approximate area: Kampala',
        searchController: search,
        locationController: location,
        scrollController: scroll,
        loading: false,
        error: false,
        cached: false,
        hasMore: false,
        onSearch: (_) {},
        onLocationSearch: (_) {},
        onCountry: (_) {},
        onCategory: (_) {},
        onLocate: () {},
        onRetry: () {},
        onMore: () {},
        onProvider: (_) {},
      ))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('1 matching providers loaded'), findsOneWidget);
      expect(find.text('The right professional.\nRight where you need them.'),
          findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      search.dispose();
      location.dispose();
      scroll.dispose();
      await tester.binding.setSurfaceSize(null);
    });
  }

  testWidgets('empty state clears visible search and area filters',
      (tester) async {
    final search = TextEditingController(text: 'Nothing matches');
    final location = TextEditingController(text: 'Unknown area');
    final scroll = ScrollController();
    String? query, area;
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MarketplacePage(
      providers: const [],
      categories: const ['Plumbing'],
      selectedCategory: 'Plumbing',
      countryCode: 'UG',
      locationLabel: 'Uganda',
      searchController: search,
      locationController: location,
      scrollController: scroll,
      loading: false,
      error: false,
      cached: false,
      hasMore: false,
      onSearch: (v) => query = v,
      onLocationSearch: (v) => area = v,
      onCountry: (_) {},
      onCategory: (_) {},
      onLocate: () {},
      onRetry: () {},
      onMore: () {},
      onProvider: (_) {},
    ))));
    await tester.ensureVisible(find.text('Clear filters'));
    await tester.tap(find.text('Clear filters'));
    expect(query, '');
    expect(area, '');
    expect(search.text, '');
    expect(location.text, '');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    search.dispose();
    location.dispose();
    scroll.dispose();
    await tester.binding.setSurfaceSize(null);
  });
}
