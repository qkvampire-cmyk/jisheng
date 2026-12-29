import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../l10n/i18n.dart';
import 'package:provider/provider.dart';
import '../models/hand_history.dart';
import '../providers/hand_history_provider.dart';
import '../providers/poker_provider.dart';
import '../providers/table_timer_provider.dart';
import '../theme/app_colors.dart';
import '../utils/hand_engine.dart';
import '../widgets/app_appbar.dart';
import '../widgets/playing_card.dart';
import 'hand_recorder_page.dart';
import 'hand_setup_page.dart';
import 'hand_view_page.dart';

/// 牌谱列表：按场次（recordId / 打卡 sessionKey）筛选，或全部
class HandListPage extends StatelessWidget {
  final int? recordId;
  final int? sessionKey;
  final String? title;

  HandListPage({
    super.key,
    this.recordId,
    this.sessionKey,
    this.title,
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<HandHistoryProvider>();
    final timer = context.watch<TableTimerProvider>();
    final effSessionKey = sessionKey ??
        (recordId == null && timer.isRunning
            ? timer.startTime?.millisecondsSinceEpoch
            : null);
    final hands =
        provider.forSession(recordId: recordId, sessionKey: sessionKey);

    return Scaffold(
      appBar: AppAppBar(title: title ?? tr('牌谱')),
      body: provider.isLoading && hands.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : (provider.loadError != null && hands.isEmpty)
              ? _buildError(context)
              : hands.isEmpty
                  ? _buildEmpty(context, effSessionKey)
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
                      itemCount: hands.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (ctx, i) => _handCard(context, hands[i]),
                    ),
      floatingActionButton: SizedBox(
        width: 46,
        height: 46,
        child: FloatingActionButton(
          onPressed: () => _newHand(context, effSessionKey),
          child: const Icon(Icons.add, size: 22),
        ),
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    final provider = context.read<HandHistoryProvider>();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 56, color: AppColors.loss),
            const SizedBox(height: 12),
            Text(tr('牌谱读取失败'),
                style: TextStyle(color: AppColors.textSecondary, fontSize: 16)),
            const SizedBox(height: 6),
            Text(
              provider.loadError ?? '',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => provider.load(),
              child: Text(tr('重试')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty(BuildContext context, int? effSessionKey) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.style_outlined,
              size: 64, color: AppColors.emptyIcon),
          const SizedBox(height: 16),
          Text(tr('还没有牌谱'),
              style: TextStyle(color: AppColors.textSecondary, fontSize: 16)),
          const SizedBox(height: 8),
          Text(tr('记录一手关键牌，复盘时一眼看清位置和行动'),
              style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () => _newHand(context, effSessionKey),
            icon: const Icon(Icons.add, size: 18),
            label: Text(tr('记一手')),
          ),
        ],
      ),
    );
  }

  Widget _handCard(BuildContext context, HandHistory h) {
    final result = h.resultBb;
    return Card(
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          if (h.isDraft) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => HandRecorderPage(hand: h)),
            );
          } else if (h.id != null) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => HandViewPage(handId: h.id!)),
            );
          }
        },
        onLongPress: () => _confirmDelete(context, h),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              HoleCardsView(cards: h.heroCards, cardWidth: 20, cardHeight: 28),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${DateFormat('M/d HH:mm').format(h.playedAt)} · ${positionCn(h.heroSeat)} · ${fmtBb(h.effectiveBb)}BB',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${h.blinds}${h.anteBb > 0 ? ' · ANTE ${fmtBb(h.anteBb)}BB' : ''}${h.strBb > 0 ? ' · STR ${fmtBb(h.strBb)}BB' : ''}',
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (h.isDraft)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.warnBg,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppColors.warnBorder),
                  ),
                  child: Text(
                    tr('草稿'),
                    style: TextStyle(
                        fontSize: 11,
                        color: AppColors.warn,
                        fontWeight: FontWeight.w600),
                  ),
                )
              else
                Text(
                  '${result >= 0 ? '+' : '-'}${fmtBb(result.abs())} BB',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: result >= 0 ? AppColors.win : AppColors.loss,
                    fontFeatures: AppColors.tabular,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _newHand(BuildContext context, int? effSessionKey) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => HandSetupPage(
          recordId: recordId,
          sessionKey: recordId == null ? effSessionKey : null,
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, HandHistory h) async {
    if (h.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('删除牌谱？')),
        content: Text(tr('删除后无法恢复，确定要删除这手牌吗？')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('删除'), style: TextStyle(color: AppColors.loss)),
          ),
        ],
      ),
    );
    if (ok == true && h.id != null && context.mounted) {
      await context.read<HandHistoryProvider>().deleteHand(h.id!);
      // 删牌谱会重写该场次的文字牌谱备注 → 通知账单刷新
      if (context.mounted) await context.read<PokerProvider>().loadRecords();
    }
  }
}
