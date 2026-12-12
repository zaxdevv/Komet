import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komet/backend/modules/messages.dart';
import 'package:komet/core/cache/message_session_cache.dart';

CachedMessage message(int i) => CachedMessage(
  id: 'sample-$i',
  accountId: 1,
  chatId: 2,
  senderId: 3,
  time: i,
);
void main() {
  test('cache throughput', () {
    final initial = List.generate(2000, message);
    final added = List.generate(400, (i) => [message(2000 + i)]);
    final names = List.generate(10000, (i) => 'Sample $i');
    final watch = Stopwatch();
    void bench(String label, void Function() prepare, void Function() run) {
      final times = <int>[];
      for (var i = 0; i < 9; i++) {
        prepare();
        watch.reset();
        watch.start();
        run();
        watch.stop();
        if (i >= 2) times.add(watch.elapsedMicroseconds);
      }
      times.sort();
      debugPrint('BENCH $label medianUs=${times[3]} all=$times');
    }

    bench(
      'append',
      () => MessageSessionCache.save(1, 2, initial, reachedStart: false),
      () {
        for (final next in added) {
          MessageSessionCache.append(1, 2, next);
        }
      },
    );
    expect(MessageSessionCache.get(1, 2)!.messages.length, 2400);
    var lastTime = 0;
    bench(
      'appendWithRead',
      () => MessageSessionCache.save(1, 2, initial, reachedStart: false),
      () {
        for (final next in added) {
          MessageSessionCache.append(1, 2, next);
          lastTime = MessageSessionCache.get(1, 2)!.messages.last.time;
        }
      },
    );
    expect(lastTime, 2399);
    bench('duplicateContacts', () {}, () {
      for (int i = 0; i < names.length; i++) {
        ContactCache.put(i, names[i]);
        ContactCache.putAvatar(i, names[i]);
      }
    });
    bench(
      'replace',
      () => MessageSessionCache.save(1, 2, initial, reachedStart: false),
      () {
        for (int i = 0; i < 400; i++) {
          MessageSessionCache.replace(1, 2, 'sample-${1999 - i}', (m) => m);
        }
      },
    );
  });
}
