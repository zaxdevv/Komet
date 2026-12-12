import 'dart:collection';

import '../../backend/modules/messages.dart';

// #***! сообщения чата плюс докрутили ли до начала
class CachedChatMessages {
  final List<CachedMessage> messages;
  final bool reachedStart;

  CachedChatMessages._(List<CachedMessage> items, this.reachedStart)
    : messages = UnmodifiableListView(items);
}

class _History {
  _History(List<CachedMessage> messages, this.reachedStart)
    : _items = List.of(messages) {
    for (var i = 1; i < _items.length; i++) {
      if (_items[i].time < _items[i - 1].time) {
        _sort();
        break;
      }
    }
  }

  final bool reachedStart;
  List<CachedMessage> _items;
  Map<String, int>? _positions;
  CachedChatMessages? _snapshot;

  CachedChatMessages get snapshot =>
      _snapshot ??= CachedChatMessages._(_items, reachedStart);

  Map<String, int> get _index =>
      _positions ??= {for (var i = 0; i < _items.length; i++) _items[i].id: i};

  List<CachedMessage> get _writable {
    if (_snapshot != null) {
      _items = List.of(_items);
      _snapshot = null;
    }
    return _items;
  }

  void _sort() {
    _items.sort((a, b) => a.time.compareTo(b.time));
    _positions = null;
  }

  void append(List<CachedMessage> added) {
    final positions = _index;
    var ordered = true;
    for (final message in added) {
      if (positions.containsKey(message.id)) continue;
      if (_items.last.time > message.time) ordered = false;
      positions[message.id] = _items.length;
      _writable.add(message);
    }
    if (!ordered) _sort();
  }

  void replace(String id, CachedMessage Function(CachedMessage) change) {
    final index = _index[id];
    if (index == null) return;
    final previous = _items[index];
    final next = change(previous);
    if (identical(previous, next)) return;
    if (next.id != id && _index.containsKey(next.id)) {
      remove(id);
      return;
    }
    _writable[index] = next;
    if (next.id != id) _positions = null;
    if (next.time != previous.time) _sort();
  }

  void remove(String id) {
    if (!_index.containsKey(id)) return;
    _writable.removeWhere((message) => message.id == id);
    _positions = null;
  }
}

// #***! 24 последних чата в памяти чтоб открывались мгновенно
class MessageSessionCache {
  static const int _capacity = 24;

  // #***! LinkedHashMap помнит порядок, на нём LRU
  static final LinkedHashMap<String, _History> _store =
      LinkedHashMap<String, _History>();

  static String _key(int accountId, int chatId) => '$accountId:$chatId';

  // #***! чтение двигает чат в конец очереди
  static bool contains(int accountId, int chatId) =>
      _store.containsKey(_key(accountId, chatId));

  static CachedChatMessages? get(int accountId, int chatId) =>
      _touch(accountId, chatId)?.snapshot;

  static _History? _touch(int accountId, int chatId) {
    final key = _key(accountId, chatId);
    final entry = _store.remove(key);
    if (entry == null) return null;
    _store[key] = entry;
    return entry;
  }

  static void save(
    int accountId,
    int chatId,
    List<CachedMessage> messages, {
    required bool reachedStart,
  }) {
    if (messages.isEmpty) return;
    final key = _key(accountId, chatId);
    _store.remove(key);
    _store[key] = _History(messages, reachedStart);
    // #***! переполнились, выкидываем старое
    while (_store.length > _capacity) {
      _store.remove(_store.keys.first);
    }
  }

  static void replace(
    int accountId,
    int chatId,
    String messageId,
    CachedMessage Function(CachedMessage current) change,
  ) {
    _touch(accountId, chatId)?.replace(messageId, change);
  }

  static void removeMessage(int accountId, int chatId, String messageId) {
    final cached = _touch(accountId, chatId);
    if (cached == null) return;
    cached.remove(messageId);
    if (cached._items.isEmpty) remove(accountId, chatId);
  }

  static void append(int accountId, int chatId, List<CachedMessage> added) {
    if (added.isNotEmpty) _touch(accountId, chatId)?.append(added);
  }

  static void remove(int accountId, int chatId) =>
      _store.remove(_key(accountId, chatId));

  static void clearAll() => _store.clear();
}
