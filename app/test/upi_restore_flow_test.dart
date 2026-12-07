import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusshield/providers/providers.dart';
import 'package:focusshield/screens/restore_screen.dart';
import 'package:focusshield/services/api_client.dart';
import 'package:focusshield/services/entitlement_service.dart';

class _MemoryStore implements SecureTokenStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

class _FakeApi extends ApiClient {
  _FakeApi(this.result);

  UpiOrderStatus? result;
  int calls = 0;
  String? lastReference;

  @override
  Future<UpiOrderStatus?> restoreUpiOrder({
    required String reference,
    required String recoveryCode,
  }) async {
    calls++;
    lastReference = reference;
    return result;
  }
}

Widget _screen({required _FakeApi api, required _MemoryStore memory}) {
  return ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(api),
      entitlementServiceProvider
          .overrideWithValue(EntitlementService(store: memory)),
    ],
    child: const MaterialApp(home: RestoreScreen()),
  );
}

Future<void> _submit(WidgetTester tester) async {
  await tester.enterText(
      find.widgetWithText(TextField, 'Reference (FS-XXXXXX)'), 'fs-ab12cd');
  await tester.enterText(
      find.widgetWithText(TextField, 'Recovery code (XXXX-XXXX-XXXX-XXXX)'),
      'abcd-efgh-jklm-npqr');
  await tester.tap(find.text('Restore UPI unlock'));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('a confirmed order unlocks a fresh install', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    final api = _FakeApi(const UpiOrderStatus(
      status: 'paid',
      token: 'signed.token',
      originalTransactionId: 'FS-AB12CD',
    ));
    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _submit(tester);
    await tester.pump();

    expect(api.calls, 1);
    expect(api.lastReference, 'FS-AB12CD',
        reason: 'the reference is normalised before it reaches the server');
    expect(find.textContaining('Restore successful'), findsOneWidget);
    expect(memory.data['entitlement_token'], 'signed.token');
  });

  testWidgets('an unconfirmed order explains that payment is still pending',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    final api = _FakeApi(const UpiOrderStatus(status: 'pending'));
    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _submit(tester);

    expect(find.textContaining('not confirmed as paid yet'), findsOneWidget);
    expect(memory.data.containsKey('entitlement_token'), false);
  });

  testWidgets('a wrong code is refused without unlocking', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    final api = _FakeApi(const UpiOrderStatus(status: 'invalid'));
    await tester.pumpWidget(_screen(api: api, memory: memory));
    await _submit(tester);

    expect(find.textContaining('do not match'), findsOneWidget);
    expect(memory.data.containsKey('entitlement_token'), false);
  });

  testWidgets('empty fields never call the server', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final memory = _MemoryStore();
    final api = _FakeApi(const UpiOrderStatus(status: 'paid', token: 'x.y'));
    await tester.pumpWidget(_screen(api: api, memory: memory));

    await tester.tap(find.text('Restore UPI unlock'));
    await tester.pump();

    expect(api.calls, 0);
    expect(find.textContaining('Enter both'), findsOneWidget);
  });
}
