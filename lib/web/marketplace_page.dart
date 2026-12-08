import 'package:flutter/material.dart';
import '../models/user_model.dart';
import '../core/config/country_config.dart';
import '../core/utils/category_icons.dart';
import '../services/location_service.dart';
import '../services/workflow_copy.dart';

/// A responsive website presentation of the existing discovery results.
class MarketplacePage extends StatelessWidget {
  final List<UserModel> providers;
  final List<String> categories;
  final String? selectedCategory;
  final String countryCode, locationLabel;
  final double? clientLatitude, clientLongitude;
  final TextEditingController searchController;
  final TextEditingController locationController;
  final ScrollController scrollController;
  final bool loading, error, cached, hasMore;
  final ValueChanged<String> onSearch, onLocationSearch, onCountry;
  final ValueChanged<String?> onCategory;
  final VoidCallback onLocate, onRetry, onMore;
  final ValueChanged<UserModel> onProvider;
  const MarketplacePage(
      {super.key,
      required this.providers,
      required this.categories,
      required this.selectedCategory,
      required this.countryCode,
      required this.locationLabel,
      this.clientLatitude,
      this.clientLongitude,
      required this.searchController,
      required this.locationController,
      required this.scrollController,
      required this.loading,
      required this.error,
      required this.cached,
      required this.hasMore,
      required this.onSearch,
      required this.onLocationSearch,
      required this.onCountry,
      required this.onCategory,
      required this.onLocate,
      required this.onRetry,
      required this.onMore,
      required this.onProvider});

  Widget _category(BuildContext context, String? category) => ListTile(
      dense: true,
      selected: selectedCategory == category,
      selectedTileColor: const Color(0xFF06B6D4).withAlpha(18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      leading: Icon(
          category == null ? Icons.grid_view_rounded : categoryIcon(category),
          size: 21),
      title:
          Text(category == null ? 'All services' : WorkflowCopy.text(category)),
      onTap: () => onCategory(category));

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, size) {
        final desktop = size.maxWidth >= 950;
        return ColoredBox(
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF111827)
                : const Color(0xFFF4F6F8),
            child: ListView(controller: scrollController, children: [
              Container(
                  color: const Color(0xFF087F96),
                  padding: EdgeInsets.symmetric(
                      horizontal: desktop ? 48 : 20,
                      vertical: desktop ? 48 : 28),
                  child: Center(
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 980),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('LOCAL EXPERTISE. REAL CONNECTIONS.',
                                    style: TextStyle(
                                        color: Color(0xFFB8F0F5),
                                        fontSize: 12,
                                        letterSpacing: 1.8,
                                        fontWeight: FontWeight.w700)),
                                const SizedBox(height: 14),
                                Text(
                                    'The right professional.\nRight where you need them.',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: desktop ? 42 : 29,
                                        height: 1.15,
                                        fontWeight: FontWeight.w800)),
                                const SizedBox(height: 14),
                                const Text(
                                    'Explore local services, compare experience and find help for your next job.',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        height: 1.6)),
                                const SizedBox(height: 24),
                                Material(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 5),
                                        child: TextField(
                                            controller: searchController,
                                            onChanged: onSearch,
                                            style: const TextStyle(
                                                color: Color(0xFF172B3A)),
                                            decoration: InputDecoration(
                                                prefixIcon: const Icon(
                                                    Icons.search,
                                                    color: Color(0xFF087F96)),
                                                hintText:
                                                    'What service are you looking for?',
                                                hintStyle: const TextStyle(
                                                    color: Color(0xFF64748B)),
                                                border: InputBorder.none,
                                                enabledBorder: InputBorder.none,
                                                focusedBorder: InputBorder.none,
                                                filled: false,
                                                suffixIcon: IconButton(
                                                    tooltip: 'Clear search',
                                                    onPressed: () {
                                                      searchController.clear();
                                                      onSearch('');
                                                    },
                                                    icon: const Icon(
                                                        Icons.close,
                                                        color: Color(
                                                            0xFF64748B))))))),
                                const SizedBox(height: 12),
                                Wrap(
                                    spacing: 10,
                                    children: categories
                                        .take(5)
                                        .map((c) => ActionChip(
                                            label: Text(WorkflowCopy.text(c)),
                                            onPressed: () => onCategory(c)))
                                        .toList()),
                              ])))),
              Center(
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1320),
                      child: Padding(
                          padding: EdgeInsets.all(desktop ? 28 : 16),
                          child: Column(children: [
                            Wrap(
                                spacing: 16,
                                runSpacing: 12,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  SizedBox(
                                      width: desktop ? 220 : 260,
                                      child: DropdownButtonFormField<String>(
                                          initialValue: CountryConfig
                                                  .supportedCountries
                                                  .any((c) =>
                                                      c.code == countryCode)
                                              ? countryCode
                                              : '',
                                          key: ValueKey(countryCode),
                                          isExpanded: true,
                                          decoration: const InputDecoration(
                                              labelText: 'Service country',
                                              prefixIcon: Icon(Icons.public)),
                                          items: [
                                            const DropdownMenuItem(
                                                value: '',
                                                child:
                                                    Text('All countries')),
                                            ...CountryConfig.supportedCountries
                                                .map((c) => DropdownMenuItem(
                                                    value: c.code,
                                                    child: Text(c.name)))
                                          ],
                                          onChanged: (v) {
                                            if (v != null) {
                                              onCountry(v);
                                            }
                                          })),
                                  SizedBox(
                                      width: desktop ? 300 : 260,
                                      child: TextField(
                                          controller: locationController,
                                          onChanged: onLocationSearch,
                                          decoration: const InputDecoration(
                                              labelText: 'City, town or area',
                                              prefixIcon: Icon(Icons
                                                  .location_on_outlined)))),
                                  TextButton.icon(
                                      onPressed: onLocate,
                                      icon: const Icon(Icons.my_location),
                                      label: const Text('Use my location')),
                                  IconButton(
                                      tooltip: 'Refresh providers',
                                      onPressed: onRetry,
                                      icon: const Icon(Icons.refresh)),
                                ]),
                            const SizedBox(height: 12),
                            Align(
                                alignment: Alignment.centerLeft,
                                child: Text(locationLabel,
                                    style:
                                        Theme.of(context).textTheme.bodySmall)),
                            if (cached)
                              const Padding(
                                  padding: EdgeInsets.only(top: 8),
                                  child: Text(
                                      'Offline or reconnecting: showing saved results. Availability may have changed.')),
                            const SizedBox(height: 28),
                            Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (desktop) ...[
                                    SizedBox(
                                        width: 235,
                                        child: Card(
                                            margin: EdgeInsets.zero,
                                            child: Padding(
                                                padding:
                                                    const EdgeInsets.all(12),
                                                child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      const Padding(
                                                          padding:
                                                              EdgeInsets.all(
                                                                  12),
                                                          child: Text(
                                                              'Browse services',
                                                              style: TextStyle(
                                                                  fontSize: 18,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700))),
                                                      _category(context, null),
                                                      ...categories.map((c) =>
                                                          _category(
                                                              context, c)),
                                                    ])))),
                                    const SizedBox(width: 24)
                                  ],
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        if (!desktop) ...[
                                          Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              children: [
                                                ChoiceChip(
                                                    label: const Text(
                                                        'All services'),
                                                    selected:
                                                        selectedCategory ==
                                                            null,
                                                    onSelected: (_) =>
                                                        onCategory(null)),
                                                ...categories.map((c) =>
                                                    ChoiceChip(
                                                        label: Text(
                                                            WorkflowCopy.text(
                                                                c)),
                                                        selected:
                                                            selectedCategory ==
                                                                c,
                                                        onSelected: (_) =>
                                                            onCategory(c))),
                                              ]),
                                          const SizedBox(height: 20)
                                        ],
                                        Text(
                                            selectedCategory == null
                                                ? 'Discover service providers'
                                                : WorkflowCopy.text(
                                                    selectedCategory!),
                                            style: Theme.of(context)
                                                .textTheme
                                                .headlineSmall
                                                ?.copyWith(
                                                    fontWeight:
                                                        FontWeight.w800)),
                                        const SizedBox(height: 6),
                                        Text(
                                            '${providers.length} matching providers loaded',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall),
                                        const SizedBox(height: 20),
                                        if (loading)
                                          const Center(
                                              child: Padding(
                                                  padding: EdgeInsets.all(48),
                                                  child:
                                                      CircularProgressIndicator()))
                                        else if (error)
                                          _message(
                                              'Providers could not be loaded. Please check your connection.',
                                              'Try again',
                                              onRetry)
                                        else if (providers.isEmpty)
                                          _message(
                                              countryCode.isEmpty
                                                  ? 'No providers match this search. Try another service or area.'
                                                  : 'No providers match this search in the selected country. Try another service or area.',
                                              'Clear filters', () {
                                            searchController.clear();
                                            onSearch('');
                                            onCategory(null);
                                            locationController.clear();
                                            onLocationSearch('');
                                          })
                                        else
                                          LayoutBuilder(
                                              builder: (context, grid) {
                                            final columns = grid.maxWidth >= 900
                                                ? 3
                                                : grid.maxWidth >= 560
                                                    ? 2
                                                    : 1;
                                            return GridView.builder(
                                                shrinkWrap: true,
                                                physics:
                                                    const NeverScrollableScrollPhysics(),
                                                itemCount: providers.length,
                                                gridDelegate:
                                                    SliverGridDelegateWithFixedCrossAxisCount(
                                                        crossAxisCount: columns,
                                                        mainAxisExtent: 330,
                                                        mainAxisSpacing: 18,
                                                        crossAxisSpacing: 18),
                                                itemBuilder: (_, i) =>
                                                    _provider(
                                                        context, providers[i]));
                                          }),
                                        if (hasMore)
                                          Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 24),
                                              child: Center(
                                                  child: OutlinedButton(
                                                      onPressed: onMore,
                                                      child: const Text(
                                                          'Load more providers')))),
                                      ])),
                                ]),
                            const SizedBox(height: 48),
                            const Divider(),
                            const SizedBox(height: 18),
                            const Text('FindiPro · Find local expertise',
                                textAlign: TextAlign.center),
                            const SizedBox(height: 8),
                            const Text(
                                'Review experience, confirm the scope and agree the details before work begins.',
                                textAlign: TextAlign.center),
                            const SizedBox(height: 24),
                          ])))),
            ]));
      });

  Widget _message(String text, String action, VoidCallback callback) => Card(
      child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(children: [
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: callback, child: Text(action))
          ])));

  Widget _provider(BuildContext context, UserModel p) {
    final photo = p.images.isNotEmpty ? p.images.first : p.photoUrl;
    final dKm = LocationService.distanceToProviderKm(
      p,
      clientLatitude: clientLatitude,
      clientLongitude: clientLongitude,
    );
    final String? distanceText =
        dKm != null ? LocationService.formatDistance(dKm) : null;
    final locationDisplay = distanceText != null
        ? '${p.location ?? 'Location not specified'} · $distanceText'
        : (p.location ?? 'View service areas');
    return Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: () => onProvider(p),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  height: 155,
                  width: double.infinity,
                  child: photo == null || photo.isEmpty
                      ? _placeholder(p)
                      : Image.network(photo,
                          fit: BoxFit.cover,
                          cacheWidth: 600,
                          errorBuilder: (_, __, ___) => _placeholder(p))),
              Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            WorkflowCopy.text(p.category ?? 'Service provider'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Color(0xFF0891B2),
                                fontSize: 12,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 7),
                        Row(children: [
                          Expanded(
                              child: Text(p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700))),
                          if (p.isVerifiedBadge)
                            const Icon(Icons.verified,
                                color: Color(0xFF0891B2), size: 18)
                        ]),
                        const SizedBox(height: 7),
                        Text(locationDisplay,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height: 12),
                        Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                const Icon(Icons.star_rounded,
                                    color: Color(0xFFF59E0B), size: 18),
                                Text(
                                    ' ${p.rating.toStringAsFixed(1)} (${p.reviewCount})')
                              ]),
                              const Text('View profile',
                                  style: TextStyle(
                                      color: Color(0xFF0891B2),
                                      fontWeight: FontWeight.w600))
                            ]),
                      ])),
            ])));
  }

  Widget _placeholder(UserModel p) => ColoredBox(
      color: const Color(0xFFE4F3F5),
      child: Center(
          child: Icon(categoryIcon(p.category ?? ''),
              size: 54, color: const Color(0xFF087F96))));
}
