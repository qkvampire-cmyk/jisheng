import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/i18n.dart';
import '../models/record_segment.dart';
import '../models/travel_expense.dart';
import '../providers/poker_provider.dart';
import '../providers/privacy_provider.dart';
import '../providers/travel_expense_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/app_appbar.dart';
import 'travel_expense_edit_page.dart';

/// 行程开销：独立模块（机票/高铁/酒店/餐饮…），按行程结算
class TravelExpensePage extends StatefulWidget {
  const TravelExpensePage({super.key});

  @override
  State<TravelExpensePage> createState() => _TravelExpensePageState();
}

class _TravelExpensePageState extends State<TravelExpensePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<TravelExpenseProvider>().load();
    });
  }

  String _fmt(double v) {
    final a = v.abs();
    if (a >= 100) return a.toStringAsFixed(0);
    return a.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '');
  }

  String _range(RecordSegment s) =>
      '${s.start.month}/${s.start.day}\u2013${s.end.month}/${s.end.day}';

  String _signed(double v) {
    final sign = v > 0 ? '+' : (v < 0 ? '-' : '');
    return '$sign${_fmt(v)}';
  }

  Future<void> _openEdit([TravelExpense? e]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TravelExpenseEditPage(existing: e)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final exp = context.watch<TravelExpenseProvider>();
    final poker = context.watch<PokerProvider>();
    final hidden = context.watch<PrivacyProvider>().hidden;
    final rate = poker.exchangeRate;
    final expenses = exp.records;
    final segs = poker.allSegments;

    // 分桶：trip_id=0 → 当前行程；null → 不关联
    final byTrip = <int, List<TravelExpense>>{};
    for (final e in expenses) {
      final key = e.tripId ?? kExpenseUnlinked;
      byTrip.putIfAbsent(key, () => []).add(e);
    }

    final segKeys = <int>{for (final s in segs) s.tripId ?? 0};
    // 记录里已不存在的 trip_id 的开销 → 归到「未关联」，避免静默丢单
    byTrip.keys.toList().forEach((k) {
      if (k != kExpenseUnlinked && !segKeys.contains(k)) {
        byTrip
            .putIfAbsent(kExpenseUnlinked, () => [])
            .addAll(byTrip.remove(k)!);
      }
    });

    final totalCny = expenses.fold<double>(0, (s, e) => s + e.cnyValue(rate));

    return Scaffold(
      appBar: AppAppBar(title: tr('行程开销')),
      floatingActionButton: SizedBox(
        width: 46,
        height: 46,
        child: FloatingActionButton(
          onPressed: () => _openEdit(),
          child: const Icon(Icons.add),
        ),
      ),
      body: expenses.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.luggage_outlined,
                      size: 64, color: AppColors.emptyIcon),
                  const SizedBox(height: 16),
                  Text(tr('还没有行程开销'),
                      style: TextStyle(
                          color: AppColors.textSecondary, fontSize: 16)),
                  const SizedBox(height: 8),
                  Text(tr('机票 / 高铁 / 酒店 / 餐饮，记一笔就能按行程核算'),
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 13)),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: () => _openEdit(),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(tr('记一笔开销')),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
              children: [
                _buildHero(totalCny, expenses.length, hidden),
                const SizedBox(height: 16),
                _buildCategoryCard(expenses, rate, totalCny, hidden),
                const SizedBox(height: 16),
                ..._buildTripBlocks(segs, byTrip, rate, hidden),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    tr('全程按人民币结算：开销按录入时汇率折人民币，牌局按每场人民币金额，相减得净收益'),
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildHero(double totalCny, int count, bool hidden) {
    return Card(
      elevation: 1,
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
                Text(tr('累计开销（人民币）'),
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSecondary)),
                const SizedBox(height: 6),
                Text(
                  hidden ? kMaskedNumber : _fmt(totalCny),
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontFeatures: AppColors.tabular,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 12),
                Container(height: 1, color: AppColors.hairline),
                const SizedBox(height: 8),
                Text(tr('共 {n} 笔', {'n': count}),
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryCard(
      List<TravelExpense> expenses, double rate, double totalCny, bool hidden) {
    final sums = <String, double>{};
    for (final e in expenses) {
      sums[e.category] = (sums[e.category] ?? 0) + e.cnyValue(rate);
    }
    if (sums.isEmpty) return const SizedBox.shrink();
    final entries = sums.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maxV = entries.first.value;

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('按类别（人民币）'),
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            ...entries.map((en) {
              final pct = totalCny > 0
                  ? (en.value / totalCny * 100).toStringAsFixed(0)
                  : '0';
              final frac = maxV > 0 ? (en.value / maxV).clamp(0.02, 1.0) : 0.0;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(tr(en.key),
                              style: const TextStyle(fontSize: 13)),
                        ),
                        Text(
                          hidden
                              ? kMaskedNumber
                              : '${_fmt(en.value)}  ·  $pct%',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            fontFeatures: AppColors.tabular,
                          ),
                        ),
                      ],
                    ),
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
                                color: AppColors.seed.withValues(alpha: 0.35),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  /// 每个行程一段：头部结算（牌局盈亏 − 开销 = 净收益）+ 该行程的开销明细
  List<Widget> _buildTripBlocks(List<RecordSegment> segs,
      Map<int, List<TravelExpense>> byTrip, double rate, bool hidden) {
    final widgets = <Widget>[];
    for (final seg in segs) {
      final key = seg.tripId ?? 0;
      final items = byTrip[key] ?? const <TravelExpense>[];
      // 没有开销的行程不出卡（这个模块是花销核算，空行程只会稀释列表）
      if (items.isEmpty) continue;
      widgets.add(_buildTripBlock(
        title:
            seg.tripId == null ? tr('当前行程') : tr('行程 {n}', {'n': seg.tripNo}),
        dateRange: _range(seg),
        days: seg.days,
        pokerNetCny:
            seg.records.fold<double>(0, (s, r) => s + r.displayCny(rate)),
        items: items,
        rate: rate,
        hidden: hidden,
        showSettlement: true,
      ));
      widgets.add(const SizedBox(height: 12));
    }
    final unlinked = byTrip[kExpenseUnlinked] ?? const <TravelExpense>[];
    if (unlinked.isNotEmpty) {
      widgets.add(_buildTripBlock(
        title: tr('未关联行程'),
        dateRange: '',
        days: 0,
        pokerNetCny: 0,
        items: unlinked,
        rate: rate,
        hidden: hidden,
        showSettlement: false,
      ));
      widgets.add(const SizedBox(height: 12));
    }
    return widgets;
  }

  Widget _buildTripBlock({
    required String title,
    required String dateRange,
    required int days,
    required double pokerNetCny,
    required List<TravelExpense> items,
    required double rate,
    required bool hidden,
    required bool showSettlement,
  }) {
    // 统一人民币口径：牌局盈亏按每场人民币金额，开销按录入时汇率折人民币
    final expCny = items.fold<double>(0, (s, e) => s + e.cnyValue(rate));
    final net = pokerNetCny - expCny;
    final netColor = net > 0
        ? AppColors.win
        : (net < 0 ? AppColors.loss : AppColors.textSecondary);

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            color: AppColors.surfaceTint,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(title,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                    if (showSettlement)
                      Text(
                        hidden ? kMaskedNumber : '${_signed(net)} CNY',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: hidden ? AppColors.textSecondary : netColor,
                          fontFeatures: AppColors.tabular,
                        ),
                      )
                    else
                      Text(
                        hidden ? kMaskedNumber : '-${_fmt(expCny)} CNY',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                          fontFeatures: AppColors.tabular,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        [
                          if (dateRange.isNotEmpty) dateRange,
                          if (days > 0) tr('{n}天', {'n': days}),
                        ].join(' · '),
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textMuted),
                      ),
                    ),
                    if (showSettlement)
                      Text(
                        tr('牌局 {p} · 开销 {e}', {
                          'p': hidden ? kMaskedNumber : _signed(pokerNetCny),
                          'e': hidden
                              ? kMaskedNumber
                              : (items.isEmpty ? '—' : '-${_fmt(expCny)}'),
                        }),
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textMuted),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Text(tr('这一趟还没记开销'),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textMuted)),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 8, 6),
              child: Column(
                children:
                    items.map((e) => _expenseTile(e, rate, hidden)).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _expenseTile(TravelExpense e, double rate, bool hidden) {
    return InkWell(
      onTap: () => _openEdit(e),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            SizedBox(
              width: 38,
              child: Text('${e.spentAt.month}/${e.spentAt.day}',
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.textMuted)),
            ),
            Text(tr(e.category), style: const TextStyle(fontSize: 13)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                e.remark ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    hidden ? kMaskedNumber : '-${_fmt(e.cnyValue(rate))} CNY',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppColors.tabular,
                    ),
                  ),
                  if (!hidden && e.currency != 'CNY')
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        '(${_fmt(e.amount)} ${e.currency})',
                        style: const TextStyle(
                            fontSize: 10.5, color: AppColors.textMuted),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
