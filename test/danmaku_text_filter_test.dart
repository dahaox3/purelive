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
import 'package:pure_live/modules/live_play/controllers/danmaku_text_filter.dart';
import 'package:pure_live/modules/live_play/controllers/repeated_danmaku_filter.dart';
import 'package:pure_live/modules/live_play/widgets/danmaku_list_view.dart';

LiveMessage _chat(
  String text, {
  String uid = '101',
  String userLevel = '',
  String fansLevel = '',
  bool isLocal = false,
}) {
  return LiveMessage(
    type: LiveMessageType.chat,
    userName: 'viewer',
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

  test('only exact matches increment the visible representative when both filters run', () {
    settings.collapseRepeatedDanmaku.v = true;
    settings.enableDanmakuSimilarityFilter.v = true;
    final filter = DanmakuTextFilter(settings);
    addTearDown(filter.dispose);
    final first = _chat('abcdefg hijklmnop');
    final similar = _chat('abcdefg hijklmnox', uid: '102');
    final identical = _chat(' ABCDEFG  HIJKLMNOP ', uid: '103');

    expect(filter.accepts(first), isTrue);
    expect(filter.accepts(similar), isFalse);
    expect(filter.accepts(_chat(similar.message)), isFalse);
    expect(first.repeatCount!.value, 1);
    expect(similar.repeatCount, isNull);
    expect(filter.accepts(identical), isFalse);
    expect(first.repeatCount!.value, 2);
    expect(filter.accepts(_chat(first.message, isLocal: true)), isTrue);
    expect(first.repeatCount!.value, 2);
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

  testWidgets('Android chat row updates the count and animates the font size in place', (tester) async {
    Get.put<SettingsService>(_TestSettingsService(settings));
    addTearDown(Get.reset);
    final first = _chat('counted')..trackRepeats();
    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        initialRoute: '/',
        getPages: [GetPage(name: '/', page: () => Scaffold(body: DanmakuItem(danmaku: first)))],
      ),
    );
    await tester.pumpAndSettle();

    TextSpan rowText() => tester.widget<Text>(find.byType(Text)).textSpan! as TextSpan;
    double messageFont() => (rowText().children![1] as TextSpan).style!.fontSize!;
    final baseSize = messageFont();

    first.countRepeat();
    await tester.pump();
    expect(rowText().toPlainText(), contains('×2'));
    expect(messageFont(), baseSize);

    settings.enlargeRepeatedDanmaku.v = true;
    first.countRepeat();
    await tester.pump();
    expect(messageFont(), baseSize);
    await tester.pump(const Duration(milliseconds: 80));
    expect(rowText().toPlainText(), contains('×3'));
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
