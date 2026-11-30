import 'dart:math' show min;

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
    final normalizedText = _SimilarityText.normalize(message.message);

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

    final incoming = _SimilarityText(normalizedText);
    // Search the recent window for the closest first message. A similar
    // variant never becomes a new comparison target for the group.
    var skipped = (_cache.length - _maxComparisons).clamp(0, _cache.length);
    MapEntry<String, _CachedDanmaku>? bestMatch;
    var bestScore = _similarityThreshold - 1;
    for (final entry in _cache.entries) {
      if (skipped > 0) {
        skipped--;
        continue;
      }
      _lastComparisonCount++;
      final similarity = incoming.scoreAgainst(entry.value.text, _similarityThreshold);
      if (similarity != null && similarity > bestScore) {
        bestScore = similarity;
        bestMatch = entry;
      }
    }
    if (bestMatch != null) {
      _mergeInto(bestMatch.key, bestMatch.value, now);
      return false;
    }

    message.trackRepeats();
    _cache[normalizedText] = _CachedDanmaku(message, incoming, now);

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
  _CachedDanmaku(this.message, this.text, this.lastSeenAt);

  final LiveMessage message;
  final _SimilarityText text;
  DateTime lastSeenAt;
}

class _SimilarityText {
  _SimilarityText(this.text);

  // Pakku normalizes width, spacing, and decorative endings before matching.
  // https://github.com/dahaox3/pakku.js/blob/3477ee0/pakkujs/core/combine_worker.ts
  static final _fullWidth = RegExp(r'[\uFF01-\uFF5E]');
  static final _spaces = RegExp(r'\s+');
  static final _hanSpaces = RegExp(r'(\p{Script=Han}) (?=\p{Script=Han})', unicode: true);
  static final _endingDecoration = RegExp(r'[.!。,，…~\s]+$');
  static final _repeatedInterjection = RegExp(r'^([哈呵嘿嘻啊哇哦好])\1+$');
  static final _repeatedSix = RegExp(r'^6(?: ?6){2,}$');
  static final _repeated233 = RegExp(r'^2(?: ?3){2,}$');
  static final _meaningfulTokens = RegExp(r"\d+(?:[.:/-]\d+)*|[不没沒未无無别別非勿否?吗嗎嘛]|\b(?:no|not|never|without)\b|n['’]t\b");

  final String text;
  late final _tokens = _meaningfulTokens.allMatches(text).map((match) => match[0]).join('\n');
  late final _counts = _countCharacters(text);

  static String normalize(String raw) {
    final folded = raw
        .replaceAllMapped(_fullWidth, (match) => String.fromCharCode(match[0]!.codeUnitAt(0) - 0xFEE0))
        .replaceAll(_spaces, ' ')
        .trim()
        .toLowerCase();
    final stripped = folded.replaceAll(_endingDecoration, '');
    final text = (stripped.isEmpty ? folded : stripped).replaceAllMapped(_hanSpaces, (match) => match[1]!);
    if (_repeatedInterjection.hasMatch(text)) return text.substring(0, 2);
    if (_repeatedSix.hasMatch(text)) return '666';
    if (_repeated233.hasMatch(text)) return '233';
    return text;
  }

  int? scoreAgainst(_SimilarityText other, int threshold) {
    final shortestLength = min(text.length, other.text.length);
    final totalLength = text.length + other.text.length;
    // Keep short phrases conservative and bound the work for pasted text.
    if (shortestLength < 5 || totalLength - shortestLength > 160) return null;
    if ((200 * shortestLength / totalLength).round() < threshold) return null;
    if (_tokens != other._tokens) return null;
    if (text.length != other.text.length && (text.contains(other.text) || other.text.contains(text))) return null;

    // Pakku compares character frequencies. Use their overlap as an upper
    // bound and then check the whole sentence in order with the existing ratio.
    var shared = 0;
    for (final entry in _counts.entries) {
      shared += min(entry.value, other._counts[entry.key] ?? 0);
    }
    if ((200 * shared / totalLength).round() < threshold) return null;
    final score = ratio(text, other.text);
    return score >= threshold ? score : null;
  }

  static Map<int, int> _countCharacters(String text) {
    final counts = <int, int>{};
    for (final unit in text.codeUnits) {
      counts.update(unit, (count) => count + 1, ifAbsent: () => 1);
    }
    return counts;
  }
}
