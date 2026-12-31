import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../l10n/i18n.dart';
import '../models/poker_record.dart';
import '../providers/poker_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/app_appbar.dart';
import 'record_edit_page.dart';

/// 统计切片明细页：统计页「按场地 / 按盲注 / 按星期 / 按月」点某一行进来，
/// 列出该组在当前时间范围内的全部场次（口径与统计页那行数字完全一致）。
class SliceDetailPage extends StatelessWidget {
  final String title;
  final bool Function(PokerRecord r) match;

  const SliceDetailPage({super.key, required this.title, required this.match});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PokerProvider>();
    final hidden = context.watch<PrivacyProvider>().hidden;
    final rate = provider.exchangeRate;
    final records = provider.timeFilteredRecords.where(match).toList()
      ..sort((a, b) => b.recordTime.compareTo(a.recordTime));

    return Scaffold(
      appBar: AppAppBar(title: title),
      body: records.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.filter_alt_off_outlined,
                      size: 56, color: AppColors.emptyIcon),
                  const SizedBox(height: 12),
                  Text(tr('当前筛选条件下暂无记录'),
                      style: const TextStyle(
                          color: AppColors.textSecondary, fontSize: 15)),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _SummaryCard(
                    provider: provider, records: records, hidden: hidden),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 6),
                  child: Text(
                    tr('共 {n} 场 · 按时间倒序', {'n': records.length}),
                    style: const TextStyle(
                        fontSize: 11.5, color: AppColors.textMuted),
                  ),
                ),
                for (final r in records)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _RecordRow(record: r, rate: rate, hidden: hidden),
                  ),
              ],
            ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final PokerProvider provider;
  final List<PokerRecord> records;
  final bool hidden;

  const _SummaryCard({
    required this.provider,
    required this.records,
    required this.hidden,
  });

  @override
  Widget build(BuildContext context) {
    final netHKD = provider.totalNetProfitHKD(records);
    final netCNY = provider.totalNetProfitCNY(records);
    final hours = provider.totalDuration(records);
    final profitCount = provider.profitSessions(records);
    final decided = profitCount + provider.lossSessions(records);
    final winRate = decided > 0
        ? '${(profitCount / decided * 100).toStringAsFixed(1)}%'
        : '—';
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
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('净盈亏 (HKD)'),
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  hidden
                      ? kMaskedNumber
                      : '$sign${netHKD.abs().toStringAsFixed(0)}',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: hidden
                        ? AppColors.textSecondary
                        : (isWin
                            ? AppColors.win
                            : (isLoss
                                ? AppColors.loss
                                : AppColors.textSecondary)),
                    fontFeatures: AppColors.tabular,
                    height: 1.15,
                  ),
                ),
                if (!hidden) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${netCNY >= 0 ? '+' : '-'}¥${netCNY.abs().toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                      fontFeatures: AppColors.tabular,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  tr('{n} 场 · 总时长 {h}h · 胜率 {r}', {
                    'n': records.length,
                    'h': hours.toStringAsFixed(1),
                    'r': winRate,
                  }),
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                    fontFeatures: AppColors.tabular,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  final PokerRecord record;
  final double rate;
  final bool hidden;

  const _RecordRow({
    required this.record,
    required this.rate,
    required this.hidden,
  });

  @override
  Widget build(BuildContext context) {
    final isProfit = record.isProfit;
    final isLoss = record.amount < 0;
    // 保本（0）不带符号也不染红绿，避免显示成 -0
    final color = record.amount == 0
        ? AppColors.textSecondary
        : (isProfit ? AppColors.win : AppColors.loss);
    final sign = isProfit ? '+' : (isLoss ? '-' : '');
    final hkdAmount = record.getAmountIn('HKD', rate);
    final cnyAmount = record.displayCny(rate);

    return Card(
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.cardBorder),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => RecordEditPage(existingRecord: record),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${DateFormat('yyyy-MM-dd HH:mm').format(record.recordTime)} · ${record.duration.toStringAsFixed(1)}h',
                      style: const TextStyle(
                          fontSize: 13, color: AppColors.textSecondary),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${record.location} · ${record.blindLevel}',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textMuted),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    hidden
                        ? '$kMaskedNumber HKD'
                        : '$sign${hkdAmount.abs().toStringAsFixed(0)} HKD',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: hidden ? AppColors.textSecondary : color,
                      fontFeatures: AppColors.tabular,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    hidden
                        ? '$kMaskedNumber CNY'
                        : '$sign${cnyAmount.abs().toStringAsFixed(0)} CNY',
                    style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                        fontFeatures: AppColors.tabular),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
