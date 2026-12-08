import '../../core/widgets/account_session_guard.dart';
import '../../services/workflow_copy.dart';
import 'dart:async';
import '../../core/platform/platform_file.dart';
import 'package:image_picker/image_picker.dart';
import '../../services/draft_photo_store.dart';
import '../../services/request_draft_store.dart';
import '../../services/marketplace_format.dart';
import '../../services/marketplace_workflow_service.dart';
import '../../core/config/marketplace_capabilities.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../models/user_model.dart';
import '../../repositories/booking_repository.dart';
import '../../services/analytics_service.dart';
import '../../services/app_review_service.dart';
import 'package:uuid/uuid.dart';

class RequestHireScreen extends StatefulWidget {
  final UserModel provider;
  final String? acceptedQuotationId, initialService, initialDescription;

  const RequestHireScreen(
      {super.key,
      required this.provider,
      this.acceptedQuotationId,
      this.initialService,
      this.initialDescription});

  @override
  State<RequestHireScreen> createState() => _RequestHireScreenState();
}

class _RequestHireScreenState extends State<RequestHireScreen>
    with AccountSessionGuard<RequestHireScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _location = TextEditingController();
  final _service = TextEditingController();
  final _budget = TextEditingController();
  final _notes = TextEditingController();
  final _bookingRepo = BookingRepository();
  String _requestId = const Uuid().v4();
  final _city = TextEditingController();
  String get _draftScope =>
      '${widget.provider.uid}:${widget.acceptedQuotationId ?? 'direct'}';
  final _drafts = RequestDraftStore();
  final _workflow = MarketplaceWorkflowService();
  final _photos = <String>[];
  final _uploadedPhotos = <String, String>{};
  Timer? _draftTimer;
  bool _restoring = true;
  String? _draftActor;
  String? _draftStatus;
  Map<String, dynamic>? _frozenSubmission;

  DateTime? _date;
  TimeOfDay? _time;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    AnalyticsService().logScreenView('request_hire');
    final u = FirebaseAuth.instance.currentUser;
    _name.text = u?.displayName ?? '';
    _phone.text = u?.phoneNumber ?? '';
    _service.text =
        widget.initialService ?? widget.provider.category ?? 'Service';
    _notes.text = widget.initialDescription ?? '';
    _draftActor = u?.uid;
    _restoreDraft();
    for (final c in [
      _name,
      _phone,
      _location,
      _service,
      _budget,
      _notes,
      _city
    ]) {
      c.addListener(_draftChanged);
    }
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    for (final c in [
      _name,
      _phone,
      _location,
      _service,
      _budget,
      _notes,
      _city
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _restoreDraft() async {
    final actor = _draftActor;
    try {
      await DraftPhotoStore().expire();
      if (actor != null) {
        final saved = await _drafts.load(actor, _draftScope);
        if (!mounted) return;
        if (saved != null) {
          _requestId = saved['request_id'] ?? _requestId;
          final fields = {
            'name': _name,
            'phone': _phone,
            'location': _location,
            'service': _service,
            'budget': _budget,
            'notes': _notes,
            'city': _city
          };
          fields.forEach((k, c) {
            if (saved[k] is String) c.text = saved[k];
          });
          _date = DateTime.tryParse(saved['date'] ?? '');
          if (saved['hour'] is int && saved['minute'] is int) {
            _time = TimeOfDay(hour: saved['hour'], minute: saved['minute']);
          }
          for (final path in (saved['photos'] ?? []) as List) {
            if (path is String && await File(path).exists()) _photos.add(path);
          }
          if (saved['uploads'] is Map) {
            _uploadedPhotos.addAll(Map<String, String>.from(saved['uploads']));
          }
          if (saved['submission'] is Map) {
            _frozenSubmission = Map<String, dynamic>.from(saved['submission']);
          }
          if (mounted) {
            setState(() => _draftStatus = _frozenSubmission != null
                ? 'An unconfirmed request is saved. Retry the same request before editing.'
                : 'Saved draft restored.');
          }
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _draftStatus = 'Could not restore a saved draft.');
      }
    } finally {
      _restoring = false;
      if (mounted) setState(() {});
    }
  }

  void _draftChanged() {
    if (_restoring || _loading) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 500), () => _saveDraft());
  }

  Future<void> _saveDraft() async {
    final actor = _draftActor;
    if (actor == null) return;
    try {
      await _drafts.save(actor, _draftScope, {
        'request_id': _requestId,
        'name': _name.text,
        'phone': _phone.text,
        'location': _location.text,
        'service': _service.text,
        'budget': _budget.text,
        'notes': _notes.text,
        'city': _city.text,
        'date': _date?.toIso8601String(),
        'hour': _time?.hour,
        'minute': _time?.minute,
        'photos': _photos,
        'uploads': _uploadedPhotos,
        'submission': _frozenSubmission
      });
      if (mounted) {
        setState(() => _draftStatus = _frozenSubmission == null
            ? 'Draft saved on this device.'
            : 'Unconfirmed request saved. Retry sends the same request.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _draftStatus =
            'Could not save draft on this device. Keep this screen open.');
      }
    }
  }

  Future<void> _addPhoto() async {
    if (_photos.length >= 5) return;
    try {
      final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 1600, imageQuality: 70);
      if (picked == null || !mounted) return;
      final copy = await DraftPhotoStore().retain(fileFromPicker(picked),
          actor: _draftActor!, requestId: _requestId);
      if (!mounted) return;
      setState(() => _photos.add(copy));
      await _saveDraft();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Could not attach the photograph. Check photo permission or choose a smaller image.')));
      }
    }
  }

  Future<void> _pickDate() async {
    if (_loading || _frozenSubmission != null) return;
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (d != null && mounted) {
      setState(() => _date = d);
      _draftChanged();
    }
  }

  Future<void> _pickTime() async {
    if (_loading || _frozenSubmission != null) return;
    final t = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 10, minute: 0),
    );
    if (t != null && mounted) {
      setState(() => _time = t);
      _draftChanged();
    }
  }

  Future<void> _submit() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please log in to submit a request.')),
      );
      return;
    }

    if (_restoring || _loading) return;
    if (user.uid != _draftActor) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Account changed. Reopen this request.')));
      return;
    }
    if (!_form.currentState!.validate()) return;
    if (_date == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select your preferred date.')),
      );
      return;
    }

    _draftTimer?.cancel();
    await _saveDraft();
    if (!mounted) return;
    setState(() => _loading = true);

    try {
      DateTime scheduledDateTime = _date!;
      if (_time != null) {
        scheduledDateTime = DateTime(
          _date!.year,
          _date!.month,
          _date!.day,
          _time!.hour,
          _time!.minute,
        );
      }

      final notesCombined = StringBuffer(_notes.text.trim());
      if (_time != null) {
        notesCombined.write(' [Preferred Time: ${_time!.format(context)}]');
      }
      if (_budget.text.trim().isNotEmpty) {
        notesCombined.write(' [Estimated Budget: ${_budget.text.trim()}]');
      }

      final phone =
          MarketplaceFormat.phone(_phone.text, widget.provider.countryCode);
      if (MarketplaceCapabilities.workflows) {
        for (final path in _photos) {
          if (!_uploadedPhotos.containsKey(path)) {
            _uploadedPhotos[path] =
                await _workflow.uploadPhoto(File(path), jobId: _requestId);
            await _saveDraft();
          }
        }
      }
      final payload = _frozenSubmission ??
          <String, dynamic>{
            'requestId': _requestId,
            if (widget.acceptedQuotationId != null)
              'acceptedQuotationId': widget.acceptedQuotationId,
            'clientId': user.uid,
            'clientName': _name.text.trim(),
            'clientPhone': phone,
            'city': _city.text.trim(),
            'countryCode': widget.provider.countryCode,
            'photos': _uploadedPhotos.values.toList(),
            'problemDescription': _notes.text.trim(),
            'providerId': widget.provider.uid,
            'providerName': widget.provider.name,
            'serviceNeeded': _service.text.trim(),
            'location': _location.text.trim(),
            'requestedDate': scheduledDateTime.toUtc().toIso8601String(),
            'notes': notesCombined.toString().trim(),
            'status': 'requested',
          };
      _frozenSubmission = payload;
      await _saveDraft();
      await _bookingRepo.createHireRequest(payload);
      AnalyticsService().logHireRequest(
        providerId: widget.provider.uid,
        serviceName: _service.text.trim(),
      );
      AppReviewService().maybeRequestReview(
        trigger: 'hire_request_submitted',
      );
      await _drafts.clear(user.uid, _draftScope);
      for (final path in _photos) {
        try {
          await File(path).delete();
        } catch (_) {}
      }

      // Hire request created successfully in booking_repository (with notifications & push).
      // We do NOT send an automated chat message here so requests appear strictly
      // in the Bookings/Requests page until the user explicitly chooses to chat.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Request submitted successfully!'),
            backgroundColor: Color(0xFF548C2F),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (MarketplaceWorkflowService.rejected(e)) {
        _frozenSubmission = null;
        await _saveDraft();
      }
      debugPrint('Request submission did not complete; draft retained.');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(MarketplaceWorkflowService.rejected(e)
                  ? 'Request rejected. Check the details and edit your draft.'
                  : 'Request not confirmed. Your draft is saved. Check your requests before retrying.')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget buildForSession(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(WorkflowCopy.text('Request Service / Hire'))),
      body: SafeArea(
        child: Form(
          key: _form,
          canPop: true,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_draftStatus != null)
                Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(_draftStatus!)),
              // Provider header card
              Card(
                margin: const EdgeInsets.only(bottom: 20),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      ClipOval(
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: widget.provider.photoUrl != null &&
                                  widget.provider.photoUrl!.isNotEmpty
                              ? Image.network(
                                  widget.provider.photoUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    color: Colors.grey.shade200,
                                    child: const Icon(Icons.person,
                                        color: Colors.grey),
                                  ),
                                )
                              : Container(
                                  color: Colors.grey.shade200,
                                  child: const Icon(Icons.person,
                                      color: Colors.grey),
                                ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.provider.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 16),
                            ),
                            Text(
                              widget.provider.category ?? 'Service Provider',
                              style: const TextStyle(
                                  color: Color(0xFF06B6D4), fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              TextFormField(
                enabled: !_loading && _frozenSubmission == null,
                controller: _service,
                readOnly: widget.acceptedQuotationId != null,
                decoration: InputDecoration(
                  labelText: WorkflowCopy.text('Service needed *'),
                  hintText: 'e.g. Plumbing Repair, House Cleaning',
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Enter the service needed'
                    : null,
              ),
              const SizedBox(height: 14),

              TextFormField(
                enabled: !_loading && _frozenSubmission == null,
                controller: _name,
                decoration: InputDecoration(
                  labelText: WorkflowCopy.text('Your full name *'),
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Enter your name' : null,
              ),
              const SizedBox(height: 14),

              TextFormField(
                enabled: !_loading && _frozenSubmission == null,
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: WorkflowCopy.text('Phone number *'),
                ),
                validator: (v) {
                  try {
                    MarketplaceFormat.phone(
                        v ?? '', widget.provider.countryCode);
                    return null;
                  } catch (_) {
                    return 'Enter a valid phone number, including its country code.';
                  }
                },
              ),
              const SizedBox(height: 14),

              TextFormField(
                enabled: !_loading && _frozenSubmission == null,
                controller: _location,
                decoration: InputDecoration(
                  labelText: WorkflowCopy.text('Service location / address *'),
                  hintText: MarketplaceFormat.addressLabel(
                      widget.provider.countryCode),
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Enter your location'
                    : null,
              ),
              const SizedBox(height: 14),

              if (MarketplaceCapabilities.workflows) ...[
                TextFormField(
                    enabled: !_loading && _frozenSubmission == null,
                    controller: _city,
                    decoration: InputDecoration(
                        labelText: WorkflowCopy.text('City / town *')),
                    validator: (v) => v == null || v.trim().length < 2
                        ? 'Enter the city or town'
                        : null),
                const SizedBox(height: 14)
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: Text(_date == null
                          ? 'Select Date *'
                          : '${_date!.day}/${_date!.month}/${_date!.year}'),
                      onPressed: _pickDate,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.access_time, size: 18),
                      label: Text(_time == null
                          ? 'Select Time'
                          : _time!.format(context)),
                      onPressed: _pickTime,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              TextFormField(
                enabled: !_loading && _frozenSubmission == null,
                controller: _budget,
                keyboardType: TextInputType.text,
                decoration: InputDecoration(
                  labelText: 'Estimated budget (optional)',
                  hintText: 'e.g. 50,000 UGX',
                ),
              ),
              const SizedBox(height: 14),

              TextFormField(
                enabled: !_loading && _frozenSubmission == null,
                controller: _notes,
                readOnly: widget.acceptedQuotationId != null,
                maxLines: 3,
                validator: (v) => MarketplaceCapabilities.workflows &&
                        (v?.trim().length ?? 0) < 10
                    ? 'Describe the problem in at least 10 characters'
                    : null,
                decoration: InputDecoration(
                  labelText:
                      WorkflowCopy.text('Additional details / description'),
                  hintText:
                      'Describe the issue or any specific requirements...',
                ),
              ),
              if (MarketplaceCapabilities.workflows) ...[
                const SizedBox(height: 12),
                Wrap(
                    spacing: 8,
                    children: _photos
                        .map((p) => InputChip(
                            label: Text('Photo ${_photos.indexOf(p) + 1}'),
                            onDeleted: _loading || _frozenSubmission != null
                                ? null
                                : () {
                                    setState(() => _photos.remove(p));
                                    _draftChanged();
                                  }))
                        .toList()),
                TextButton.icon(
                    onPressed: _loading ||
                            _photos.length >= 5 ||
                            _frozenSubmission != null
                        ? null
                        : _addPhoto,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('Attach photographs (up to 5)'))
              ],
              const SizedBox(height: 24),

              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: _loading || _restoring ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF06B6D4),
                    foregroundColor: Colors.white,
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Text(
                          'Submit Request',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
