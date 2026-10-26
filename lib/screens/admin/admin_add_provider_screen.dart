import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../repositories/user_repository.dart';
import '../../services/admin_service.dart';
import '../../models/admin_provider_creation.dart';
import '../../services/provider_service_area.dart';

class AdminAddProviderScreen extends StatefulWidget {
  const AdminAddProviderScreen({super.key, this.service, this.resolveBase});
  final AdminService? service;
  final Future<ProviderBase?> Function(String)? resolveBase;

  @override
  State<AdminAddProviderScreen> createState() => _AdminAddProviderScreenState();
}

class _AdminAddProviderScreenState extends State<AdminAddProviderScreen> {
  final _form = GlobalKey<FormState>();
  final _fields = <String, TextEditingController>{
    for (final key in [
      'name',
      'email',
      'phone',
      'password',
      'business_name',
      'location',
      'service_city',
      'about',
      'skills',
      'price_range'
    ])
      key: TextEditingController(),
    'country_code': TextEditingController(text: 'UG'),
    'years_experience': TextEditingController(text: '0'),
  };
  static const _categories = [
    'Plumbing',
    'Electrical',
    'Cleaning',
    'Mechanic',
    'Painting',
    'Gardening',
    'Carpentry',
    'Moving',
    'Beauty',
    'Construction',
    'IT & Technology',
    'Household Items',
    'Other'
  ];
  String? _category;
  String _command = const Uuid().v4();
  bool _saving = false;
  bool _retryOnly = false;
  bool _hidePassword = true;
  String? _error;
  Map<String, dynamic>? _submitted;
  AdminProviderCreation? _result;

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || (_result == null && !_form.currentState!.validate())) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      _submitted ??= {
        for (final entry in _fields.entries)
          if (entry.key != 'skills' && entry.key != 'years_experience')
            entry.key: entry.key == 'password'
                ? entry.value.text
                : entry.value.text.trim(),
        'category': _category,
        'years_experience': int.parse(_fields['years_experience']!.text.trim()),
        'skills': _fields['skills']!
            .text
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList(),
        'invitation_channels': ['email'],
      };
      if (!_retryOnly && _result == null) {
        final country = _fields['country_code']!.text.trim().toUpperCase();
        final address = '${_fields['location']!.text.trim()}, '
            '${_fields['service_city']!.text.trim()}, $country';
        final base =
            await (widget.resolveBase ?? ProviderServiceArea.resolve)(address);
        if (base != null && base.country.toUpperCase() == country) {
          _submitted!
              .addAll({'latitude': base.latitude, 'longitude': base.longitude});
        }
      }
      final result = await (widget.service ?? AdminService()).createProvider(
        commandId: _command,
        details: _submitted!,
      );
      UserRepository.notifyProviderCreated();
      if (!mounted) return;
      setState(() => _result = result);
    } catch (error) {
      if (!mounted) return;
      final status = error is FunctionException ? error.status : null;
      final serverError = error is FunctionException && error.details is Map
          ? (error.details as Map)['error']?.toString() ?? ''
          : '';
      setState(() {
        _retryOnly = ![400, 401, 403, 404, 409].contains(status);
        if (!_retryOnly && _result == null) {
          if (status != 409) _command = const Uuid().v4();
          _submitted = null;
        }
        _error = switch (status) {
          400 =>
            'Check the details. Use a valid email, international phone number and a password of at least 12 characters.',
          401 => 'Your session expired. Sign in again as an administrator.',
          403 => 'Administrator access is required to add providers.',
          404 =>
            'Provider creation is not deployed. Contact FindiPro support to enable it.',
          429 =>
            'Too many creation requests. Keep this form open and retry later.',
          409 =>
            'This email or creation request already exists. Check the provider list or use another email.',
          _ =>
            'Creation could not be confirmed. Keep this form open and retry with the same details.',
        };
        if (status == 409 &&
            serverError.startsWith('An unfinished provider creation')) {
          _error =
              'This email has an unfinished provider setup. The provider is '
              'not published yet. Enter the original details and initial password, then retry.';
        }
        if (status == 503 &&
            (serverError == 'Firebase administration is not configured' ||
                serverError.startsWith('Firebase authorization failed'))) {
          _error = 'Provider creation is paused: Firebase administration needs '
              'configuration on the server. Keep this form open and retry after it is configured.';
        }
        if (_result != null) {
          _error = status == 401 || status == 403
              ? 'The provider account is already created. Sign in again as an administrator to check invitations.'
              : 'The provider account is already created. Invitation status could not be refreshed. Retry invitations.';
        }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _created() => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.check_circle_outline, size: 64, color: Colors.green),
          const SizedBox(height: 16),
          const Text('Provider account created',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Text(
              '${_fields['name']!.text.trim()} can sign in with ${_fields['email']!.text.trim()}. '
              'Their profile is available to clients in their service area. Clients can open the profile and tap Message Provider or request a hire.'),
          const SizedBox(height: 16),
          for (final entry in _result!.invitations.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.email_outlined),
              title: Text(AdminProviderCreation.describe(entry.value)),
            ),
          if (_error != null)
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (_result!.canRetry) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.refresh),
                label: Text(
                    _saving ? 'Checking invitations…' : 'Retry invitations')),
          ],
          const SizedBox(height: 12),
          FilledButton(
              onPressed: _saving ? null : () => Navigator.pop(context, true),
              child: const Text('Done')),
        ],
      );

  Widget _field(String key, String label,
      {bool required = false,
      int max = 200,
      int lines = 1,
      TextInputType? keyboard,
      String? hint,
      String? Function(String)? validate}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: _fields[key],
        enabled: !_saving && !_retryOnly,
        obscureText: key == 'password' && _hidePassword,
        enableSuggestions: key != 'password',
        autocorrect: key != 'password' && key != 'email',
        maxLength: max,
        maxLines: lines,
        keyboardType: keyboard,
        decoration: InputDecoration(
            labelText: '$label${required ? ' *' : ''}',
            helperText: hint,
            suffixIcon: key == 'password'
                ? IconButton(
                    tooltip: _hidePassword ? 'Show password' : 'Hide password',
                    onPressed: () =>
                        setState(() => _hidePassword = !_hidePassword),
                    icon: Icon(_hidePassword
                        ? Icons.visibility
                        : Icons.visibility_off),
                  )
                : null),
        validator: (value) {
          final text = key == 'password' ? value ?? '' : (value ?? '').trim();
          if (required && text.isEmpty) return 'Enter $label.';
          return validate?.call(text);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: Scaffold(
          appBar: AppBar(title: const Text('Add Service Provider')),
          body: _result != null
              ? SafeArea(child: _created())
              : SafeArea(
                  child: Form(
                  key: _form,
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                                'Create a provider account and email a secure password-setup link. After setup, the provider can continue to FindiPro.'),
                            const SizedBox(height: 8),
                            const Text(
                                'New providers start on the basic plan. Identity verification is reviewed separately.'),
                            const SizedBox(height: 24),
                            _field('name', 'Full name', required: true),
                            _field('email', 'Email',
                                required: true,
                                max: 254,
                                keyboard: TextInputType.emailAddress,
                                validate: (s) =>
                                    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                            .hasMatch(s)
                                        ? null
                                        : 'Enter a valid email address.'),
                            _field('phone', 'Phone',
                                max: 16,
                                keyboard: TextInputType.phone,
                                hint:
                                    'Optional contact number. Include country code, e.g. +256700123456',
                                validate: (s) => s.isEmpty ||
                                        RegExp(r'^\+[1-9][0-9]{7,14}$')
                                            .hasMatch(s)
                                    ? null
                                    : 'Use an international number beginning with +.'),
                            _field('password', 'Initial password',
                                required: true,
                                max: 128,
                                validate: (s) => s.length < 12
                                    ? 'Use at least 12 characters.'
                                    : null),
                            _field('business_name', 'Business name (optional)'),
                            DropdownButtonFormField<String>(
                              initialValue: _category,
                              decoration: const InputDecoration(
                                  labelText: 'Service category *'),
                              items: _categories
                                  .map((c) => DropdownMenuItem(
                                      value: c, child: Text(c)))
                                  .toList(),
                              onChanged: _saving || _retryOnly
                                  ? null
                                  : (c) => setState(() => _category = c),
                              validator: (c) => c == null
                                  ? 'Select a service category.'
                                  : null,
                            ),
                            const SizedBox(height: 16),
                            _field('location', 'Location / city',
                                required: true),
                            _field('service_city', 'Service city / district',
                                required: true,
                                hint:
                                    'Where clients can find this provider, e.g. Kampala. Enter the street address above.'),
                            _field('country_code', 'Country code',
                                required: true,
                                max: 2,
                                hint: 'Two letters, e.g. UG, KE or TZ',
                                validate: (s) =>
                                    RegExp(r'^[A-Za-z]{2}$').hasMatch(s)
                                        ? null
                                        : 'Enter a two-letter country code.'),
                            _field('years_experience', 'Years of experience',
                                required: true,
                                max: 2,
                                keyboard: TextInputType.number,
                                validate: (s) => (int.tryParse(s) ?? -1) < 0 ||
                                        (int.tryParse(s) ?? 100) > 80
                                    ? 'Enter a number from 0 to 80.'
                                    : null),
                            _field(
                                'about', 'About / services offered (optional)',
                                max: 2000, lines: 4),
                            _field('skills', 'Skills (optional)',
                                max: 1000,
                                hint: 'Separate skills with commas',
                                validate: (s) => s
                                                .split(',')
                                                .where(
                                                    (v) => v.trim().isNotEmpty)
                                                .length >
                                            30 ||
                                        s
                                            .split(',')
                                            .any((v) => v.trim().length > 100)
                                    ? 'Use up to 30 skills, each under 100 characters.'
                                    : null),
                            _field('price_range', 'Price range (optional)',
                                max: 100),
                            if (_error != null)
                              Padding(
                                  padding: const EdgeInsets.only(bottom: 16),
                                  child: Text(_error!,
                                      style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error))),
                            FilledButton.icon(
                                onPressed: _saving ? null : _save,
                                icon: _saving
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))
                                    : const Icon(Icons.person_add_alt_1),
                                label: Text(_saving
                                    ? 'Creating provider…'
                                    : _retryOnly
                                        ? 'Retry creation'
                                        : 'Create Service Provider')),
                          ])),
                )),
        ),
      );
}
