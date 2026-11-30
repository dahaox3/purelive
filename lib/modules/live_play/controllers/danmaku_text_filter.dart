import 'package:pure_live/common/models/live_message.dart';
import 'package:pure_live/common/services/settings/danmaku_settings_controller.dart';
import 'package:pure_live/common/services/utils/hive_rx.dart';
import 'package:pure_live/get/get.dart';
import 'package:pure_live/modules/live_play/controllers/danmaku_similarity_filter.dart';
import 'package:pure_live/modules/live_play/controllers/repeated_danmaku_filter.dart';

/// A room session owns its own history of visible chat messages.
class DanmakuTextFilter {
  DanmakuTextFilter(this.settings) {
    _repeatWorker = ever(settings.collapseRepeatedDanmaku, (_) => _repeated.clear());
    _similarityWorker = everAll([
      settings.enableDanmakuSimilarityFilter,
      settings.danmakuSimilarityThreshold,
      settings.danmakuSimilarityCacheDuration,
      settings.danmakuSimilarityMaxCacheSize,
    ], (_) => _updateSimilarity());
    _updateSimilarity();
  }

  final DanmakuSettingsController settings;
  final _repeated = RepeatedDanmakuFilter();
  final _similarity = DanmakuSimilarityFilter();
  late final Worker _repeatWorker;
  late final Worker _similarityWorker;

  bool accepts(LiveMessage message) {
    if (message.isLocal || message.type != LiveMessageType.chat) return true;
    final mergeRepeats = settings.collapseRepeatedDanmaku.v;
    final now = mergeRepeats ? DateTime.now() : null;
    if (now != null &&
        _repeated.merge(
          message,
          window: Duration(seconds: settings.repeatedDanmakuWindowSeconds.v.clamp(1, 30)),
          now: now,
        )) {
      return false;
    }
    if (settings.enableDanmakuSimilarityFilter.v && !_similarity.shouldDisplay(message.message)) {
      return false;
    }
    if (now != null) _repeated.remember(message, now: now);
    return true;
  }

  void _updateSimilarity() {
    if (!settings.enableDanmakuSimilarityFilter.v) {
      _similarity.clear();
      return;
    }
    _similarity.updateConfig(
      similarityThreshold: settings.danmakuSimilarityThreshold.v,
      cacheDuration: Duration(seconds: settings.danmakuSimilarityCacheDuration.v),
      maxCacheSize: settings.danmakuSimilarityMaxCacheSize.v,
    );
  }

  void clear() {
    _repeated.clear();
    _similarity.clear();
  }

  void dispose() {
    _repeatWorker.dispose();
    _similarityWorker.dispose();
    clear();
  }
}
