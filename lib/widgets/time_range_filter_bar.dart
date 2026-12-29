import 'package:flutter/material.dart';
import '../models/time_range.dart';
import '../l10n/i18n.dart';
import '../providers/poker_provider.dart';
import '../theme/app_colors.dart';
import 'trip_picker.dart';

/// 时间范围筛选栏（记账页 / 统计页共用）
class TimeRangeFilterBar extends StatelessWidget {
  final String label;
  final PokerProvider provider;

  const TimeRangeFilterBar({
    super.key,
    required this.label,
    required this.provider,
  });

  @override
  Widget build(BuildContext context) {
    final range = provider.timeRange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(color: AppColors.surfaceTint),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.barLine),
                borderRadius: BorderRadius.circular(6),
                color: Colors.white,
              ),
              child: DropdownButton<String>(
                value: range.type.name,
                isExpanded: true,
                isDense: true,
                underline: SizedBox.shrink(),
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
}
