import 'package:fuzzywuzzy/fuzzywuzzy.dart';
import 'package:pure_live/common/models/live_message.dart';

/// Merges similar danmaku into the first displayed message for each group.
///
/// A message is considered a duplicate when its similarity score with
/// a recently cached message reaches [similarityThreshold].
class DanmakuSimilarityFilter {
  DanmakuSimilarityFilter({
    int similarityThreshold = 85,
    this._cacheDuration = const Duration(seconds: 3),
    int maxCacheSize = 100,
    int maxComparisons = 96,
    DateTime Function()? clock,
  }) : _similarityThreshold = similarityThreshold.clamp(0, 100),
       _maxCacheSize = maxCacheSize.clamp(1, 1000),
       _maxComparisons = maxComparisons.clamp(1, 256),
       _clock = clock ?? DateTime.now;

  /// Minimum similarity score required to treat a message as a duplicate.
  int _similarityThreshold;

  /// How long a message remains in the similarity cache.
  Duration _cacheDuration;

  /// Maximum number of messages kept in the similarity cache.
  int _maxCacheSize;

  /// Bounds fuzzy work per incoming packet. Keeping the retained cache and the
  /// comparison budget separate avoids a burst of up to 1000 edit-distance
  /// calculations on the UI isolate while retaining the configured history.
  final int _maxComparisons;

  final DateTime Function() _clock;

  final _cache = <String, _CachedDanmaku>{};

  int _lastComparisonCount = 0;

  int get similarityThreshold => _similarityThreshold;

  Duration get cacheDuration => _cacheDuration;

  int get maxCacheSize => _maxCacheSize;

  int get maxComparisons => _maxComparisons;

  /// Exposed for deterministic performance regression tests.
  int get lastComparisonCount => _lastComparisonCount;

  /// Updates the filter configuration at runtime.
  void updateConfig({int? similarityThreshold, Duration? cacheDuration, int? maxCacheSize}) {
    if (similarityThreshold != null) {
      _similarityThreshold = similarityThreshold.clamp(0, 100);
    }

    if (cacheDuration != null) {
      _cacheDuration = cacheDuration;
    }

    if (maxCacheSize != null) {
      _maxCacheSize = maxCacheSize.clamp(1, 1000);
      _trimCache();
    }
  }

  /// Returns whether the specified message should be displayed.
  ///
  /// Returns `true` when the message is considered new.
  /// A match increments the displayed message's counter and keeps its content.
  bool shouldDisplay(LiveMessage message) {
    final normalizedText = message.message.trim();

    if (normalizedText.isEmpty) {
      return false;
    }

    final now = _clock();
    _lastComparisonCount = 0;

    _removeExpiredEntries(now);

    // Exact match can be handled without running the similarity algorithm.
    final cachedMessage = _cache[normalizedText];

    if (cachedMessage != null) {
      _mergeInto(normalizedText, cachedMessage, now);
      return false;
    }

    // Compare only the newest bounded window. Iteration still stays allocation
    // free; old retained entries are skipped before fuzzy matching begins.
    var skipped = (_cache.length - _maxComparisons).clamp(0, _cache.length);
    for (final entry in _cache.entries) {
      if (skipped > 0) {
        skipped--;
        continue;
      }
      _lastComparisonCount++;
      final similarity = partialRatio(entry.key, normalizedText);

      if (similarity >= _similarityThreshold) {
        _mergeInto(entry.key, entry.value, now);
        return false;
      }
    }

    message.trackRepeats();
    _cache[normalizedText] = _CachedDanmaku(message, now);

    _trimCache();

    return true;
  }

  /// Clears all cached danmaku messages.
  void clear() {
    _cache.clear();
  }

  /// Returns the current number of cached messages.
  int get cacheSize => _cache.length;

  void _removeExpiredEntries(DateTime now) {
    _cache.removeWhere((_, cached) => now.difference(cached.lastSeenAt) > _cacheDuration);
  }

  void _trimCache() {
    while (_cache.length > _maxCacheSize) {
      _cache.remove(_cache.keys.first);
    }
  }

  void _mergeInto(String key, _CachedDanmaku cached, DateTime now) {
    _cache.remove(key);
    _cache[key] = cached..lastSeenAt = now;
    cached.message.countRepeat();
  }
}

class _CachedDanmaku {
  _CachedDanmaku(this.message, this.lastSeenAt);

  final LiveMessage message;
  DateTime lastSeenAt;
}
