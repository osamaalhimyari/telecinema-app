import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/features/watch/domain/entities/room_extras.dart';

void main() {
  test('deleting the room is off for members until the creator allows it', () {
    // Also an older server, which does not send `delete` at all.
    final old = RoomPermissions.tryParse({
      'all': {'control': true, 'add': true, 'edit': true, 'subtitles': true},
    })!;
    expect(old.forUser(5).can(RoomAction.delete), isFalse);

    final p = RoomPermissions.tryParse({
      'all': {'control': true, 'delete': false},
      'users': {
        '5': {'delete': true},
      },
    })!;
    expect(p.forUser(5).can(RoomAction.delete), isTrue);
    expect(p.forUser(6).can(RoomAction.delete), isFalse);
    expect(p.forUser(5).toJson()['delete'], isTrue);
  });
}
