import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../utils/hand_engine.dart';

/// 扑克牌卡片：白底圆角 + 点数 + 花色（自绘，无图片素材）
class PlayingCard extends StatelessWidget {
  /// 牌面编码（'As'）；空字符串 = 空位
  final String card;
  final double width;
  final double height;
  final bool faceDown;

  /// 空位底色是否用深色底样式（牌桌/分享图深色区域）
  final bool onDark;

  const PlayingCard({
    super.key,
    required this.card,
    this.width = 30,
    this.height = 42,
    this.faceDown = false,
    this.onDark = false,
  });

  @override
  Widget build(BuildContext context) {
    if (faceDown) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(width * 0.16),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF3B6EA5), Color(0xFF234A73)],
          ),
          border: Border.all(
              color: Colors.white.withValues(alpha: 0.25), width: 0.5),
        ),
      );
    }
    if (card.isEmpty) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(width * 0.16),
          color: onDark
              ? Colors.white.withValues(alpha: 0.08)
              : AppColors.surfaceTint,
          border: Border.all(
            color: onDark
                ? Colors.white.withValues(alpha: 0.22)
                : AppColors.barLine,
            width: 0.8,
          ),
        ),
      );
    }
    final color =
        isRedCard(card) ? const Color(0xFFD32F2F) : const Color(0xFF1F2937);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.16),
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 1.5,
            offset: const Offset(0, 0.5),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            rankLabel(card),
            style: TextStyle(
              fontSize: height * 0.40,
              fontWeight: FontWeight.w800,
              color: color,
              height: 1.05,
            ),
          ),
          Text(
            suitSymbol(card),
            style: TextStyle(
              fontSize: height * 0.34,
              color: color,
              height: 1.0,
            ),
          ),
        ],
      ),
    );
  }
}

/// 两张手牌并排显示（如 'AsKd' → A♠ K♦）
class HoleCardsView extends StatelessWidget {
  final String cards;
  final double cardWidth;
  final double cardHeight;

  const HoleCardsView({
    super.key,
    required this.cards,
    this.cardWidth = 20,
    this.cardHeight = 28,
  });

  @override
  Widget build(BuildContext context) {
    final list = parseCards(cards);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 2; i++)
          Padding(
            padding: EdgeInsets.only(right: i == 0 ? 2 : 0),
            child: PlayingCard(
              card: i < list.length ? list[i] : '',
              width: cardWidth,
              height: cardHeight,
            ),
          ),
      ],
    );
  }
}
