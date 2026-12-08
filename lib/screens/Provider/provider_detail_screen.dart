import '../../models/provider_trust.dart';
import '../../repositories/provider_trust_repository.dart';
import '../../services/report_service.dart';
import '../../core/widgets/provider_trust_card.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../core/utils/uuid_utils.dart';
import '../../core/widgets/report_dialog.dart';
import '../../models/review_model.dart';
import '../../models/service_model.dart';
import '../../models/user_model.dart';
import '../../repositories/booking_repository.dart';
import '../../repositories/review_repository.dart';
import '../../repositories/service_repository.dart';
import '../../repositories/user_repository.dart';
import '../../services/analytics_service.dart';
import '../../services/app_share_service.dart';
import '../../services/presence_service.dart';
import '../../services/service_reminder_service.dart';
import '../auth/login_screen.dart';
import '../chat_screen.dart';
import '../hire/request_hire_screen.dart';
import '../profile/edit_profile_screen.dart';
import '../quotation/request_quotation_screen.dart';
import 'write_review_screen.dart';

class ProviderDetailScreen extends StatefulWidget {
  final UserModel provider;

  const ProviderDetailScreen({super.key, required this.provider});

  @override
  State<ProviderDetailScreen> createState() => _ProviderDetailScreenState();
}

class _ProviderDetailScreenState extends State<ProviderDetailScreen> {
  bool _isSaved = false;
  final _reviewRepo = ReviewRepository();
  ProviderTrust _trust = const ProviderTrust();
  final _bookingRepo = BookingRepository();
  final _serviceRepo = ServiceRepository();
  final _userRepo = UserRepository();
  late UserModel _currentProvider;

  List<ReviewModel> _reviews = [];
  List<ServiceModel> _services = [];
  double _avgRating = 0.0;
  int _reviewCount = 0;
  bool _loadingReviews = true;
  bool _loadingServices = true;

  @override
  void initState() {
    super.initState();
    _currentProvider = widget.provider;
    AnalyticsService().logScreenView('provider_detail');
    if (!_isSelf) {
      AnalyticsService().logProviderView(
        providerId: widget.provider.uid,
        providerName: widget.provider.name,
        category: widget.provider.category,
      );
    }
    _refreshProviderData();
    _loadReviews();
    _loadTrust();
    _loadServices();

    // Record viewed provider service for 24-hour pickup reminder
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isSelf && mounted) {
        ServiceReminderService().recordServiceViewed(
          providerId: widget.provider.uid,
          providerName: widget.provider.name,
          category: widget.provider.category ?? 'Service',
        );
      }
    });
  }

  Future<void> _refreshProviderData() async {
    try {
      final fresh =
          await _userRepo.getUser(widget.provider.uid, forceRefresh: true);
      if (fresh != null && mounted) {
        setState(() {
          _currentProvider = fresh;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadServices() async {
    try {
      final list = await _serviceRepo.getProviderServices(widget.provider);
      if (mounted) {
        setState(() {
          _services = list;
          _loadingServices = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingServices = false;
        });
      }
    }
  }

  bool get _isSelf {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return false;
    final currentUid = currentUser.uid.trim().toLowerCase();
    final providerUid = widget.provider.uid.trim().toLowerCase();
    if (currentUid.isNotEmpty &&
        providerUid.isNotEmpty &&
        currentUid == providerUid) {
      return true;
    }
    final convertedCurrent =
        UuidUtils.firebaseUidToUuid(currentUser.uid).trim().toLowerCase();
    final convertedProvider =
        UuidUtils.firebaseUidToUuid(widget.provider.uid).trim().toLowerCase();
    if (convertedCurrent == convertedProvider) return true;
    if (convertedCurrent == providerUid || currentUid == convertedProvider) {
      return true;
    }

    final currentEmail = (currentUser.email ?? '').trim().toLowerCase();
    final providerEmail = widget.provider.email.trim().toLowerCase();
    if (currentEmail.isNotEmpty &&
        providerEmail.isNotEmpty &&
        currentEmail == providerEmail) {
      return true;
    }
    return false;
  }

  Future<void> _loadTrust() async {
    final evidence =
        await ProviderTrustRepository().getSummary(widget.provider.uid);
    if (mounted) setState(() => _trust = evidence);
  }

  Future<bool> _canContact() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return false;
    try {
      if (await ReportService()
          .isUserBlocked(userId: uid, otherUserId: widget.provider.uid)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Contact is unavailable between these accounts.')));
        }
        return false;
      }
      return mounted;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Could not check contact permissions. Please retry.')));
      }
      return false;
    }
  }

  Future<void> _blockProvider(bool block) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || _isSelf) return;
    final success = block
        ? await ReportService()
            .blockUser(userId: uid, blockedUserId: widget.provider.uid)
        : await ReportService()
            .unblockUser(userId: uid, blockedUserId: widget.provider.uid);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(success
              ? (block
                  ? 'Provider blocked. Existing history remains available.'
                  : 'Your block was removed.')
              : 'Could not update blocking. Please retry.')));
    }
  }

  Future<void> _loadReviews() async {
    if (mounted) setState(() => _loadingReviews = true);
    try {
      final list = await _reviewRepo.getProviderReviews(widget.provider.uid);
      double avg = 0.0;
      if (list.isNotEmpty) {
        double sum = 0;
        for (final r in list) {
          sum += r.rating;
        }
        avg = double.parse((sum / list.length).toStringAsFixed(1));
      }
      if (mounted) {
        setState(() {
          _reviews = list;
          _avgRating = avg;
          _reviewCount = list.length;
          _loadingReviews = false;
        });
      }
    } catch (e) {
      debugPrint('>>> [ProviderDetailScreen._loadReviews] error: $e');
      if (mounted) {
        setState(() {
          _reviews = [];
          _avgRating = 0.0;
          _reviewCount = 0;
          _loadingReviews = false;
        });
      }
    }
  }

  void _toggleSaved() {
    setState(() {
      _isSaved = !_isSaved;
    });
  }

  void _onMessage() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Please log in to message this service provider.')),
      );
      Navigator.push(
          context, MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }

    // Self-message guard (UI layer; repository layer also enforces this)
    if (_isSelf) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You cannot message yourself.')),
      );
      return;
    }

    if (!await _canContact() || !mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          currentUserId: user.uid,
          otherUserId: widget.provider.uid,
          otherUserName: widget.provider.name,
          otherUserPhotoUrl: widget.provider.photoUrl,
        ),
      ),
    );
  }

  void _onHire() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please log in to request this service.')),
      );
      Navigator.push(
          context, MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }

    // Self-hire guard (UI layer; repository layer also enforces this)
    if (_isSelf) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You cannot hire yourself.')),
      );
      return;
    }

    if (!await _canContact() || !mounted) return;
    final res = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RequestHireScreen(provider: widget.provider),
      ),
    );
    if (res == true) {
      ServiceReminderService()
          .recordServiceBooked(providerId: widget.provider.uid);
      _loadReviews();
    }
  }

  void _onRequestQuotation() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please log in to request a quotation.')),
      );
      Navigator.push(
          context, MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }

    if (_isSelf) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content:
                Text('You cannot request a quotation from your own account.')),
      );
      return;
    }

    if (!await _canContact() || !mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RequestQuotationScreen(provider: widget.provider),
      ),
    );
  }

  void _onReview() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please log in to write a review.')),
      );
      Navigator.push(
          context, MaterialPageRoute(builder: (_) => const LoginScreen()));
      return;
    }

    // Self-review guard
    if (_isSelf) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You cannot review your own service.')),
      );
      return;
    }

    String? targetJobId, targetBookingId, targetHireRequestId;
    try {
      final requests = await _bookingRepo.getClientRequests(user.uid);
      final providerUuid = UuidUtils.firebaseUidToUuid(widget.provider.uid);
      for (final request in requests) {
        if (request['status'] != 'completed' ||
            request['provider_id'] != providerUuid &&
                !(request['provider_ids'] is List &&
                    (request['provider_ids'] as List).contains(providerUuid))) {
          continue;
        }
        final source = request['source_table'];
        final id = request['id']?.toString();
        if (id == null || !UuidUtils.isValidUuid(id)) continue;
        if (await _reviewRepo.hasReviewed(
            customerId: user.uid,
            jobId: source == 'jobs' ? id : null,
            bookingId: source == 'bookings' ? id : null,
            hireRequestId: source == 'hire_requests' ? id : null)) {
          continue;
        }
        targetJobId = source == 'jobs' ? id : null;
        targetBookingId = source == 'bookings' ? id : null;
        targetHireRequestId = source == 'hire_requests' ? id : null;
        break;
      }
      if (targetJobId == null &&
          targetBookingId == null &&
          targetHireRequestId == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Reviews are available after a completed service that you have not reviewed yet.')));
        }
        return;
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Could not verify review eligibility. Please retry.')));
      }
      return;
    }

    if (mounted) {
      final res = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => WriteReviewScreen(
            provider: widget.provider,
            jobId: targetJobId,
            bookingId: targetBookingId,
            hireRequestId: targetHireRequestId,
          ),
        ),
      );
      if (res == true) {
        await _loadReviews();
        await _loadTrust();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            backgroundColor: const Color(0xFF0F172A),
            actions: [
              IconButton(
                tooltip: 'Share provider',
                onPressed: () =>
                    AppShareService().shareProvider(_currentProvider),
                icon: const Icon(
                  Icons.share_outlined,
                  color: Colors.white,
                ),
              ),
              IconButton(
                onPressed: _toggleSaved,
                icon: Icon(
                  _isSaved ? Icons.favorite : Icons.favorite_border,
                  color: Colors.white,
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Colors.white),
                onSelected: (val) {
                  if (val == 'block') {
                    _blockProvider(true);
                    return;
                  }
                  if (val == 'unblock') {
                    _blockProvider(false);
                    return;
                  }
                  if (val == 'dispute') {
                    showReportUserDialog(context,
                        reportedUserId: widget.provider.uid,
                        reportedUserName: widget.provider.name,
                        dispute: true);
                    return;
                  }
                  if (val == 'report') {
                    showReportUserDialog(
                      context,
                      reportedUserId: widget.provider.uid,
                      reportedUserName: widget.provider.name,
                    );
                  }
                },
                itemBuilder: (ctx) => [
                  if (!_isSelf)
                    const PopupMenuItem(
                        value: 'block', child: Text('Block provider')),
                  if (!_isSelf)
                    const PopupMenuItem(
                        value: 'unblock', child: Text('Unblock provider')),
                  if (!_isSelf)
                    const PopupMenuItem(
                        value: 'dispute',
                        child: Text('Open a service dispute')),
                  const PopupMenuItem(
                    value: 'report',
                    child: Row(
                      children: [
                        Icon(Icons.shield_outlined,
                            color: Colors.red, size: 20),
                        SizedBox(width: 8),
                        Text('Report Provider',
                            style: TextStyle(color: Colors.red)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: widget.provider.photoUrl != null &&
                      widget.provider.photoUrl!.isNotEmpty
                  ? Image.network(
                      widget.provider.photoUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _avatar(),
                    )
                  : _avatar(),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.provider.name,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                      if (widget.provider.isPremiumBadge)
                        const Padding(
                          padding: EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.stars,
                            color: Color(0xFFD97706),
                            size: 24,
                          ),
                        )
                      else if (_trust.identity == IdentityReviewState.verified)
                        const Padding(
                          padding: EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.verified,
                            color: Colors.blue,
                            size: 24,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        widget.provider.category ?? 'Service Provider',
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  color: const Color(0xFF06B6D4),
                                ),
                      ),
                      const Spacer(),
                      // Real rating summary
                      if (_loadingReviews) ...[
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator.adaptive(
                              strokeWidth: 2),
                        ),
                      ] else if (_reviewCount > 0) ...[
                        const Icon(Icons.star, color: Colors.amber, size: 20),
                        const SizedBox(width: 4),
                        Text(
                          '$_avgRating',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '($_reviewCount ${_reviewCount == 1 ? 'review' : 'reviews'})',
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withAlpha(153),
                              fontSize: 13),
                        ),
                      ] else ...[
                        Text(
                          'No reviews yet',
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withAlpha(120),
                              fontSize: 13),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          widget.provider.location ?? 'Kampala',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  StreamBuilder<Map<String, dynamic>>(
                    stream:
                        PresenceService().watchPresence(widget.provider.uid),
                    builder: (context, presenceSnap) {
                      final isOnline = presenceSnap.data?['is_online'] == true;
                      final lastSeen =
                          presenceSnap.data?['last_seen'] as DateTime?;
                      final presenceText = UserModel.formatPresence(
                          isOnline: isOnline, lastSeen: lastSeen);
                      final isInactive = !isOnline &&
                          lastSeen != null &&
                          DateTime.now().difference(lastSeen).inDays >= 14;

                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: isOnline
                              ? const Color(0xFF10B981).withAlpha(20)
                              : isInactive
                                  ? const Color(0xFFEF4444).withAlpha(20)
                                  : Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isOnline
                                ? const Color(0xFF10B981).withAlpha(60)
                                : isInactive
                                    ? const Color(0xFFEF4444).withAlpha(60)
                                    : Colors.grey.withAlpha(40),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: isOnline
                                    ? const Color(0xFF10B981)
                                    : isInactive
                                        ? const Color(0xFFEF4444)
                                        : Colors.grey,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isOnline ? 'Online now' : presenceText,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isOnline
                                    ? const Color(0xFF047857)
                                    : isInactive
                                        ? const Color(0xFFB91C1C)
                                        : Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withAlpha(180),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  ProviderTrustCard(trust: _trust),
                  const SizedBox(height: 12),
                  _heading('About'),
                  Text(
                    widget.provider.bio ??
                        'This professional has not added an about section yet.',
                    style: const TextStyle(height: 1.5),
                  ),
                  const SizedBox(height: 24),

                  // Services Offered Section
                  _heading('Services Offered'),
                  if (_loadingServices)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator.adaptive(),
                      ),
                    )
                  else if (_services.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: Theme.of(context)
                                .colorScheme
                                .outline
                                .withAlpha(50)),
                      ),
                      child: Text(
                        'No services listed yet',
                        style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withAlpha(140),
                            fontSize: 14),
                      ),
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _services.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final s = _services[index];
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outline
                                    .withAlpha(50)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      s.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),
                                  if (s.price != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF06B6D4)
                                            .withAlpha(30),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '${s.currency} ${s.price!.toStringAsFixed(0)}',
                                        style: const TextStyle(
                                          color: Color(0xFF0891B2),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                    )
                                  else if (widget
                                      .provider.priceRange.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF06B6D4)
                                            .withAlpha(30),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        widget.provider.priceRange,
                                        style: const TextStyle(
                                          color: Color(0xFF0891B2),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              if (s.description != null &&
                                  s.description!.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  s.description!,
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withAlpha(220),
                                      fontSize: 13,
                                      height: 1.3),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 12,
                                runSpacing: 6,
                                children: [
                                  if (s.category != null &&
                                      s.category!.isNotEmpty)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.category_outlined,
                                            size: 14,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withAlpha(110)),
                                        const SizedBox(width: 4),
                                        Text(
                                          s.category!,
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withAlpha(153)),
                                        ),
                                      ],
                                    ),
                                  if (s.duration != null &&
                                      s.duration!.isNotEmpty)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.schedule,
                                            size: 14,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withAlpha(110)),
                                        const SizedBox(width: 4),
                                        Text(
                                          s.duration!,
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withAlpha(153)),
                                        ),
                                      ],
                                    ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: s.isActive
                                              ? Colors.green
                                              : Colors.grey,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        s.isActive
                                            ? 'Available'
                                            : 'Unavailable',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: s.isActive
                                              ? Colors.green.shade700
                                              : Colors.grey,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  const SizedBox(height: 24),

                  _heading('Professional details'),
                  _info(Icons.phone, 'Phone', widget.provider.phone),
                  _info(Icons.email_outlined, 'Email', widget.provider.email),
                  const SizedBox(height: 24),
                  _heading('Portfolio'),
                  _gallerySection(_currentProvider.images),
                  const SizedBox(height: 24),

                  // Reviews List Section
                  _heading(_loadingReviews
                      ? 'Customer Reviews'
                      : 'Customer Reviews (${_reviews.length})'),
                  if (_loadingReviews)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator.adaptive(),
                      ),
                    )
                  else if (_reviews.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: Theme.of(context)
                                .colorScheme
                                .outline
                                .withAlpha(50)),
                      ),
                      child: Text(
                        'No reviews yet for this provider.',
                        style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withAlpha(140),
                            fontSize: 14),
                      ),
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _reviews.length,
                      separatorBuilder: (_, __) => const Divider(height: 24),
                      itemBuilder: (context, index) {
                        final rev = _reviews[index];
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                ClipOval(
                                  child: SizedBox(
                                    width: 36,
                                    height: 36,
                                    child: (rev.customerPhotoUrl != null &&
                                            rev.customerPhotoUrl!.isNotEmpty)
                                        ? Image.network(
                                            rev.customerPhotoUrl!,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) =>
                                                Container(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .surfaceContainerHighest,
                                              child: const Icon(Icons.person,
                                                  size: 20, color: Colors.grey),
                                            ),
                                          )
                                        : Container(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .surfaceContainerHighest,
                                            child: const Icon(Icons.person,
                                                size: 20, color: Colors.grey),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        rev.customerName ?? 'Customer',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14),
                                      ),
                                      Text(
                                          rev.completedJobVerified
                                              ? 'Completed-job review'
                                              : 'Job link unconfirmed',
                                          style: const TextStyle(fontSize: 11)),
                                      Text(
                                        '${rev.createdAt.day}/${rev.createdAt.month}/${rev.createdAt.year}',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withAlpha(110)),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  children: List.generate(5, (starIdx) {
                                    return Icon(
                                      starIdx < rev.rating
                                          ? Icons.star
                                          : Icons.star_border,
                                      color: Colors.amber,
                                      size: 16,
                                    );
                                  }),
                                ),
                              ],
                            ),
                            if (rev.comment != null &&
                                rev.comment!.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                rev.comment!,
                                style:
                                    const TextStyle(fontSize: 13, height: 1.4),
                              ),
                            ],
                          ],
                        );
                      },
                    ),

                  const SizedBox(height: 28),
                  Builder(builder: (ctx) {
                    if (_isSelf) return const SizedBox.shrink();
                    return Column(
                      children: [
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton.icon(
                            icon: const Icon(Icons.work_outline),
                            label: const Text('Request Service / Hire'),
                            onPressed: _onHire,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(
                                  color: Color(0xFF06B6D4), width: 1.5),
                              foregroundColor: const Color(0xFF06B6D4),
                            ),
                            icon: const Icon(Icons.request_quote_outlined),
                            label: const Text('Request a Quotation / Estimate'),
                            onPressed: _onRequestQuotation,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF06B6D4),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.chat_bubble_outline),
                            label: const Text('Message Provider'),
                            onPressed: _onMessage,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.rate_review_outlined),
                            label: const Text('Write Review'),
                            onPressed: _onReview,
                          ),
                        ),
                      ],
                    );
                  }),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _avatar() {
    return Container(
      color: const Color(0xFF0F172A),
      child: Center(
        child: Text(
          widget.provider.name.isEmpty
              ? '?'
              : widget.provider.name[0].toUpperCase(),
          style: const TextStyle(
            fontSize: 72,
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _heading(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _info(IconData icon, String title, String value) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: const Color(0xFF06B6D4).withAlpha(30),
        child: Icon(icon, color: const Color(0xFF06B6D4)),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface.withAlpha(153),
          fontSize: 12,
        ),
      ),
      subtitle: Text(
        value.isEmpty ? 'Not provided' : value,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _gallerySection(List<String> images) {
    if (images.isEmpty) {
      if (_isSelf) {
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Theme.of(context).colorScheme.outline.withAlpha(50),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.add_photo_alternate_outlined,
                  size: 36, color: Color(0xFF06B6D4)),
              const SizedBox(height: 8),
              const Text(
                'No portfolio photos uploaded yet',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
              const SizedBox(height: 4),
              Text(
                'Showcase your recent projects and work to attract more clients.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EditProfileScreen(
                        name: _currentProvider.name,
                        phone: _currentProvider.phone,
                        location: _currentProvider.location ?? '',
                        photoUrl: _currentProvider.photoUrl,
                      ),
                    ),
                  );
                  _refreshProviderData();
                },
                icon: const Icon(Icons.add_a_photo, size: 16),
                label: const Text('Add Portfolio Photos'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF06B6D4),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        );
      }
      return Container(
        height: 110,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Text('No portfolio images yet'),
      );
    }

    return SizedBox(
      height: 120,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: images.length + (_isSelf ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          if (index == images.length && _isSelf) {
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => EditProfileScreen(
                      name: _currentProvider.name,
                      phone: _currentProvider.phone,
                      location: _currentProvider.location ?? '',
                      photoUrl: _currentProvider.photoUrl,
                    ),
                  ),
                );
                _refreshProviderData();
              },
              child: Container(
                width: 110,
                height: 120,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFF06B6D4).withAlpha(120),
                  ),
                ),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_photo_alternate,
                        color: Color(0xFF06B6D4), size: 28),
                    SizedBox(height: 6),
                    Text(
                      'Add More',
                      style: TextStyle(
                        color: Color(0xFF06B6D4),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          final imgUrl = images[index];
          return GestureDetector(
            onTap: () => _showFullScreenImage(context, imgUrl),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.network(
                imgUrl,
                width: 120,
                height: 120,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  width: 120,
                  height: 120,
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.broken_image, color: Colors.grey),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showFullScreenImage(BuildContext context, String url) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black87,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: InteractiveViewer(
                  child: Image.network(url, fit: BoxFit.contain),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, color: Colors.white, size: 28),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}
