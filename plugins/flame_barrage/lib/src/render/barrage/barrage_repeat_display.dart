import 'dart:ui';

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import '../../model/barrage/barrage_item.dart';

/// Updates a moving message in place while its original picture stays cached.
class BarrageRepeatDisplay {
  BarrageRepeatDisplay({
    required this.count,
    required this.enlarge,
    required this.contentWidth,
    required this.contentHeight,
    required double fontSize,
    required double laneHeight,
  }) : _badgeFontSize = fontSize * 0.8,
       _scaleLimit = (laneHeight / contentHeight).clamp(1.0, BarrageItem.scaleForRepeatCount(9));

  final ValueListenable<int> count;
  final bool Function()? enlarge;
  final double contentWidth;
  final double contentHeight;
  final double _badgeFontSize;
  final double _scaleLimit;

  static const _duration = 0.28;
  int _drawnCount = 1;
  Paragraph? _badge;
  double _badgeWidth = 0;
  Offset _badgeOffset = Offset.zero;
  double _scale = 1.0;
  double _start = 1.0;
  double _target = 1.0;
  double _elapsed = _duration;

  double get scale => _scale;
  double get _gap => _badgeFontSize * 0.3;
  double get visualWidth => (contentWidth + _badgeWidth) * scale;
  // Keep room in the lane for the suffix and future growth as soon as the
  // representative is sent. Its right edge can then grow without overtaking
  // a following message that the scheduler has already launched.
  double get reservedWidth => (contentWidth + _badgeFontSize * 4) * _scaleLimit;

  void update(double dt) {
    final value = count.value;
    if (value != _drawnCount) {
      _drawnCount = value;
      _badge?.dispose();
      final badge = value > 1 ? _buildBadge(value) : null;
      _badge = badge;
      _badgeWidth = badge == null ? 0.0 : _gap + badge.maxIntrinsicWidth;
      if (badge != null) {
        _badgeOffset = Offset(contentWidth + _gap, (contentHeight - badge.height) / 2);
      }
    }

    final target = value > 1 && enlarge?.call() == true
        ? BarrageItem.scaleForRepeatCount(value).clamp(1.0, _scaleLimit)
        : 1.0;
    if (target != _target) {
      _start = scale;
      _target = target;
      _elapsed = 0;
    }
    if (_elapsed < _duration) {
      _elapsed = (_elapsed + dt.clamp(0, 0.05)).clamp(0, _duration);
      _scale = lerpDouble(_start, _target, Curves.easeOutCubic.transform(_elapsed / _duration))!;
    }
  }

  void renderBadge(Canvas canvas) {
    final badge = _badge;
    if (badge != null) {
      canvas.drawParagraph(badge, _badgeOffset);
    }
  }

  Paragraph _buildBadge(int value) {
    final builder = ParagraphBuilder(ParagraphStyle(fontSize: _badgeFontSize, maxLines: 1))
      ..pushStyle(
        TextStyle(
          color: const Color(0xFFFFD07E),
          fontWeight: FontWeight.w700,
          shadows: const [Shadow(color: Color(0xDD000000), blurRadius: 3, offset: Offset(0, 1))],
        ),
      )
      ..addText('×$value');
    return builder.build()..layout(const ParagraphConstraints(width: double.infinity));
  }

  void dispose() => _badge?.dispose();
}
