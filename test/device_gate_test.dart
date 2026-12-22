// The "waiting for approval" / "blocked" screen (device approval).

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/core/device/device_approval.dart';
import 'package:watch_aprty_app/core/localization/app_localizations.dart';
import 'package:watch_aprty_app/core/network/api_client.dart';
import 'package:watch_aprty_app/core/network/api_response.dart';
import 'package:watch_aprty_app/features/device_gate/device_gate.dart';
import 'package:watch_aprty_app/injections/injection.dart';

class _FakeApi extends Fake implements ApiClient {
  String state = 'pending';
  final List<String> paths = [];

  @override
  Future<ApiResponse> get(String path, {Map<String, dynamic>? queryParameters}) async {
    paths.add(path);
    return ApiResponse(success: true, data: {'enabled': true, 'state': state, 'code': 'AB12CD'});
  }
}

Future<void> _pump(WidgetTester tester, {Locale locale = const Locale('en')}) => tester.pumpWidget(
  MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (context, child) => DeviceGate(child: child!),
    home: const Scaffold(body: Text('THE APP')),
  ),
);

void main() {
  final api = _FakeApi();
  setUpAll(() => sl.registerSingleton<ApiClient>(api));
  setUp(() {
    DeviceApproval.clear();
    api.state = 'pending';
    api.paths.clear();
  });

  test('only the two device answers raise the gate', () {
    expect(DeviceApproval.report('account_blocked', null), isFalse);
    expect(DeviceApproval.gate.value, isNull);
    expect(DeviceApproval.report('device_pending', 'AB12CD'), isTrue);
    expect(DeviceApproval.gate.value!.blocked, isFalse);
    expect(DeviceApproval.gate.value!.code, 'AB12CD');
    // A later answer without a code keeps the code already shown.
    expect(DeviceApproval.report('device_blocked', null), isTrue);
    expect(DeviceApproval.gate.value!.blocked, isTrue);
    expect(DeviceApproval.gate.value!.code, 'AB12CD');
  });

  testWidgets('allowed: the app shows as usual', (tester) async {
    await _pump(tester);
    await tester.pump();
    expect(find.text('Waiting for approval'), findsNothing);
    expect(find.text('THE APP'), findsOneWidget);
  });

  testWidgets('pending: waiting screen with the code; approved after "Check again"', (tester) async {
    await _pump(tester);
    DeviceApproval.report('device_pending', 'AB12CD');
    await tester.pump();
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(find.text('AB1-2CD'), findsOneWidget);

    // Still pending on the server: the screen stays.
    await tester.tap(find.text('Check again'));
    await tester.pump();
    await tester.pump();
    expect(api.paths, ['/device']);
    expect(find.text('Waiting for approval'), findsOneWidget);

    // The admin approves: the next check lets the app through.
    api.state = 'approved';
    await tester.tap(find.text('Check again'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Waiting for approval'), findsNothing);
    expect(DeviceApproval.gate.value, isNull);
  });

  testWidgets('pending: it checks by itself every 2 minutes', (tester) async {
    await _pump(tester);
    DeviceApproval.report('device_pending', 'AB12CD');
    await tester.pump();
    api.state = 'approved';
    await tester.pump(const Duration(seconds: 121));
    await tester.pump();
    expect(api.paths, ['/device']);
    expect(find.text('Waiting for approval'), findsNothing);
  });

  testWidgets('blocked, in Arabic', (tester) async {
    await _pump(tester, locale: const Locale('ar'));
    DeviceApproval.report('device_blocked', 'AB12CD');
    await tester.pump();
    expect(find.text('هذا الجهاز محظور'), findsOneWidget);
    expect(find.text('AB1-2CD'), findsOneWidget);
    DeviceApproval.clear();
    await tester.pump();
  });
}
