import 'dart:async';
import '../core/config/marketplace_capabilities.dart';
import 'account_snapshot_store.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../core/config/backend_capabilities.dart';
import '../models/user_model.dart';
import '../repositories/user_repository.dart';
import 'discovery_policy.dart';
import 'country_detection_service.dart';
import 'report_service.dart';
import 'review_eligibility.dart';

class DiscoveryContext {
  final String countryCode;
  final double? latitude;
  final double? longitude;
  final String? city;
  final String? region;
  final String? district;
  final String? neighborhood;
  final bool trustedArea;
  final bool restrictToCountry;
  const DiscoveryContext(this.countryCode,
      {this.latitude,
      this.longitude,
      this.city,
      this.region,
      this.district,
      this.neighborhood,
      this.trustedArea = false,
      this.restrictToCountry = false});
  factory DiscoveryContext.current({
    double? fallbackLatitude,
    double? fallbackLongitude,
  }) {
    final service = CountryDetectionService();
    final signal = service.latestSignal;
    final position = service.currentPosition;
    return DiscoveryContext(service.detectedCountryCode,
        latitude: position?.latitude ?? fallbackLatitude,
        longitude: position?.longitude ?? fallbackLongitude,
        city: signal?.city,
        region: signal?.region,
        district: signal?.district,
        neighborhood: signal?.neighborhood,
        trustedArea: signal?.source == DetectionSource.gps && position != null);
  }
  @override
  bool operator ==(Object other) =>
      other is DiscoveryContext &&
      countryCode == other.countryCode &&
      latitude == other.latitude &&
      longitude == other.longitude &&
      city == other.city &&
      region == other.region &&
      district == other.district &&
      neighborhood == other.neighborhood &&
      trustedArea == other.trustedArea &&
      restrictToCountry == other.restrictToCountry;
  @override
  int get hashCode => Object.hash(countryCode, latitude, longitude, city,
      region, neighborhood, trustedArea, district, restrictToCountry);
}

/// Owns one subscription/page sequence. Widget rebuilds never restart queries.
class ProviderDiscoveryController {
  final UserRepository repository;
  final bool secureBackend;
  final String? category;
  final int pageSize;
  DiscoveryContext context;
  late final StreamController<List<UserModel>> _output;
  StreamSubscription<List<UserModel>>? _legacy;
  StreamSubscription<void>? _providerChanges;
  Timer? _refreshTimer;
  final List<UserModel> _providers = [];
  String? _cursor;
  int _generation = 0;
  bool _loading = false;
  bool _disposed = false;
  bool showingCached = false;
  bool get hasMore => _cursor != null;
  String get _cacheActor => Firebase.apps.isEmpty
      ? 'guest'
      : FirebaseAuth.instance.currentUser?.uid ?? 'guest';
  Set<String> _blocked = {};
  Stream<List<UserModel>> get stream => _output.stream;

  ProviderDiscoveryController(
      {UserRepository? repository,
      required this.context,
      this.category,
      this.pageSize = 50,
      bool? secureBackend})
      : repository = repository ?? UserRepository(),
        secureBackend = secureBackend ?? BackendCapabilities.secureBackend {
    _output = StreamController<List<UserModel>>(onListen: () {
      _providerChanges = UserRepository.providerChanges.listen((_) {
        if (!_disposed) unawaited(reload(silent: true));
      });
      // Legacy discovery already subscribes to both realtime tables. RPC-based
      // discovery has no subscription, so refresh it while the screen is open.
      if (this.secureBackend || MarketplaceCapabilities.workflows) {
        _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
          if (!_disposed && !_loading) unawaited(reload(silent: true));
        });
      }
      unawaited(reload());
    }, onCancel: () async {
      _refreshTimer?.cancel();
      await _providerChanges?.cancel();
      await _legacy?.cancel();
    });
    ReportService().addListener(_blocksChanged);
  }
  void _blocksChanged() {
    if (!_disposed && _output.hasListener) unawaited(reload());
  }

  Future<void> reload({DiscoveryContext? context, bool silent = false}) async {
    if (_disposed) return;
    final changedContext = context != null && context != this.context;
    if (context != null) this.context = context;
    final generation = ++_generation;
    showingCached = false;
    _providers.clear();
    _cursor = null;
    _loading = false;
    if (!silent || changedContext) {
      _output
          .add([]); // Never keep the previous country visible during refresh.
    }
    await _legacy?.cancel();
    if (_disposed || generation != _generation) return;
    try {
      _blocked = await ReportService().getBlockedUserIds();
    } catch (error, stack) {
      if (!_disposed && generation == _generation) {
        _output.addError(error, stack);
      }
      return;
    }
    if (_disposed || generation != _generation) return;
    if (secureBackend || MarketplaceCapabilities.workflows) {
      await _load(generation);
    } else {
      _legacy =
          repository.getProvidersStream(forceRefresh: true).listen((items) {
        if (!_disposed && generation == _generation) {
          _output.add(_filter(items));
        }
      }, onError: (Object error, StackTrace stack) {
        if (!_disposed && generation == _generation) {
          _output.addError(error, stack);
        }
      });
    }
  }

  List<UserModel> _filter(List<UserModel> items) => items.where((provider) {
        if (_blocked.contains(ReviewEligibility.canonical(provider.uid))) {
          return false;
        }
        String normal(String value) =>
            value.toLowerCase().replaceAll(RegExp(r'[\s_&/\\-]'), '');
        final catNorm = normal(provider.category ?? '');
        final targetNorm = category == null ? '' : normal(category!);
        final matches = category == null ||
            catNorm.contains(targetNorm) ||
            (catNorm.isNotEmpty &&
                targetNorm.isNotEmpty &&
                targetNorm.contains(catNorm));
        return matches &&
            DiscoveryPolicy.includes(provider,
                countryCode: context.countryCode,
                latitude: context.latitude,
                longitude: context.longitude,
                city: context.city,
                region: context.region,
                district: context.district,
                neighborhood: context.neighborhood,
                trustedArea: context.trustedArea,
                restrictToCountry: context.restrictToCountry);
      }).toList();
  Future<void> loadNext() async {
    if ((!secureBackend && !MarketplaceCapabilities.workflows) ||
        _loading ||
        _cursor == null ||
        _disposed) {
      return;
    }
    await _load(_generation);
  }

  /// Loads remaining pages when client-side search/filter needs full coverage.
  Future<void> ensureAllLoaded({int maxPages = 20}) async {
    if ((!secureBackend && !MarketplaceCapabilities.workflows) || _disposed) {
      return;
    }
    final generation = _generation;
    var loadedPages = 0;
    while (!_disposed &&
        generation == _generation &&
        _cursor != null &&
        loadedPages < maxPages) {
      if (_loading) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        continue;
      }
      await _load(generation);
      loadedPages++;
    }
  }

  String get _cacheScope =>
      'discovery:${context.restrictToCountry ? context.countryCode : 'ALL'}:${category ?? ''}';

  Future<void> _load(int generation) async {
    _loading = true;
    try {
      final page = await repository.getProvidersPage(
          countryCode: context.countryCode,
          latitude: context.latitude,
          longitude: context.longitude,
          afterId: _cursor,
          limit: pageSize,
          category: category,
          marketplace: MarketplaceCapabilities.workflows,
          restrictToCountry: context.restrictToCountry,
          city: context.city,
          region: context.region,
          district: context.district,
          neighborhood: context.neighborhood);
      if (_disposed || generation != _generation) return;
      final seen = _providers.map((p) => p.uid).toSet();
      _providers.addAll(page.providers.where((p) => seen.add(p.uid)));
      if (page.nextCursor != null && page.nextCursor == _cursor) {
        throw StateError('Discovery cursor did not advance.');
      }
      _cursor = page.nextCursor;
      showingCached = false;
      _output.add(_filter(_providers));
      if (MarketplaceCapabilities.workflows) {
        final publicRows = _providers
            .take(100)
            .map((p) => p.toMap()
              ..removeWhere((k, v) =>
                  ['email', 'phone', 'firebase_uid', 'is_admin'].contains(k)))
            .toList();
        try {
          await AccountSnapshotStore().save(_cacheActor, _cacheScope, publicRows);
        } catch (_) {/* Cache failure does not undo a successful read. */}
      }
    } catch (error, stack) {
      if (!_disposed && generation == _generation) {
        final saved = MarketplaceCapabilities.workflows && error is! StateError
            ? await AccountSnapshotStore().load(_cacheActor, _cacheScope)
            : null;
        if (!_disposed && generation == _generation) {
          if (saved is List) {
            showingCached = true;
            _output.add(_filter(saved
                .map((r) => UserModel.fromMap(Map<String, dynamic>.from(r)))
                .toList()));
          } else {
            _output.addError(error, stack);
          }
        }
      }
    } finally {
      if (generation == _generation) _loading = false;
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _refreshTimer?.cancel();
    await _providerChanges?.cancel();
    ReportService().removeListener(_blocksChanged);
    _generation++;
    await _legacy?.cancel();
    // Closing an unlistened single-subscription stream need not block disposal.
    unawaited(_output.close());
  }
}
