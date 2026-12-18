import 'package:flutter/material.dart';
import '../utils/hand_engine.dart';

/// 52 张牌键盘：4 行花色 × 13 列点数（A K Q J 10 9 ... 2）
class CardPickerGrid extends StatelessWidget {
  final Set<String> disabled;
  final Set<String> selected;
  final void Function(String card)? onPick;
  final void Function(String card)? onSelectedTap;
  final double cellHeight;

  const CardPickerGrid({
    super.key,
    this.disabled = const {},
    this.selected = const {},
    this.onPick,
    this.onSelectedTap,
    this.cellHeight = 36,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final suit in kSuits)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              children: [
                for (final rank in kRanks)
                  Expanded(child: _cell('$rank$suit')),
              ],
            ),
          ),
      ],
    );
  }

  Widget _cell(String card) {
    final isSelected = selected.contains(card);
    final isDisabled = disabled.contains(card) || isSelected;
    final color = isRedCard(card)
        ? const Color(0xFFD32F2F)
        : const Color(0xFF1F2937);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5),
      child: Opacity(
        opacity: isDisabled ? 0.28 : 1,
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: () {
            if (isSelected) {
              onSelectedTap?.call(card);
            } else if (!disabled.contains(card)) {
              onPick?.call(card);
            }
          },
          child: Container(
            height: cellHeight,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: isSelected ? Colors.amber.shade700 : Colors.black12,
                width: isSelected ? 1.5 : 0.6,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  rankLabel(card),
                  style: TextStyle(
                    fontSize: cellHeight * 0.34,
                    fontWeight: FontWeight.w800,
                    color: color,
                    height: 1.05,
                  ),
                ),
                Text(
                  suitSymbol(card),
                  style: TextStyle(
                    fontSize: cellHeight * 0.30,
                    color: color,
                    height: 1.0,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
