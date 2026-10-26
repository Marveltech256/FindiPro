import 'dart:async';
import 'package:flutter/material.dart';
import '../models/user_model.dart';
import '../services/provider_discovery_controller.dart';
import '../services/country_detection_service.dart';
import '../services/location_service.dart';
import 'provider/provider_detail_screen.dart';

class CategoryProvidersScreen extends StatefulWidget {
  final String category;

  const CategoryProvidersScreen({super.key, required this.category});

  @override
  State<CategoryProvidersScreen> createState() =>
      _CategoryProvidersScreenState();
}

class _CategoryProvidersScreenState extends State<CategoryProvidersScreen>
    with WidgetsBindingObserver {
  late final ProviderDiscoveryController _discovery;
  final _scroll = ScrollController();
  String get category => widget.category;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CountryDetectionService().addListener(_countryChanged);
    _discovery = ProviderDiscoveryController(
        context: DiscoveryContext.current(), category: category);
    unawaited(
        CountryDetectionService().detectCountry(requestPermission: false));
    _scroll.addListener(() {
      if (_scroll.hasClients && _scroll.position.extentAfter < 500) {
        _discovery.loadNext();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CountryDetectionService().removeListener(_countryChanged);
    _discovery.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _countryChanged() {
    if (!mounted || CountryDetectionService().isDetecting) return;
    final next = DiscoveryContext.current();
    if (next != _discovery.context) unawaited(_discovery.reload(context: next));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(CountryDetectionService()
          .detectCountry(forceRefresh: true, requestPermission: false));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(category)),
      body: StreamBuilder<List<UserModel>>(
        stream: _discovery.stream,
        builder: (context, s) {
          if (s.hasError) {
            return const Center(child: Text('Unable to load providers.'));
          }
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final targetKey =
              category.toLowerCase().replaceAll(RegExp(r'[\s_&/\\-]'), '');
          final rawProviders = s.data!.where((p) {
            final catKey = (p.category ?? '')
                .toLowerCase()
                .replaceAll(RegExp(r'[\s_&/\\-]'), '');
            return catKey == targetKey ||
                (catKey.isNotEmpty &&
                    targetKey.isNotEmpty &&
                    (catKey.contains(targetKey) || targetKey.contains(catKey)));
          }).toList();

          if (rawProviders.isEmpty) {
            return Center(
                child: Text('No approved providers found for $category.'));
          }

          final providers = LocationService.sortProvidersByDistance(
              rawProviders, CountryDetectionService().currentPosition,
              approximateAreas: [
                _discovery.context.city,
                _discovery.context.region,
                _discovery.context.neighborhood
              ].whereType<String>().toList());

          return ListView.separated(
            controller: _scroll,
            padding: const EdgeInsets.all(16),
            itemCount: providers.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final p = providers[i];
              return ListTile(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18)),
                leading: CircleAvatar(
                  backgroundImage:
                      p.photoUrl == null ? null : NetworkImage(p.photoUrl!),
                  child: p.photoUrl == null ? const Icon(Icons.person) : null,
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.businessName?.isNotEmpty == true
                            ? p.businessName!
                            : p.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (p.isPremiumBadge)
                      const Icon(Icons.stars,
                          color: Color(0xFFD97706), size: 18)
                    else if (p.isVerifiedBadge)
                      const Icon(Icons.verified, color: Colors.blue, size: 18),
                  ],
                ),
                subtitle: Text(
                    '${p.location ?? 'Location not specified'} • ${p.rating.toStringAsFixed(1)} ★'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => ProviderDetailScreen(provider: p)),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
