import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// 统一胶囊按钮（手牌准备页 / 记录页 / 结果页共用）
class AppChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool danger;
  final VoidCallback? onTap;

  const AppChip(
    this.label, {
    super.key,
    this.selected = false,
    this.danger = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = danger ? AppColors.loss : AppColors.seed;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color:
              selected ? color.withValues(alpha: 0.14) : AppColors.surfaceTint,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color : AppColors.barLine,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected
                ? color
                : (danger ? AppColors.loss : AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}
