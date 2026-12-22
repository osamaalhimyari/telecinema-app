// Messenger-style chat rows: my side vs others', grouping, day chip.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/core/localization/app_localizations.dart';
import 'package:watch_aprty_app/features/watch/domain/entities/chat_message.dart';
import 'package:watch_aprty_app/features/watch/presentation/widgets/chat_bubble.dart';

final _now = DateTime.now();
int _at(Duration ago) => _now.subtract(ago).millisecondsSinceEpoch;

ChatMessage _msg(String id, String name, String text, int ts, {int? userId}) =>
    ChatMessage(id: id, name: name, text: text, ts: ts, userId: userId);

Future<void> _pump(WidgetTester tester, List<ChatMessage> list, {int me = 1, TextDirection dir = TextDirection.ltr}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate, DefaultMaterialLocalizations.delegate],
      home: Directionality(
        textDirection: dir,
        child: Scaffold(
          body: SizedBox(
            width: 400,
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, i) => ChatRow(
                messages: list,
                index: i,
                mineAt: (j) => isMyMessage(list[j], myUserId: me, myName: 'Osama'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  test('mine: this device, else the same account, else the same name (no ids)', () {
    expect(isMyMessage(_msg('a', 'Ali', 'x', 0).copyWith(mine: true), myUserId: 1, myName: 'Osama'), isTrue);
    expect(isMyMessage(_msg('a', 'Osama', 'x', 0, userId: 1), myUserId: 1, myName: 'Osama'), isTrue);
    // Another member with my name: not mine.
    expect(isMyMessage(_msg('a', 'Osama', 'x', 0, userId: 2), myUserId: 1, myName: 'Osama'), isFalse);
    // Older server without ids: the name decides.
    expect(isMyMessage(_msg('a', 'Osama', 'x', 0), myUserId: 1, myName: 'Osama'), isTrue);
    expect(isMyMessage(_msg('a', 'Ali', 'x', 0), myUserId: 1, myName: 'Osama'), isFalse);
  });

  testWidgets('my message on the end side without my name; others on the start side with theirs', (tester) async {
    await _pump(tester, [
      _msg('1', 'Ali', 'hello from ali', _at(const Duration(minutes: 10)), userId: 2),
      _msg('2', 'Osama', 'hello from me', _at(const Duration(minutes: 5)), userId: 1),
    ]);
    final ali = tester.getCenter(find.text('hello from ali')).dx;
    final mine = tester.getCenter(find.text('hello from me')).dx;
    expect(ali, lessThan(200));
    expect(mine, greaterThan(200));
    expect(find.text('Ali'), findsOneWidget);
    expect(find.text('Osama'), findsNothing);
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('Arabic: the sides flip', (tester) async {
    await _pump(tester, [
      _msg('1', 'Ali', 'hello from ali', _at(const Duration(minutes: 10)), userId: 2),
      _msg('2', 'Osama', 'hello from me', _at(const Duration(minutes: 5)), userId: 1),
    ], dir: TextDirection.rtl);
    expect(tester.getCenter(find.text('hello from ali')).dx, greaterThan(200));
    expect(tester.getCenter(find.text('hello from me')).dx, lessThan(200));
  });

  testWidgets('a run from one sender shows the name once; a new day gets its chip', (tester) async {
    await _pump(tester, [
      _msg('1', 'Ali', 'one', _at(const Duration(days: 1, minutes: 3)), userId: 2),
      _msg('2', 'Ali', 'two', _at(const Duration(minutes: 3)), userId: 2),
      _msg('3', 'Ali', 'three', _at(const Duration(minutes: 2)), userId: 2),
      _msg('4', 'Ali', 'four', _at(const Duration(minutes: 1)), userId: 2),
    ]);
    // Yesterday's message has its own name; today's three share one.
    expect(find.text('Ali'), findsNWidgets(2));
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
  });
}
