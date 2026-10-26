import 'package:findipro/services/provider_business_metrics.dart';
import 'dart:convert';
import 'package:findipro/core/utils/uuid_utils.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:findipro/services/request_draft_store.dart';
import 'package:findipro/services/draft_photo_store.dart';
import 'package:findipro/services/account_snapshot_store.dart';
import 'package:findipro/services/language_service.dart';
import 'package:findipro/services/workflow_copy.dart';
import 'package:findipro/services/marketplace_format.dart';
import 'package:findipro/services/marketplace_workflow_service.dart';
import 'package:findipro/services/quotation_policy.dart';
import 'package:findipro/models/quotation_model.dart';
import 'package:findipro/repositories/quotation_repository.dart';
import 'package:findipro/repositories/booking_repository.dart';
import 'package:findipro/repositories/user_repository.dart';
import 'package:findipro/core/widgets/language_selector_sheet.dart';
import 'support/mock_backend.dart';

const customer = '11111111-1111-4111-8111-111111111111';
const provider = '22222222-2222-4222-8222-222222222222';
const work = '44444444-4444-4444-8444-444444444444';
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => Intl.defaultLocale = 'en');
  group('Persistent service drafts', () {
    test('drafts preserve one request UUID across reloads', () async {
      final store = RequestDraftStore();
      await store.save(
          customer, provider, {'request_id': work, 'notes': 'Leaking tap'});
      expect(
          (await RequestDraftStore().load(customer, provider))?['request_id'],
          work);
    });
    test('drafts are isolated between accounts and providers', () async {
      final store = RequestDraftStore();
      await store.save(customer, provider, {'request_id': work});
      expect(await store.load(provider, provider), isNull);
      expect(await store.load(customer, customer), isNull);
      await store.save(provider, customer, {'notes': 'Other account'});
      await store.clearActor(customer);
      expect(await store.load(customer, provider), isNull);
      expect((await store.load(provider, customer))?['notes'], 'Other account');
    });
    test('expired or future-dated drafts are removed', () async {
      final date = DateTime.utc(2026, 10, 15);
      final store = RequestDraftStore(clock: () => date);
      await store.save(customer, provider, {'request_id': work});
      expect(
          await RequestDraftStore(
                  clock: () => date.add(const Duration(days: 8)))
              .load(customer, provider),
          isNull);
      await store.save(customer, provider, {'request_id': work});
      expect(
          await RequestDraftStore(
                  clock: () => date.subtract(const Duration(hours: 1)))
              .load(customer, provider),
          isNull);
    });
    test('unconfirmed submission payload is retained without resubmitting',
        () async {
      final store = RequestDraftStore();
      final payload = {
        'job_id': work,
        'title': 'Repair',
        'photos': ['owned/path']
      };
      await store.save(
          customer, provider, {'request_id': work, 'submission': payload});
      expect((await store.load(customer, provider))?['submission'], payload);
    });
    test(
        'photo retention never deletes original gallery files or another account photos',
        () async {
      final root = await Directory.systemTemp.createTemp('findipro-photos-');
      addTearDown(() => root.delete(recursive: true));
      final original = File('${root.path}/gallery.jpg');
      await original.writeAsBytes([255, 216, 255, 1]);
      final store = DraftPhotoStore(root: () async => root);
      final own =
          await store.retain(original, actor: customer, requestId: work);
      final other =
          await store.retain(original, actor: provider, requestId: work);
      await store.clearActor(customer);
      expect(await File(own).exists(), false);
      expect(await File(other).exists(), true);
      expect(await original.exists(), true);
    });
    test('photo expiration is limited to app-owned draft files', () async {
      final root = await Directory.systemTemp.createTemp('findipro-expire-');
      addTearDown(() => root.delete(recursive: true));
      final gallery = File('${root.path}/gallery.jpg');
      await gallery.writeAsBytes([1]);
      final store = DraftPhotoStore(root: () async => root);
      final saved =
          File(await store.retain(gallery, actor: customer, requestId: work));
      await saved
          .setLastModified(DateTime.now().subtract(const Duration(days: 8)));
      await store.expire();
      expect(await saved.exists(), false);
      expect(await gallery.exists(), true);
      await expectLater(
          store.retain(gallery, actor: customer, requestId: '../escape'),
          throwsArgumentError);
    });
  });
  group('Language and country formats', () {
    test(
        'four language choices persist without resetting non-English preferences',
        () async {
      final service = LanguageService.forTesting();
      await service.ready;
      expect(service.supportedLanguages.map((l) => l.code),
          ['en', 'sw', 'pt', 'fr']);
      await service.setLanguage('pt');
      final restored = LanguageService.forTesting();
      await restored.ready;
      expect(restored.currentCode, 'pt');
      expect(restored.tr('messages'), 'Mensagens');
      await expectLater(restored.setLanguage('xx'), throwsArgumentError);
    });
    test('stable category and notification keys have regional display text',
        () {
      expect(WorkflowCopy.text('Plumbing', language: 'fr'), 'Plomberie');
      expect(WorkflowCopy.text('Materials', language: 'sw'), 'Vifaa');
      expect(WorkflowCopy.text('Compare quotations', language: 'pt'),
          isNot('Compare quotations'));
      expect(WorkflowCopy.text('New service request', language: 'fr'),
          isNot('New service request'));
    });
    testWidgets('language selector is scrollable and offers all four languages',
        (tester) async {
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: LanguageSelectorSheet())));
      await tester.pumpAndSettle();
      expect(find.byType(SingleChildScrollView), findsOneWidget);
      expect(find.text('Kiswahili'), findsOneWidget);
      expect(find.text('Portuguese'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    test(
        'phone normalization uses the service country and keeps international numbers',
        () {
      expect(MarketplaceFormat.phone('0772 123 456', 'UG'), '+256772123456');
      expect(MarketplaceFormat.phone('0712 345 678', 'KE'), '+254712345678');
      expect(
          MarketplaceFormat.phone('00256 772 123 456', 'KE'), '+256772123456');
      expect(() => MarketplaceFormat.phone('123', 'KE'), throwsArgumentError);
      expect(() => MarketplaceFormat.phone('0712345678', null),
          throwsArgumentError);
    });
    test('currency formatting retains cents and does not convert amounts', () {
      expect(MarketplaceFormat.money(12.34, 'KES', locale: 'en'),
          contains('12.34'));
      expect(MarketplaceFormat.money(5000, 'UGX', locale: 'en'),
          isNot(contains('.00')));
      expect(MarketplaceFormat.money(12.34, 'EUR', locale: 'fr'),
          contains('12,34'));
      expect(() => MarketplaceFormat.money(double.nan, 'UGX'),
          throwsArgumentError);
    });
  });
  group('Quotation integrity', () {
    const items = [
      QuotationItem(
          description: 'Labor', kind: 'labor', quantity: 2, unitPrice: 100),
      QuotationItem(
          description: 'Materials',
          kind: 'materials',
          quantity: 1,
          unitPrice: 50)
    ];
    test('labor/material totals are derived from line items', () {
      expect(QuotationPolicy.total(items, tax: 25, discount: 5), 270);
    });
    test('forged totals and invalid quantities are rejected', () {
      expect(
          () => QuotationPolicy.validate(
              items: items,
              declaredSubtotal: 1,
              declaredTotal: 1,
              tax: 0,
              discount: 0,
              currency: 'KES'),
          throwsArgumentError);
      expect(
          () => QuotationPolicy.subtotal([
                const QuotationItem(
                    description: 'Bad', quantity: -1, unitPrice: 100)
              ]),
          throwsArgumentError);
      expect(() => QuotationPolicy.total(items, discount: 300),
          throwsArgumentError);
      expect(
          () => QuotationPolicy.subtotal([
                const QuotationItem(
                    description: 'Bad', quantity: 1, unitPrice: double.infinity)
              ]),
          throwsArgumentError);
    });
    test('cost types and estimated duration round trip', () {
      final quote = QuotationModel(
          id: work,
          quotationNumber: 'Q',
          clientId: customer,
          clientName: 'Customer',
          providerId: provider,
          providerName: 'Provider',
          title: 'Repair',
          description: 'Replace seals',
          status: 'sent',
          items: items,
          estimatedDurationMinutes: 90,
          jobId: work);
      final restored = QuotationModel.fromMap(quote.toMap());
      expect(restored.estimatedDurationMinutes, 90);
      expect(restored.jobId, work);
      expect(restored.items.first.kind, 'labor');
    });
    test('a provider cannot accept the customer quotation', () async {
      final client = mockBackend(
          (_) async => throw StateError('No backend call expected'));
      addTearDown(client.dispose);
      final quote = QuotationModel(
          id: work,
          quotationNumber: 'Q',
          clientId: customer,
          clientName: 'Customer',
          providerId: provider,
          providerName: 'Provider',
          title: 'Repair',
          description: 'Repair',
          status: 'sent');
      await expectLater(
          QuotationRepository(client: client, currentUserId: () => provider)
              .acceptQuotation(quotation: quote, currentUserId: customer),
          throwsStateError);
    });
    test(
        'a stale quotation decision checks persisted ownership and previous state',
        () async {
      final row = {
        'id': work,
        'client_id': customer,
        'provider_id': provider,
        'status': 'sent',
        'currency': 'UGX',
        'title': 'Repair'
      };
      final client = mockBackend((r) async {
        if (r.method == 'PATCH') {
          expect(r.url.queryParameters['status'], 'eq.sent');
          expect(r.url.queryParameters['client_id'], 'eq.$customer');
          return jsonResponse([]);
        }
        return jsonResponse(row);
      });
      addTearDown(client.dispose);
      await expectLater(
          QuotationRepository(client: client, currentUserId: () => customer)
              .acceptQuotation(
                  quotation: QuotationModel.fromMap(row),
                  currentUserId: customer),
          throwsStateError);
    });
  });
  test(
      'provider estimates do not combine currencies or label unknown currencies as revenue',
      () {
    final result = ProviderBusinessMetrics.fromRequests([
      {
        'id': 'one',
        'status': 'completed',
        'currency': 'UGX',
        'estimated_budget': 5000
      },
      {
        'id': 'two',
        'job_id': 'one',
        'status': 'completed',
        'currency': 'UGX',
        'estimated_budget': 5000
      },
      {
        'id': 'three',
        'status': 'completed',
        'currency': 'USD',
        'estimated_budget': 12.34
      },
      {'id': 'four', 'status': 'completed', 'estimated_budget': 100},
      {
        'id': 'five',
        'status': 'pending',
        'currency': 'USD',
        'estimated_budget': 999
      },
    ]);
    expect(result.estimates, {'UGX': 5000, 'USD': 12.34});
    expect(result.missingCurrency, 1);
  });
  group('Retry and cache boundaries', () {
    test(
        'definitive validation errors are distinguished from unconfirmed outcomes',
        () {
      // Function responses are exercised through the transport below.
      expect(MarketplaceWorkflowService.rejected(StateError('offline')), false);
      expect(
          MarketplaceWorkflowService.rejected(
              const FunctionException(status: 422)),
          true);
      for (final code in [0, 401, 409, 429, 503]) {
        expect(
            MarketplaceWorkflowService.rejected(
                FunctionException(status: code)),
            false);
      }
      expect(UuidUtils.firebaseUidToUuid('firebase-fixture'),
          '8445cb53-5b6e-5eb5-876f-3b3a0a5818e8');
    });
    test(
        'workflow requests keep the supplied command ID and verified token header',
        () async {
      final client = mockBackend((r) async {
        expect(r.url.path, '/functions/v1/marketplace-workflow');
        expect(r.headers['Authorization'] ?? r.headers['authorization'],
            'Bearer fixture');
        expect(jsonDecode(r.body)['command_id'], work);
        return jsonResponse({'created': true});
      });
      addTearDown(client.dispose);
      final service = MarketplaceWorkflowService(
          client: client, token: () async => 'fixture');
      await service.call('create', commandId: work, data: {'title': 'Repair'});
    });
    test('cached work is isolated and clearing one account preserves another',
        () async {
      final store = AccountSnapshotStore();
      await store.save(customer, 'works', [
        {'id': work}
      ]);
      await store.save(provider, 'works', [
        {'id': 'another'}
      ]);
      expect(await store.load('guest', 'works'), isNull);
      await store.clearActor(customer);
      expect(await store.load(customer, 'works'), isNull);
      expect(await store.load(provider, 'works'), isNotNull);
    });
    test('public discovery uses bounded country-aware RPC and a stable cursor',
        () async {
      final client = mockBackend((r) async {
        final p = jsonDecode(r.body);
        expect(r.url.path, '/rest/v1/rpc/marketplace_discovery');
        expect(p['p_limit'], 20);
        expect(p['p_country'], 'KE');
        return jsonResponse(
            {'discovery_enabled': true, 'providers': [], 'next_cursor': work});
      });
      addTearDown(client.dispose);
      final page = await UserRepository(client: client)
          .getProvidersPage(marketplace: true, countryCode: 'KE', limit: 20);
      expect(page.nextCursor, work);
    });
    test('stable legacy request retries do not overwrite or duplicate rows',
        () async {
      final tables = <String, Map<String, dynamic>>{};
      var posts = 0;
      final client = mockBackend((r) async {
        final table = r.url.path.split('/').last;
        if (table == 'bookings') {
          return jsonResponse(
              {'code': '23502', 'message': 'null business_id'}, 400);
        }
        if (r.method == 'POST') {
          final payload = Map<String, dynamic>.from(jsonDecode(r.body));
          expect(payload['id'], work);
          expect(r.headers['Prefer'] ?? r.headers['prefer'],
              contains('ignore-duplicates'));
          if (tables.containsKey(table)) return jsonResponse([]);
          tables[table] = payload;
          posts++;
          return jsonResponse([payload]);
        }
        return jsonResponse(tables[table]!);
      });
      addTearDown(client.dispose);
      final repo = BookingRepository(client: client, secureBackend: false);
      final input = {
        'requestId': work,
        'clientId': customer,
        'providerId': provider,
        'clientName': 'Customer',
        'serviceNeeded': 'Repair',
        'notes': 'Repair a leaking pipe',
        'location': 'Service address'
      };
      await repo.createHireRequest(input);
      await repo.createHireRequest(input);
      expect(posts, 3);
      expect(tables.keys.toSet(), {'jobs', 'job_assignments', 'hire_requests'});
      await expectLater(
          repo.createHireRequest({...input, 'notes': 'A different request'}),
          throwsStateError);
      expect(posts, 3);
    });
  });
}
