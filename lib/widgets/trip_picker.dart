import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../l10n/i18n.dart';
import 'package:provider/provider.dart';
import '../models/record_segment.dart';
import '../providers/privacy_provider.dart';
import '../theme/app_colors.dart';

/// 行程多选弹窗（-1 = 未分组）。确认返回选中 id 列表，取消返回 null。
/// 账单页筛选栏与统计页筛选栏共用。
Future<List<int>?> showTripPickerDialog(
  BuildContext context,
  List<RecordSegment> segs,
  List<int>? current,
) async {
  final selected = <int>{...?current};
  return showDialog<List<int>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final hidden = ctx.watch<PrivacyProvider>().hidden;
        return AlertDialog(
          title: Text(tr('选择行程')),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final seg in segs)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    title: Text(
                      seg.isUngrouped
                          ? tr('未分组')
                          : tr('行程 {n}', {'n': seg.tripNo}),
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w500),
                    ),
                    subtitle: Text(
                      '${DateFormat('M/d').format(seg.start)}–${DateFormat('M/d').format(seg.end)}'
                      ' · ${tr('{n}天', {'n': seg.days})}'
                      ' · ${hidden ? '$kMaskedNumber HKD' : '${seg.netHKD >= 0 ? '+' : ''}${seg.netHKD.abs().toStringAsFixed(0)} HKD'}',
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textMuted),
                    ),
                    value: selected.contains(seg.tripId ?? -1),
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        selected.add(seg.tripId ?? -1);
                      } else {
                        selected.remove(seg.tripId ?? -1);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('取消')),
            ),
            TextButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, selected.toList()),
              child: Text(tr('确定')),
            ),
          ],
        );
      },
    ),
  );
}
