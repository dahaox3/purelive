import 'dart:ui';
import 'package:flame_barrage/flame_barrage.dart';
import 'package:flutter/foundation.dart';

class BarrageItem {
  const BarrageItem({
    required this.content,
    this.type = BarrageType.scroll,
    this.userId,
    this.userName,
    this.priority = 0,
    this.textColor,
    this.fontSize,
    this.fontWeight,
    this.fontFamily,
    this.showStroke,
    this.strokeColor,
    this.strokeWidth,
    this.emojiSize,
    this.baseSpeed,
    this.overlapSafeGap,
    this.cachedFragments,
    this.cachedLayout,
    this.cachedPicture,
    this.onTapDown,
    this.onLongTapDown,
    this.onTapUp,
    this.onTapCancel,
    this.isOwn = false,
    this.repeatCount,
    this.enlargeOnRepeat,
  });

  final String content;
  final BarrageType type;
  final String? userId;
  final String? userName;

  /// 是否为用户自己发送的弹幕（本地回显/实际发出），渲染时加框突出
  final bool isOwn;
  final int priority;
  final ValueListenable<int>? repeatCount;
  final bool Function()? enlargeOnRepeat;

  static double scaleForRepeatCount(int count) => 1.0 + (count - 1).clamp(0, 8) * 0.05;

  final Color? textColor;
  final double? fontSize;
  final FontWeight? fontWeight;
  final String? fontFamily;
  final bool? showStroke;
  final Color? strokeColor;
  final double? strokeWidth;
  final double? emojiSize;
  final double? baseSpeed;
  final double? overlapSafeGap;

  final List<Fragment>? cachedFragments;
  final LayoutResult? cachedLayout;
  final Picture? cachedPicture;
  final void Function()? onTapDown;
  final void Function()? onLongTapDown;
  final void Function()? onTapUp;
  final void Function()? onTapCancel;
}
