import 'package:flutter/material.dart';
import '../models/time_range.dart';
import '../l10n/i18n.dart';
import '../providers/poker_provider.dart';
import '../theme/app_colors.dart';
import 'trip_picker.dart';

/// 时间范围筛选栏（记账页 / 统计页共用）
///
/// 胶囊下拉风格：左侧「时间范围：全部数据 ∨」，可选右侧「全部场地 ∨」胶囊。
/// 行程选择仍在时间范围下拉的「按行程」一项里。
class TimeRangeFilterBar extends StatelessWidget {
  final String label;
  final PokerProvider provider;

  /// 是否在右侧显示「场地」筛选胶囊（记账页用）
  final bool showLocationFilter;

  const TimeRangeFilterBar({
    super.key,
    required this.label,
    required this.provider,
    this.showLocationFilter = false,
  });

  @override
  Widget build(BuildContext context) {
    final range = provider.timeRange;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          Expanded(child: _buildTimeCapsule(context, range)),
          if (showLocationFilter) ...[
            const SizedBox(width: 8),
            _buildLocationCapsule(context),
          ],
        ],
      ),
    );
  }

  Widget _capsule({required Widget child}) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: child,
    );
  }

  Widget _buildTimeCapsule(BuildContext context, TimeRangeSelection range) {
    return _capsule(
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: range.type.name,
                isExpanded: true,
                isDense: true,
                dropdownColor: AppColors.cardBg,
                iconSize: 20,
                iconEnabledColor: AppColors.gold,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
                items: [
                  DropdownMenuItem(value: 'all', child: Text(tr('全部数据'))),
                  DropdownMenuItem(value: 'thisMonth', child: Text(tr('本月'))),
                  DropdownMenuItem(value: 'thisYear', child: Text(tr('今年'))),
                  DropdownMenuItem(value: 'last7Days', child: Text(tr('近7天'))),
                  DropdownMenuItem(
                      value: 'last30Days', child: Text(tr('近30天'))),
                  DropdownMenuItem(value: 'custom', child: Text(tr('自定义'))),
                  DropdownMenuItem(value: 'trip', child: Text(tr('按行程'))),
                ],
                onChanged: (v) async {
                  if (v == 'custom') {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now().add(const Duration(days: 1)),
                      initialDateRange: (range.type == TimeRangeType.custom &&
                              range.customStart != null &&
                              range.customEnd != null)
                          ? DateTimeRange(
                              start: range.customStart!, end: range.customEnd!)
                          : null,
                    );
                    if (picked != null && context.mounted) {
                      provider.setTimeRange(
                        TimeRangeSelection(
                          type: TimeRangeType.custom,
                          customStart: picked.start,
                          customEnd: picked.end,
                        ),
                      );
                    }
                    return;
                  }
                  if (v == 'trip') {
                    if (!context.mounted) return;
                    final segs = provider.allSegments;
                    if (segs.isEmpty) return;
                    final result = await showTripPickerDialog(
                        context, segs, range.tripIds);
                    if (result != null && context.mounted) {
                      await provider.setTimeRange(TimeRangeSelection(
                          type: TimeRangeType.trip, tripIds: result));
                    }
                    return;
                  }
                  if (context.mounted && v != null) {
                    final type =
                        TimeRangeType.values.firstWhere((t) => t.name == v);
                    provider.setTimeRange(TimeRangeSelection(type: type));
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 「全部场地」哨兵值：PopupMenuButton 会把 null 当成「取消」，不能直接传 null
  static const _allVenues = '__all_venues__';

  Widget _buildLocationCapsule(BuildContext context) {
    final current = provider.locationFilter;
    final locations = provider.locations;
    return PopupMenuButton<String>(
      tooltip: tr('按场地筛选'),
      color: AppColors.cardBg,
      position: PopupMenuPosition.under,
      initialValue: current ?? _allVenues,
      onSelected: (v) => provider.setLocationFilter(v == _allVenues ? null : v),
      itemBuilder: (ctx) => [
        PopupMenuItem<String>(
          value: _allVenues,
          child: Text(tr('全部场地'),
              style:
                  const TextStyle(fontSize: 13, color: AppColors.textPrimary)),
        ),
        for (final loc in locations)
          PopupMenuItem<String>(
            value: loc,
            child: Text(loc,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textPrimary)),
          ),
      ],
      child: _capsule(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.place_outlined, size: 14, color: AppColors.gold),
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 92),
              child: Text(
                current ?? tr('全部场地'),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const Icon(Icons.arrow_drop_down, size: 20, color: AppColors.gold),
          ],
        ),
      ),
    );
  }
}
