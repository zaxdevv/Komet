import 'package:komet/backend/modules/messages.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:komet/core/cache/message_session_cache.dart';
import 'package:komet/core/storage/app_database.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _SyntheticPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final String directory;

  _SyntheticPathProvider(this.directory);

  @override
  Future<String?> getApplicationSupportPath() async => directory;
}

const _accountId = 7;
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final directory = Directory.systemTemp.createTempSync(
      'synthetic_history_test',
    );
    PathProviderPlatform.instance = _SyntheticPathProvider(directory.path);
    addTearDown(() async {
      MessageSessionCache.clearAll();
      await AppDatabase.close();
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });
    await AppDatabase.init();
    await AppDatabase.saveProfile(
      ProfileData(
        id: _accountId,
        firstName: 'Synthetic owner',
        phone: 100000,
        country: 'ZZ',
        accountStatus: 0,
        updateTime: 1,
      ),
    );
  });

  test(
    'batched histories preserve order, limit, visibility and empty chats',
    () async {
      await AppDatabase.saveChats([
        for (final id in [2, 3])
          {
            'id': id,
            'account_id': _accountId,
            'type': 'DIALOG',
            'cached_at': 1,
          },
      ]);
      await AppDatabase.saveMessages([
        for (final chat in [2, 3])
          for (var i = 0; i < 5; i++)
            {
              'id': 'sample-$chat-$i',
              'account_id': _accountId,
              'chat_id': chat,
              'sender_id': 5,
              'time': i,
              'deleted': i == 4 ? 1 : 0,
            },
      ]);
      for (final visible in [true, false]) {
        final pages = await AppDatabase.loadRecentChats(
          _accountId,
          [3, 4, 2],
          limit: 2,
          onlyVisible: visible,
        );
        expect(pages[1], isEmpty);
        expect(pages.first.map((m) => m['time']), visible ? [3, 2] : [4, 3]);
        expect(
          pages.last,
          await AppDatabase.loadMessages(
            _accountId,
            2,
            limit: 2,
            onlyVisible: visible,
          ),
        );
      }
    },
  );

  test(
    'adding and replacing retain snapshots and handle duplicates and reordering',
    () {
      CachedMessage message(int i, {int? time}) => CachedMessage(
        id: 'sample-$i',
        accountId: _accountId,
        chatId: 2,
        senderId: 5,
        time: time ?? i,
      );
      List<CachedMessage> read() =>
          MessageSessionCache.get(_accountId, 2)!.messages;
      final items = [message(2), message(1)];
      MessageSessionCache.save(_accountId, 2, items, reachedStart: true);
      items.clear();
      final initial = read();
      MessageSessionCache.append(_accountId, 2, [
        message(2),
        message(3),
        message(3),
      ]);
      MessageSessionCache.append(_accountId, 2, [message(0)]);
      expect(initial.map((m) => m.time), [1, 2]);
      expect(read().map((m) => m.time), [0, 1, 2, 3]);
      expect(() => read().clear(), throwsUnsupportedError);
      final full = read();
      MessageSessionCache.replace(_accountId, 2, 'sample-1', (m) => m);
      expect(identical(full, read()), isTrue);
      MessageSessionCache.replace(
        _accountId,
        2,
        'sample-1',
        (_) => message(1, time: 5),
      );
      MessageSessionCache.removeMessage(_accountId, 2, 'sample-2');
      expect(read().map((m) => m.time), [0, 3, 5]);
      expect(MessageSessionCache.get(_accountId, 2)!.reachedStart, isTrue);
      expect(MessageSessionCache.contains(41, 2), isFalse);
    },
  );
  test(
    'reading a history refreshes its LRU position and isolates later writes',
    () {
      CachedMessage item(int i) => CachedMessage(
        id: 'sample-$i',
        accountId: 7,
        chatId: 2,
        senderId: 5,
        time: i,
      );
      for (var chat = 1; chat <= 24; chat++) {
        MessageSessionCache.save(7, chat, [item(0)], reachedStart: false);
      }
      final original = MessageSessionCache.get(7, 1)!;
      expect(MessageSessionCache.contains(7, 2), isTrue);
      MessageSessionCache.save(7, 25, [item(0)], reachedStart: false);
      expect(MessageSessionCache.contains(7, 2), isFalse);
      MessageSessionCache.replace(7, 1, 'sample-0', (_) => item(1));
      MessageSessionCache.append(7, 1, [item(0), item(1)]);
      final updated = MessageSessionCache.get(7, 1)!;
      MessageSessionCache.removeMessage(7, 1, 'sample-1');
      MessageSessionCache.removeMessage(7, 1, 'sample-0');
      expect(original.messages.single.time, 0);
      expect(updated.messages.map((m) => m.time), [0, 1]);
      expect(MessageSessionCache.contains(7, 1), isFalse);
    },
  );
}
