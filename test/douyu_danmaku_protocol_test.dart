import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/common/models/live_message.dart';
import 'package:pure_live/core/danmaku/douyu_danmaku.dart';

void main() {
  group('Douyu danmaku protocol', () {
    test('decodes every packet coalesced in one websocket frame and reads Douyu levels', () async {
      final danmaku = DouyuDanmaku();
      danmaku.markConnected();
      final received = <LiveMessage>[];
      final complete = Completer<void>();
      danmaku.onMessage = (message) {
        received.add(message);
        if (message.messageId == 'douyu:c2') complete.complete();
      };
      final first = danmaku.serializeDouyu(
        'type@=chatmsg/rid@=100/dms@=1/uid@=7/nn@=A/level@=42/bl@=12/bnn@=粉丝牌/txt@=one/cid@=c1/col@=0/',
      );
      final second = danmaku.serializeDouyu('type@=chatmsg/rid@=100/dms@=1/uid@=8/nn@=B/txt@=two/cid@=c2/col@=0/');

      // start() normally owns this value; set it directly to keep the parser
      // regression test independent from a network connection.
      danmaku.debugSetRoomId('100');
      danmaku.decodeMessage(<int>[...first, ...second]);
      await complete.future.timeout(const Duration(seconds: 5));

      expect(received.map((message) => message.message), ['one', 'two']);
      expect(received.map((message) => message.messageId), ['douyu:c1', 'douyu:c2']);
      expect(received.first.userId, '7');
      expect(received.first.userLevel, '42');
      expect(received.first.fansLevel, '12');
      expect(received.first.fansName, '粉丝牌');
      expect(received.last.userLevel, isEmpty);
      expect(received.last.fansLevel, isEmpty);
    });

    test('drops a packet explicitly tagged for a different room', () async {
      final danmaku = DouyuDanmaku()..debugSetRoomId('100');
      final received = <LiveMessage>[];
      final complete = Completer<void>();
      danmaku.onMessage = (message) {
        received.add(message);
        if (message.messageId == 'douyu:c2') complete.complete();
      };

      danmaku.decodeMessage([
        ...danmaku.serializeDouyu('type@=chatmsg/rid@=200/dms@=1/uid@=7/nn@=A/txt@=wrong/cid@=c1/'),
        ...danmaku.serializeDouyu('type@=chatmsg/rid@=100/dms@=1/uid@=7/nn@=A/txt@=right/cid@=c2/'),
      ]);
      await complete.future.timeout(const Duration(seconds: 5));

      expect(received.map((message) => message.message), ['right']);
    });
  });
}
