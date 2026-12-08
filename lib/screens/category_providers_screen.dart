import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../models/user_model.dart';
import '../repositories/user_repository.dart';
import '../services/analytics_service.dart';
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
  final _repo = UserRepository();
  double? _savedLat;
  double? _savedLon;
  String? _savedAddress;
  String get category => widget.category;

  double? get _effectiveLat {
    final pos = CountryDetectionService().currentPosition;
    if (pos != null &&
        LocationService.hasValidCoordinates(pos.latitude, pos.longitude)) {
      return pos.latitude;
    }
    return LocationService.hasValidCoordinates(_savedLat, _savedLon)
        ? _savedLat
        : null;
  }

  double? get _effectiveLon {
    final pos = CountryDetectionService().currentPosition;
    if (pos != null &&
        LocationService.hasValidCoordinates(pos.latitude, pos.longitude)) {
      return pos.longitude;
    }
    return LocationService.hasValidCoordinates(_savedLat, _savedLon)
        ? _savedLon
        : null;
  }

  DiscoveryContext get _currentContext => DiscoveryContext.current(
        fallbackLatitude: _savedLat,
        fallbackLongitude: _savedLon,
      );

  @override
  void initState() {
    super.initState();
    AnalyticsService().logScreenView('category_providers');
    WidgetsBinding.instance.addObserver(this);
    CountryDetectionService().addListener(_countryChanged);
    _discovery = ProviderDiscoveryController(
        context: _currentContext, category: category);
    unawaited(
        CountryDetectionService().detectCountry(requestPermission: false));
    unawaited(_loadSavedLocation());
    _scroll.addListener(() {
      if (_scroll.hasClients && _scroll.position.extentAfter < 500) {
        _discovery.loadNext();
      }
    });
  }

  Future<void> _loadSavedLocation() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final me = await _repo.getUser(uid);
    final hasUserCoords = me != null &&
        LocationService.hasValidCoordinates(me.latitude, me.longitude);
    final hasUserAddress = (me?.location ?? '').trim().isNotEmpty;
    final savedLoc = (hasUserCoords && hasUserAddress)
        ? null
        : await _repo.getSavedClientLocation(uid);
    if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
    final candidateLat = hasUserCoords ? me.latitude : savedLoc?.latitude;
    final candidateLon = hasUserCoords ? me.longitude : savedLoc?.longitude;
    final validCoords =
        LocationService.hasValidCoordinates(candidateLat, candidateLon);
    final candidateAddr =
        hasUserAddress ? me!.location!.trim() : savedLoc?.address;
    setState(() {
      _savedLat = validCoords ? candidateLat : null;
      _savedLon = validCoords ? candidateLon : null;
      _savedAddress =
          (candidateAddr == null || candidateAddr.isEmpty) ? null : candidateAddr;
    });
    final next = _currentContext;
    if (next != _discovery.context) {
      unawaited(_discovery.reload(context: next));
    }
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
    final next = _currentContext;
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

          final effectiveLat = _effectiveLat;
          final effectiveLon = _effectiveLon;

          final providers = LocationService.sortProvidersByDistance(
              rawProviders, CountryDetectionService().currentPosition,
              clientLatitude: effectiveLat,
              clientLongitude: effectiveLon,
              approximateAreas: [
                if (_savedAddress != null) _savedAddress,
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
              final dKm = LocationService.distanceToProviderKm(
                p,
                clientLatitude: effectiveLat,
                clientLongitude: effectiveLon,
              );
              final String? distanceLabel =
                  dKm != null ? LocationService.formatDistance(dKm) : null;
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
                  [
                    p.location ?? 'Location not specified',
                    if (distanceLabel != null) distanceLabel,
                    '${p.rating.toStringAsFixed(1)} ★',
                  ].join(' • '),
                ),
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
