import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:pure_live/common/models/live_message.dart';
import 'package:pure_live/common/services/settings/danmaku_settings_controller.dart';
import 'package:pure_live/common/services/settings/font_settings_controller.dart';
import 'package:pure_live/common/services/settings_service.dart';
import 'package:pure_live/common/services/utils/hive_rx.dart';
import 'package:pure_live/common/utils/hive_pref_util.dart';
import 'package:pure_live/get/get.dart';
import 'package:pure_live/modules/live_play/controllers/danmaku_similarity_filter.dart';
import 'package:pure_live/modules/live_play/controllers/danmaku_text_filter.dart';
import 'package:pure_live/modules/live_play/controllers/repeated_danmaku_filter.dart';
import 'package:pure_live/modules/live_play/widgets/danmaku_list_view.dart';

LiveMessage _chat(
  String text, {
  String uid = '101',
  String name = 'viewer',
  String userLevel = '',
  String fansLevel = '',
  bool isLocal = false,
}) {
  return LiveMessage(
    type: LiveMessageType.chat,
    userName: name,
    userId: uid,
    userLevel: userLevel,
    fansLevel: fansLevel,
    isLocal: isLocal,
    message: text,
    color: LiveMessageColor.white,
  );
}

void main() {
  late Directory directory;
  late DanmakuSettingsController settings;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('pure_live_text_filter_');
    Hive.init(directory.path);
    await Hive.openBox('app_settings');
    await HivePrefUtil.init();
    settings = DanmakuSettingsController();
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('blocks a matching UID or known level below its own minimum', () {
    settings.blockedDouyuDanmakuUids.v = ['100'];
    settings.minDouyuDanmakuUserLevel.v = 10;
    settings.minDouyuDanmakuFansLevel.v = 5;

    expect(settings.blocksDouyuDanmaku(_chat('uid', uid: '100')), isTrue);
    expect(settings.blocksDouyuDanmaku(_chat('user', userLevel: '9', fansLevel: '20')), isTrue);
    expect(settings.blocksDouyuDanmaku(_chat('badge', userLevel: '10', fansLevel: '0')), isTrue);
    expect(settings.blocksDouyuDanmaku(_chat('at minimum', userLevel: '10', fansLevel: '5')), isFalse);
    expect(settings.blocksDouyuDanmaku(_chat('unknown', userLevel: 'bad')), isFalse);
    expect(settings.blocksDouyuDanmaku(_chat('local', uid: '100', isLocal: true)), isFalse);
  });

  test('exact and similar matches each increment the same representative once', () {
    settings.collapseRepeatedDanmaku.v = true;
    settings.enableDanmakuSimilarityFilter.v = true;
    final filter = DanmakuTextFilter(settings);
    addTearDown(filter.dispose);
    final first = _chat('abcdefg hijklmnop');
    final similar = _chat('abcdefg hijklmnox', uid: '102');
    final identical = _chat(' ABCDEFG  HIJKLMNOP ', uid: '103');

    expect(filter.accepts(first), isTrue);
    expect(filter.accepts(similar), isFalse);
    expect(first.repeatCount!.value, 2);
    expect(filter.accepts(_chat(similar.message)), isFalse);
    expect(first.repeatCount!.value, 3);
    expect(similar.repeatCount, isNull);
    expect(filter.accepts(identical), isFalse);
    expect(first.repeatCount!.value, 4);
    expect(filter.accepts(_chat(first.message, isLocal: true)), isTrue);
    expect(first.repeatCount!.value, 4);
  });

  test('similar groups keep the first comparison text until their window expires', () {
    var now = DateTime(2026);
    final filter = DanmakuSimilarityFilter(similarityThreshold: 90, clock: () => now);
    final first = _chat('abcdefghij');
    final similar = _chat('abcdefghix');
    final similarOnlyToSecond = _chat('abcdefghxx');

    expect(filter.shouldDisplay(first), isTrue);
    now = now.add(const Duration(seconds: 2));
    expect(filter.shouldDisplay(similar), isFalse);
    expect(filter.shouldDisplay(similarOnlyToSecond), isTrue);
    expect(first.repeatCount!.value, 2);
    expect(similarOnlyToSecond.repeatCount!.value, 1);
    now = now.add(const Duration(seconds: 4));
    final next = _chat(first.message);
    expect(filter.shouldDisplay(next), isTrue);
    expect(next.repeatCount!.value, 1);
    expect(first.repeatCount!.value, 2);
  });

  test('normalizes common chat variants without rewriting the first message', () {
    const variants = [
      ('ＧＧ！', 'gg'),
      ('哈哈', '哈 哈 哈 哈！！'),
      ('666', '６６６６～'),
      ('２３３', '233333'),
      ('今天商店免费领取', '今天 商店　免费领取！'),
    ];
    for (final (original, variant) in variants) {
      final filter = DanmakuSimilarityFilter(similarityThreshold: 100);
      final first = _chat(original);
      expect(filter.shouldDisplay(first), isTrue);
      expect(filter.shouldDisplay(_chat(variant)), isFalse, reason: '$original / $variant');
      expect(first.repeatCount!.value, 2);
      expect(first.message, original);
    }
  });

  test('uses whole sentences and preserves differences in negation, questions, and numbers', () {
    const distinct = [
      ('开团', '不开团'),
      ('今天主播的表现', '今天主播的表现非常好'),
      ('这把我们应该能打赢对面', '这把我们应该不能打赢对面'),
      ('今晚九点开播', '今晚九点开播吗？'),
      ('今天直播间热度1200人', '今天直播间热度1300人'),
      ('这次真的很有意思', '这次真的很有意思？'),
    ];
    for (final (original, different) in distinct) {
      final filter = DanmakuSimilarityFilter();
      final first = _chat(original);
      expect(filter.shouldDisplay(first), isTrue);
      expect(filter.shouldDisplay(_chat(different)), isTrue, reason: '$original / $different');
      expect(first.repeatCount!.value, 1);
    }

    final filter = DanmakuSimilarityFilter();
    final first = _chat('阿强刚刚抽到了限定皮肤');
    expect(filter.shouldDisplay(first), isTrue);
    expect(filter.shouldDisplay(_chat('阿强刚刚抽道了限定皮肤')), isFalse);
    expect(first.repeatCount!.value, 2);
  });

  test('merges a near match with the most similar first message', () {
    final filter = DanmakuSimilarityFilter(similarityThreshold: 80);
    final earlier = _chat('abcdefgxyz');
    final closest = _chat('abcdefghij');
    expect(filter.shouldDisplay(earlier), isTrue);
    expect(filter.shouldDisplay(closest), isTrue);
    expect(filter.shouldDisplay(_chat('abcdefghiz')), isFalse);
    expect(earlier.repeatCount!.value, 1);
    expect(closest.repeatCount!.value, 2);
  });

  test('merge window rolls with each duplicate and restarts after expiry', () {
    final repeated = RepeatedDanmakuFilter();
    final first = _chat('same');
    final now = DateTime(2026);
    const window = Duration(seconds: 5);
    repeated.remember(first, now: now);

    expect(repeated.merge(_chat('same'), window: window, now: now.add(const Duration(seconds: 5))), isTrue);
    expect(repeated.merge(_chat('same'), window: window, now: now.add(const Duration(seconds: 9))), isTrue);
    expect(repeated.merge(_chat('same'), window: window, now: now.add(const Duration(seconds: 15))), isFalse);
    expect(first.repeatCount!.value, 3);
  });

  testWidgets('similar-only mode keeps the first Android chat row and smoothly enlarges it', (tester) async {
    settings.enableDanmakuSimilarityFilter.v = true;
    final filter = DanmakuTextFilter(settings);
    addTearDown(filter.dispose);
    Get.put<SettingsService>(_TestSettingsService(settings));
    addTearDown(Get.reset);
    final first = _chat('欢迎来到这个直播间！', name: 'first viewer');
    final similar = _chat('欢迎来到这个直播间！！', name: 'later viewer', uid: '102');
    expect(filter.accepts(first), isTrue);
    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        initialRoute: '/',
        getPages: [
          GetPage(
            name: '/',
            page: () => Scaffold(body: DanmakuItem(danmaku: first)),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    TextSpan rowText() => tester.widget<Text>(find.byType(Text)).textSpan! as TextSpan;
    double messageFont() => (rowText().children![1] as TextSpan).style!.fontSize!;
    final baseSize = messageFont();

    expect(filter.accepts(similar), isFalse);
    await tester.pump();
    expect(rowText().toPlainText(), 'first viewer: 欢迎来到这个直播间！ ×2');
    expect(messageFont(), baseSize);

    settings.enlargeRepeatedDanmaku.v = true;
    expect(filter.accepts(_chat(similar.message, uid: '103')), isFalse);
    await tester.pump();
    expect(messageFont(), baseSize);
    await tester.pump(const Duration(milliseconds: 80));
    expect(rowText().toPlainText(), 'first viewer: 欢迎来到这个直播间！ ×3');
    expect(messageFont(), allOf(greaterThan(baseSize), lessThan(baseSize * 1.1)));
    await tester.pump(const Duration(milliseconds: 220));
    expect(messageFont(), closeTo(baseSize * 1.1, 0.001));
  });
}

class _TestSettingsService extends SettingsService {
  _TestSettingsService(this.danmaku) : font = FontSettingsController();

  @override
  final DanmakuSettingsController danmaku;

  @override
  final FontSettingsController font;

  @override
  // The test registers only the settings used by this widget.
  // ignore: must_call_super
  void onInit() {}
}
