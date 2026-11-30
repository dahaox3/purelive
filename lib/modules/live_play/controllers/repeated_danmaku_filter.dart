import 'package:pure_live/common/models/live_message.dart';

/// Collapses a short burst of identical audience text into its first message.
///
/// This is intentionally separate from [DanmakuMessageGate]: the gate rejects
/// replayed packets from one sender/ID, while this optional user-facing filter
/// suppresses copy-paste text sent by different accounts. Local and system
/// messages are never affected.
class RepeatedDanmakuFilter {
  RepeatedDanmakuFilter({this.maxEntries = 1024});

  final int maxEntries;
  final _lastSeen = <String, _RepeatedDanmaku>{};

  bool merge(LiveMessage message, {required Duration window, required DateTime now}) {
    final normalized = _normalize(message);
    _evict(now, window);
    final previous = _lastSeen.remove(normalized);
    if (previous == null) return false;
    previous.message.countRepeat();
    _lastSeen[normalized] = previous..lastSeen = now;
    return true;
  }

  /// Only remember messages that pass the other filters and reach the UI.
  void remember(LiveMessage message, {required DateTime now}) {
    final normalized = _normalize(message);
    if (normalized.isEmpty) return;
    message.trackRepeats();
    _lastSeen[normalized] = _RepeatedDanmaku(message, now);
    while (_lastSeen.length > maxEntries) {
      _lastSeen.remove(_lastSeen.keys.first);
    }
  }

  void clear() => _lastSeen.clear();

  void _evict(DateTime now, Duration window) {
    final oldestAllowed = now.subtract(window);
    while (_lastSeen.isNotEmpty && _lastSeen.values.first.lastSeen.isBefore(oldestAllowed)) {
      _lastSeen.remove(_lastSeen.keys.first);
    }
  }

  static final _whitespace = RegExp(r'\s+');

  String _normalize(LiveMessage message) => message.message.trim().replaceAll(_whitespace, ' ').toLowerCase();
}

class _RepeatedDanmaku {
  _RepeatedDanmaku(this.message, this.lastSeen);

  final LiveMessage message;
  DateTime lastSeen;
}
