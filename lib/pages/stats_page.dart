import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/i18n.dart';
import '../models/poker_record.dart';
import '../models/slice_stat.dart';
import '../providers/poker_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/time_range_filter_bar.dart';
import 'record_edit_page.dart';
import 'slice_detail_page.dart';

class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  static const _weekdayLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  /// 点切片行 → 该组明细页（口径同当前时间范围，和统计页那行数字一致）
  void _openSlice(
      BuildContext context, String title, bool Function(PokerRecord) match) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SliceDetailPage(title: title, match: match),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PokerProvider>();
    final hidden = context.watch<PrivacyProvider>().hidden;
    final filteredRecords = provider.timeFilteredRecords;
    final weekdayStats = provider.statsByWeekday(filteredRecords);
    final monthStats = provider.statsByMonth(filteredRecords);
    final moodStats = provider.statsByMood(filteredRecords);
    final moodTagStats = provider.statsByMoodTag(filteredRecords);

    return Column(
      children: [
        // 时间筛选栏
        TimeRangeFilterBar(label: tr('统计范围：'), provider: provider),
        // 统计内容
        Expanded(
          child: filteredRecords.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.bar_chart_outlined,
                          size: 64, color: AppColors.emptyIcon),
                      const SizedBox(height: 16),
                      Text(tr('暂无数据'),
                          style: TextStyle(
                              color: AppColors.textSecondary, fontSize: 16)),
                      const SizedBox(height: 8),
                      Text(tr('记账后这里会显示汇总统计'),
                          style: TextStyle(
                              color: AppColors.textMuted, fontSize: 13)),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                      16, 16, 16, kBottomNavigationBarHeight + 16),
                  children: [
                    _buildNetHeroCard(provider, filteredRecords, hidden),
                    const SizedBox(height: 16),
                    _buildSummaryCard(provider, filteredRecords),
                    const SizedBox(height: 16),
                    _buildExtremesCard(
                        provider, filteredRecords, context, hidden),
                    const SizedBox(height: 16),
                    _SliceCard(
                      title: tr('各场地盈亏（港币）'),
                      stats: provider.statsByLocation(filteredRecords),
                      hidden: hidden,
                      onRowTap: (s) => _openSlice(
                          context, s.label, (r) => r.location == s.label),
                    ),
                    const SizedBox(height: 16),
                    _SliceCard(
                      title: tr('按盲注级别'),
                      stats: provider.statsByBlind(filteredRecords),
                      hidden: hidden,
                      onRowTap: (s) => _openSlice(
                          context,
                          s.label,
                          (r) =>
                              (r.blindLevel.trim().isEmpty
                                  ? '-'
                                  : r.blindLevel.trim()) ==
                              s.label),
                    ),
                    const SizedBox(height: 16),
                    _SliceCard(
                      title: tr('按星期'),
                      stats: weekdayStats,
                      hidden: hidden,
                      labelOf: (label) => tr(label),
                      collapsible: true,
                      summary: _weekdaySummary(weekdayStats, hidden),
                      onRowTap: (s) {
                        final wd = _weekdayLabels.indexOf(s.label) + 1;
                        _openSlice(context, tr(s.label),
                            (r) => r.recordTime.weekday == wd);
                      },
                    ),
                    const SizedBox(height: 16),
                    _SliceCard(
                      title: tr('按月'),
                      stats: monthStats,
                      hidden: hidden,
                      showCumulative: true,
                      collapsible: true,
                      summary: tr('共 {n} 个月', {'n': monthStats.length}),
                      onRowTap: (s) {
                        final parts = s.label.split('-');
                        final y = int.tryParse(parts.first) ?? -1;
                        final m = parts.length > 1
                            ? int.tryParse(parts[1]) ?? -1
                            : -1;
                        _openSlice(
                            context,
                            s.label,
                            (r) =>
                                r.recordTime.year == y &&
                                r.recordTime.month == m);
                      },
                    ),
                    const SizedBox(height: 16),
                    _SliceCard(
                      title: tr('状态与盈亏'),
                      stats: moodStats,
                      hidden: hidden,
                      labelOf: (label) => tr(label),
                      collapsible: true,
                      summary: tr('共 {n} 档', {'n': moodStats.length}),
                      onRowTap: (s) => _openSlice(
                        context,
                        tr(s.label),
                        (r) =>
                            (r.mood == null
                                ? '未评'
                                : PokerRecord.moodLabels[r.mood!.clamp(
                                    0, PokerRecord.moodLabels.length - 1)]) ==
                            s.label,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _SliceCard(
                      title: tr('状态标签'),
                      stats: moodTagStats,
                      hidden: hidden,
                      labelOf: (label) => tr(label),
                      collapsible: true,
                      summary: tr('共 {n} 个标签', {'n': moodTagStats.length}),
                      onRowTap: (s) => _openSlice(context, tr(s.label),
                          (r) => r.moodTagList.contains(s.label)),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
        ),
      ],
    );
  }

  /// 折叠时显示的一行摘要：最赚/最亏；遮罩开启时不泄露方向，只给天数
  String _weekdaySummary(List<SliceStat> stats, bool hidden) {
    if (stats.isEmpty) return '';
    if (hidden) return tr('{n} 天', {'n': stats.length});
    var best = stats.first;
    var worst = stats.first;
    for (final s in stats) {
      if (s.hkd > best.hkd) best = s;
      if (s.hkd < worst.hkd) worst = s;
    }
    return tr('最赚 {a} · 最亏 {b}', {
      'a': tr(best.label),
      'b': tr(worst.label),
    });
  }

  Widget _buildSummaryCard(PokerProvider provider, List<PokerRecord> records) {
    final totalSessions = provider.totalSessions(records);
    final totalHours = provider.totalDuration(records);
    final profitCount = provider.profitSessions(records);
    final lossCount = provider.lossSessions(records);
    final breakEven = provider.breakevenSessions(records);
    final decided = profitCount + lossCount;
    final winRate =
        decided > 0 ? (profitCount / decided * 100).toStringAsFixed(1) : '0';

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('整体汇总'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStatItem(tr('总场次'), tr('{n} 场', {'n': totalSessions})),
                _buildStatItem(tr('总时长'), '${totalHours.toStringAsFixed(1)} h'),
                _buildStatItem(tr('胜率'), '$winRate%'),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, color: AppColors.hairline),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStatItem(tr('盈利场次'), tr('{n} 场', {'n': profitCount}),
                    color: AppColors.win),
                _buildStatItem(tr('亏损场次'), tr('{n} 场', {'n': lossCount}),
                    color: AppColors.loss),
                if (breakEven > 0)
                  _buildStatItem(tr('保本场次'), tr('{n} 场', {'n': breakEven})),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 净盈亏 Hero 卡：奶奶灰渐变，全页第一视觉焦点
  Widget _buildNetHeroCard(
      PokerProvider provider, List<PokerRecord> records, bool hidden) {
    final netHKD = provider.totalNetProfitHKD(records);
    final netCNY = provider.totalNetProfitCNY(records);
    final totalSessions = provider.totalSessions(records);
    final profitCount = provider.profitSessions(records);
    final decided = profitCount + provider.lossSessions(records);
    final winRate =
        decided > 0 ? (profitCount / decided * 100).toStringAsFixed(1) : '0';
    final isWin = netHKD > 0;
    final isLoss = netHKD < 0;
    final sign = isWin ? '+' : (isLoss ? '-' : '');

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: AppColors.heroGradient),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('累计净盈亏 (HKD)'),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 6),
                Text(
                  hidden
                      ? kMaskedNumber
                      : '$sign${netHKD.abs().toStringAsFixed(0)}',
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w700,
                    color: hidden
                        ? AppColors.textSecondary
                        : (isWin
                            ? AppColors.win
                            : (isLoss
                                ? AppColors.loss
                                : AppColors.textSecondary)),
                    fontFeatures: AppColors.tabular,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  hidden
                      ? '$kMaskedNumber CNY'
                      : '${netCNY >= 0 ? '+' : ''}${netCNY.toStringAsFixed(0)} CNY',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                    fontFeatures: AppColors.tabular,
                  ),
                ),
                const SizedBox(height: 14),
                Container(height: 1, color: AppColors.hairline),
                const SizedBox(height: 10),
                Text(
                  tr('累计 {n} 场 · 胜率 {r}%', {'n': totalSessions, 'r': winRate}),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExtremesCard(PokerProvider provider, List<PokerRecord> records,
      BuildContext context, bool hidden) {
    final maxProfit = provider.maxProfitHKD(records);
    final maxLoss = provider.maxLossHKD(records);

    // 找到对应的记录
    final profitRecord = records.where((r) => r.isProfit).toList()
      ..sort((a, b) => b
          .getAmountIn('HKD', provider.exchangeRate)
          .compareTo(a.getAmountIn('HKD', provider.exchangeRate)));
    final lossRecord = records.where((r) => !r.isProfit).toList()
      ..sort((a, b) => a
          .getAmountIn('HKD', provider.exchangeRate)
          .compareTo(b.getAmountIn('HKD', provider.exchangeRate)));

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('单场极值（港币）'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                GestureDetector(
                  onTap: profitRecord.isNotEmpty
                      ? () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RecordEditPage(
                                  existingRecord: profitRecord.first),
                            ),
                          );
                        }
                      : null,
                  child: Column(
                    children: [
                      Text(tr('最大盈利'),
                          style: const TextStyle(
                              fontSize: 13, color: AppColors.textMuted)),
                      const SizedBox(height: 6),
                      Text(
                        hidden
                            ? kMaskedNumber
                            : '+${maxProfit.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color:
                              hidden ? AppColors.textSecondary : AppColors.win,
                          fontFeatures: AppColors.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(width: 1, height: 40, color: AppColors.hairline),
                GestureDetector(
                  onTap: lossRecord.isNotEmpty
                      ? () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RecordEditPage(
                                  existingRecord: lossRecord.first),
                            ),
                          );
                        }
                      : null,
                  child: Column(
                    children: [
                      Text(tr('最大亏损'),
                          style: const TextStyle(
                              fontSize: 13, color: AppColors.textMuted)),
                      const SizedBox(height: 6),
                      Text(
                        hidden
                            ? kMaskedNumber
                            : '-${maxLoss.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color:
                              hidden ? AppColors.textSecondary : AppColors.loss,
                          fontFeatures: AppColors.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem(String label, String value, {Color? color}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: color ?? AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

/// 切片卡（按场地 / 级别 / 星期 / 月份）
///
/// 每行 = 标签 + 盈亏 / 副行（场次·时长，按月卡多一个累计）+ BB/h / 底部分比条
/// 可折叠：默认收起，标题行右侧给一行摘要 + 箭头（星期/月份用）
class _SliceCard extends StatefulWidget {
  final String title;
  final List<SliceStat> stats;
  final bool hidden;
  final bool showCumulative;
  final String Function(String label)? labelOf;
  final bool collapsible;
  final String? summary;

  /// 点某一行 → 进该组明细（为空则行不可点、不显示箭头）
  final void Function(SliceStat stat)? onRowTap;

  const _SliceCard({
    required this.title,
    required this.stats,
    required this.hidden,
    this.showCumulative = false,
    this.labelOf,
    this.collapsible = false,
    this.summary,
    this.onRowTap,
  });

  @override
  State<_SliceCard> createState() => _SliceCardState();
}

class _SliceCardState extends State<_SliceCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    if (stats.isEmpty) return const SizedBox.shrink();

    if (widget.collapsible) {
      return Card(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 13, 10, 13),
                child: Row(
                  children: [
                    Text(
                      widget.title,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    if ((widget.summary ?? '').isNotEmpty)
                      Expanded(
                        child: Text(
                          widget.summary!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11.5, color: AppColors.textMuted),
                        ),
                      )
                    else
                      const Spacer(),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: const Icon(Icons.expand_more,
                          size: 20, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: _open
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Column(children: _buildRows()),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      );
    }

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            ..._buildRows(),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildRows() {
    final stats = widget.stats;
    var maxAbs = 0.0;
    for (final s in stats) {
      final v = s.hkd.abs();
      if (v > maxAbs) maxAbs = v;
    }

    var cum = 0.0;
    final rows = <Widget>[];
    for (final s in stats) {
      cum += s.hkd;
      final label = widget.labelOf == null ? s.label : widget.labelOf!(s.label);
      final isPos = s.hkd > 0;
      final isNeg = s.hkd < 0;
      final sign = isPos ? '+' : (isNeg ? '-' : '');
      final sub = tr(
          '{n} 场 · {h}h', {'n': s.sessions, 'h': s.hours.toStringAsFixed(1)});
      final bbText =
          s.hasBb ? 'BB/h ${s.bbPerHour.toStringAsFixed(1)}' : 'BB/h —';
      final frac = maxAbs > 0 ? (s.hkd.abs() / maxAbs).clamp(0.02, 1.0) : 0.0;
      final Widget rowContent = Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13)),
                ),
                Text(
                  widget.hidden
                      ? kMaskedNumber
                      : '$sign${s.hkd.abs().toStringAsFixed(0)}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: widget.hidden
                        ? AppColors.textSecondary
                        : (isPos
                            ? AppColors.win
                            : (isNeg
                                ? AppColors.loss
                                : AppColors.textSecondary)),
                    fontFeatures: AppColors.tabular,
                  ),
                ),
                if (widget.onRowTap != null)
                  const Padding(
                    padding: EdgeInsets.only(left: 2),
                    child: Icon(Icons.chevron_right,
                        size: 15, color: AppColors.textMuted),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Text(sub,
                    style: const TextStyle(
                        fontSize: 10.5, color: AppColors.textMuted)),
                if (widget.showCumulative) ...[
                  Text(
                    ' · ${tr('累计 {v}', {
                          'v':
                              '${cum >= 0 ? '+' : ''}${cum.abs().toStringAsFixed(0)}'
                        })}',
                    style: const TextStyle(
                        fontSize: 10.5, color: AppColors.textMuted),
                  ),
                ],
                const Spacer(),
                Text(
                  widget.hidden ? kMaskedNumber : bbText,
                  style: const TextStyle(
                      fontSize: 10.5, color: AppColors.textMuted),
                ),
              ],
            ),
            if (!widget.hidden) ...[
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: SizedBox(
                  height: 3,
                  child: LayoutBuilder(
                    builder: (c, box) => Stack(
                      children: [
                        Container(color: AppColors.hairline),
                        Container(
                          width: box.maxWidth * frac,
                          color: isPos
                              ? AppColors.win.withValues(alpha: 0.45)
                              : (isNeg
                                  ? AppColors.loss.withValues(alpha: 0.45)
                                  : AppColors.hairline),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
      rows.add(widget.onRowTap == null
          ? rowContent
          : InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => widget.onRowTap!(s),
              child: rowContent,
            ));
    }
    return rows;
  }
}
