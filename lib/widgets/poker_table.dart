import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../utils/hand_engine.dart';

/// 8 人牌桌环形布局（绿绒椭圆桌 + 8 个座位按位置角度摆放）
///
/// 座位由 [seatBuilder] 渲染；点击座位回调 [onTapSeat]；中央放 [center]。
class PokerTable extends StatelessWidget {
  final double height;
  final double seatWidth;
  final double seatHeight;
  final Widget Function(BuildContext context, String seat) seatBuilder;
  final Widget center;
  final void Function(String seat)? onTapSeat;

  const PokerTable({
    super.key,
    required this.height,
    this.seatWidth = 62,
    this.seatHeight = 50,
    required this.seatBuilder,
    required this.center,
    this.onTapSeat,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = height;
          final double cx = w / 2;
          final double cy = h / 2;
          final double rx = (w / 2 - seatWidth / 2 - 2).clamp(20.0, w).toDouble();
          final double ry = (h / 2 - seatHeight / 2 - 2).clamp(20.0, h).toDouble();

          final double ovalW = (w - seatWidth * 1.35).clamp(120.0, w).toDouble();
          final double ovalH = (h - seatHeight * 0.9).clamp(100.0, h).toDouble();

          final seats = <Widget>[];
          for (final seat in kPositions) {
            final deg = kSeatAngle[seat] ?? 0;
            final rad = deg * math.pi / 180.0;
            final double dx = rx * math.sin(rad);
            final double dy = -ry * math.cos(rad);
            final double rawLeft = cx + dx - seatWidth / 2;
            final double rawTop = cy + dy - seatHeight / 2;
            final double left =
                rawLeft.clamp(0.0, math.max(0.0, w - seatWidth)).toDouble();
            final double top =
                rawTop.clamp(0.0, math.max(0.0, h - seatHeight)).toDouble();
            seats.add(Positioned(
              left: left,
              top: top,
              width: seatWidth,
              height: seatHeight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTapSeat == null ? null : () => onTapSeat!(seat),
                child: seatBuilder(context, seat),
              ),
            ));
          }

          return Stack(
            clipBehavior: Clip.none,
            children: [
              // 桌沿
              Positioned(
                left: (w - ovalW) / 2,
                top: (h - ovalH) / 2,
                width: ovalW,
                height: ovalH,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.all(
                        Radius.elliptical(ovalW / 2, ovalH / 2)),
                    color: const Color(0xFF2A2118),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(5),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.all(Radius.elliptical(
                          (ovalW - 10) / 2, (ovalH - 10) / 2)),
                      gradient: const RadialGradient(
                        center: Alignment(0, -0.2),
                        radius: 0.95,
                        colors: [Color(0xFF1E6B4E), Color(0xFF114733)],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(child: Center(child: center)),
              ...seats,
            ],
          );
        },
      ),
    );
  }
}
