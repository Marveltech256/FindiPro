import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:findipro/screens/admin/admin_add_provider_screen.dart';
import 'package:findipro/services/admin_service.dart';
import 'package:findipro/models/admin_provider_creation.dart';
import 'package:findipro/screens/admin/admin_dashboard_screen.dart';
import 'package:findipro/services/provider_service_area.dart';
import 'support/mock_backend.dart';

class RecordingAdminService extends AdminService {
  final requests = <({String command, Map<String, dynamic> details})>[];
  Future<AdminProviderCreation> Function()? result;

  @override
  Future<AdminProviderCreation> createProvider(
      {required String commandId,
      required Map<String, dynamic> details,
      Future<String?> Function()? token}) async {
    requests.add((command: commandId, details: Map.of(details)));
    return await result?.call() ??
        const AdminProviderCreation(
            uid: 'created-provider', invitations: {'email': 'submitted'});
  }

  @override
  Future<AdminMetrics> getDashboardMetrics() async => const AdminMetrics(
        totalUsers: 0,
        customers: 0,
        providers: 0,
        verifiedProviders: 0,
        premiumProviders: 0,
        pendingVerifications: 0,
        activeJobs: 0,
        completedJobs: 0,
        totalReviews: 0,
        activeSubscriptions: 0,
      );
}

Finder field(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label);

Future<void> reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 180,
      scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> fillForm(WidgetTester tester) async {
  for (final entry in {
    'Full name *': 'Jane Provider',
    'Email *': 'jane@example.com',
    'Initial password *': 'long-test-password',
    'Business name (optional)': 'Jane Plumbing',
  }.entries) {
    await reveal(tester, field(entry.key));
    await tester.enterText(field(entry.key), entry.value);
  }
  await reveal(tester, find.byType(DropdownButtonFormField<String>));
  await tester.tap(find.byType(DropdownButtonFormField<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Plumbing').last);
  await tester.pumpAndSettle();
  await reveal(tester, field('Location / city *'));
  await tester.enterText(field('Location / city *'), 'Kampala');
  await reveal(tester, field('Service city / district *'));
  await tester.enterText(field('Service city / district *'), 'Kampala');
  FocusManager.instance.primaryFocus?.unfocus();
  tester.testTextInput.hide();
  await tester.pumpAndSettle();
  await reveal(tester, find.text('Create Service Provider'));
}

void main() {
  test(
      'service sends admin JWT to endpoint without auth signup or table writes',
      () async {
    final calls = <String>[];
    final client = mockBackend((request) async {
      calls.add(request.url.path);
      expect(request.method, 'POST');
      expect(request.headers['Authorization'], 'Bearer admin-token');
      expect(jsonDecode(request.body), {
        'command_id': 'command',
        'name': 'Jane',
        'password': 'long-password'
      });
      return jsonResponse({'uid': 'provider-uid'});
    });
    addTearDown(client.dispose);
    final created = await AdminService(client: client).createProvider(
        commandId: 'command',
        details: {'name': 'Jane', 'password': 'long-password'},
        token: () async => 'admin-token');
    expect(created.uid, 'provider-uid');
    expect(created.invitations['email'], 'unavailable');
    expect(calls, ['/functions/v1/admin-create-provider']);
  });

  test('service refuses missing admin authentication before network access',
      () async {
    var calls = 0;
    final client = mockBackend((request) async {
      calls++;
      return jsonResponse({});
    });
    addTearDown(client.dispose);
    await expectLater(
        AdminService(client: client).createProvider(
            commandId: 'command', details: {}, token: () async => ''),
        throwsStateError);
    expect(calls, 0);
  });

  testWidgets('form validates required fields before creating an account',
      (tester) async {
    final service = RecordingAdminService();
    await tester.pumpWidget(
        MaterialApp(home: AdminAddProviderScreen(service: service)));
    await reveal(tester, find.text('Create Service Provider'));
    await tester.tap(find.text('Create Service Provider'));
    await tester.pumpAndSettle();
    expect(service.requests, isEmpty);
    expect(find.textContaining('SMS'), findsNothing);
    expect(find.text('Enter Full name.'), findsOneWidget);
    expect(find.text('Enter Email.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'successful creation returns to the dashboard with refresh result',
      (tester) async {
    final service = RecordingAdminService();
    bool? created;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      created = await Navigator.push<bool>(
                          context,
                          MaterialPageRoute(
                              builder: (_) => AdminAddProviderScreen(
                                  service: service,
                                  resolveBase: (address) async {
                                    expect(address, 'Kampala, Kampala, UG');
                                    return const ProviderBase(
                                        0.3476, 32.5825, 'UG');
                                  })));
                    },
                    child: const Text('Open admin form'))))));
    await tester.tap(find.text('Open admin form'));
    await tester.pumpAndSettle();
    await fillForm(tester);
    await tester.tap(find.text('Create Service Provider'));
    await tester.pumpAndSettle();
    expect(find.text('Provider account created'), findsOneWidget);
    expect(
        find.text('Email invitation submitted for delivery.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(created, isTrue);
    expect(find.text('Open admin form'), findsOneWidget);
    expect(service.requests, hasLength(1));
    expect(service.requests.single.details['location'], 'Kampala');
    expect(service.requests.single.details['service_city'], 'Kampala');
    expect(service.requests.single.details['latitude'], 0.3476);
    expect(service.requests.single.details['longitude'], 32.5825);
    expect(service.requests.single.details['phone'], '');
    expect(service.requests.single.details['invitation_channels'], ['email']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'uncertain creation retains request ID, freezes details and retries',
      (tester) async {
    final service = RecordingAdminService();
    final pending = Completer<AdminProviderCreation>();
    service.result = () => pending.future;
    await tester.pumpWidget(
        MaterialApp(home: AdminAddProviderScreen(service: service)));
    await fillForm(tester);
    await tester.tap(find.text('Create Service Provider'));
    await tester.pump();
    expect(service.requests, hasLength(1));
    expect(find.text('Creating provider…'), findsOneWidget);
    pending.completeError(
        const FunctionException(status: 503, details: 'Unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('Retry creation'), findsOneWidget);
    expect(service.requests.single.details['category'], 'Plumbing');
    expect(service.requests.single.details['years_experience'], 0);
    // The same request is retried after the uncertain outcome.
    service.result = () async => throw const FunctionException(status: 503);
    await reveal(tester, find.text('Retry creation'));
    await tester.tap(find.text('Retry creation'));
    await tester.pumpAndSettle();
    expect(service.requests, hasLength(2));
    expect(service.requests[1].command, service.requests[0].command);
    expect(service.requests[1].details, service.requests[0].details);
    await reveal(tester, field('Location / city *'));
    expect(
        tester.widget<TextField>(field('Location / city *')).enabled, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'configuration failure explains the blocker and preserves the request',
      (tester) async {
    final service = RecordingAdminService();
    service.result = () async => throw const FunctionException(
        status: 503,
        details: {'error': 'Firebase administration is not configured'});
    await tester.pumpWidget(
        MaterialApp(home: AdminAddProviderScreen(service: service)));
    await fillForm(tester);
    await tester.tap(find.text('Create Service Provider'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Firebase administration needs'), findsOneWidget);
    expect(find.text('Provider account created'), findsNothing);
    await reveal(tester, find.text('Retry creation'));
    await tester.tap(find.text('Retry creation'));
    await tester.pumpAndSettle();
    expect(service.requests[0].command, service.requests[1].command);
  });

  testWidgets(
      'pending conflict keeps its ID and explains the listing is unpublished',
      (tester) async {
    final service = RecordingAdminService();
    service.result = () async => throw const FunctionException(
            status: 409,
            details: {
              'error': 'An unfinished provider creation already uses this email'
            });
    await tester.pumpWidget(
        MaterialApp(home: AdminAddProviderScreen(service: service)));
    await fillForm(tester);
    await tester.tap(find.text('Create Service Provider'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not published yet'), findsOneWidget);
    expect(find.text('Provider account created'), findsNothing);
    await reveal(tester, find.text('Create Service Provider'));
    await tester.tap(find.text('Create Service Provider'));
    await tester.pumpAndSettle();
    expect(service.requests[0].command, service.requests[1].command);
    expect(service.requests[0].details, service.requests[1].details);
  });

  for (final width in [375.0, 800.0]) {
    testWidgets(
        'admin can open provider form without scrolling at width $width',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(MaterialApp(
          home: AdminDashboardScreen(
              service: RecordingAdminService(),
              checkAccess: () async => true)));
      await tester.pumpAndSettle();
      final button = find.widgetWithText(FilledButton, 'Add Service Provider');
      expect(button.hitTestable(), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(AdminAddProviderScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.binding.setSurfaceSize(null);
    });
  }

  testWidgets(
      'invitation failure keeps successful account and retries same creation',
      (tester) async {
    final service = RecordingAdminService();
    service.result = () async => const AdminProviderCreation(
        uid: 'created-provider', invitations: {'email': 'not_configured'});
    await tester.pumpWidget(
        MaterialApp(home: AdminAddProviderScreen(service: service)));
    await fillForm(tester);
    await tester.tap(find.text('Create Service Provider'));
    await tester.pumpAndSettle();
    expect(find.text('Provider account created'), findsOneWidget);
    expect(find.textContaining('messaging is not configured'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    service.result = () async => const AdminProviderCreation(
        uid: 'created-provider', invitations: {'email': 'submitted'});
    await tester.tap(find.text('Retry invitations'));
    await tester.pumpAndSettle();
    expect(service.requests, hasLength(2));
    expect(service.requests[0].command, service.requests[1].command);
    expect(
        find.text('Email invitation submitted for delivery.'), findsOneWidget);
    expect(find.text('Retry invitations'), findsNothing);
  });
}
