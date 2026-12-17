import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/features/watch/domain/entities/room_extras.dart';

void main() {
  test('invite answers: every answer, the note, and unknown answers skipped', () {
    final items = RsvpItem.listFrom({
      'items': [
        {'userId': 1, 'name': 'a', 'answer': 'coming', 'note': 'late'},
        {'userId': 2, 'name': 'b', 'answer': 'declined', 'note': null},
        {'userId': 3, 'name': 'c', 'answer': 'pending'},
        {'userId': 4, 'name': 'd', 'answer': 'something new'},
      ],
    });
    expect(items.map((i) => i.answer), [RsvpAnswer.coming, RsvpAnswer.declined, RsvpAnswer.pending]);
    expect(items.first.note, 'late');
    expect(items[1].note, isNull);
  });
}
