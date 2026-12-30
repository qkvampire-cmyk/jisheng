import 'dart:async';
import 'package:flutter/material.dart';
import '../l10n/i18n.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../models/poker_record.dart';
import '../models/record_segment.dart';
import '../providers/poker_provider.dart';
import '../providers/table_timer_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/app_colors.dart';
import 'record_edit_page.dart';
import 'hand_list_page.dart';
import '../widgets/time_range_filter_bar.dart';

class RecordListPage extends StatefulWidget {
  const RecordListPage({super.key});

  @override
  State<RecordListPage> createState() => _RecordListPageState();
}

class _RecordListPageState extends State<RecordListPage> {
  final ScrollController _scrollController = ScrollController();
  Timer? _autoScrollTimer;

  @override
  void dispose() {
    _scrollController.dispose();
    _autoScrollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PokerProvider>();
    final hidden = context.watch<PrivacyProvider>().hidden;
    final segments = provider.filteredSegments;

    return Column(
      children: [
        if (segments.isNotEmpty)
          _NetHeroCard(
            provider: provider,
            records: _allRecords(segments),
            hidden: hidden,
          ),
        TimeRangeFilterBar(
          label: tr('时间范围：'),
          provider: provider,
          showLocationFilter: true,
        ),
        const _TableTimerBar(),
        Expanded(
          child: provider.isLoading
              ? const Center(child: CircularProgressIndicator())
              : segments.isEmpty
                  ? _buildEmptyState(provider)
                  : _buildList(provider, segments),
        ),
        if (segments.isNotEmpty)
          _buildBottomSummary(provider, _allRecords(segments), hidden),
      ],
    );
  }

  List<PokerRecord> _allRecords(List<RecordSegment> segments) =>
      [for (final s in segments) ...s.records];

  /// 按行程段构建列表：段内记录卡片 + 段内加线间隙 + 段尾分界线
  Widget _buildList(PokerProvider provider, List<RecordSegment> segments) {
    final children = <Widget>[];
    // 列表最顶部：未封顶 → 终止线加号；已封顶 → 终止条（新记录将自动开新行程）
    if (provider.tripEnded) {
      children.add(_TripEndedBar(
        onCancel: () => provider.clearTripEnded(),
      ));
    } else {
      children.add(_InsertGap(
        record: segments.first.records.first,
        onInsert: () => provider.markTripEnded(),
      ));
    }
    for (var s = 0; s < segments.length; s++) {
      final seg = segments[s];
      final recs = seg.records;
      for (var i = 0; i < recs.length; i++) {
        children.add(_DragTargetCard(
          record: recs[i],
          onBreakDropped: (anchor, target, above) =>
              provider.moveBreak(anchor, target, above),
        ));
        if (i < recs.length - 1) {
          children.add(_InsertGap(
            record: recs[i],
            onInsert: () => provider.insertBreakAt(recs[i]),
          ));
        }
      }
      // 段尾分界线（描述本段）；最后一段的尾线为纯展示条，不可拖
      final isLast = s == segments.length - 1;
      final lineAnchorId = isLast ? null : segments[s + 1].records.first.id;
      children.add(_BreakBar(
        segment: seg,
        lineAnchorId: lineAnchorId,
        onDelete: isLast
            ? null
            : () => _confirmDeleteBreak(context, provider, lineAnchorId!, seg),
        onDragUpdate: _handleDragUpdate,
        onDragStopped: _stopAutoScroll,
      ));
    }
    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      children: children,
    );
  }

  // ========== 拖拽自动滚动 ==========

  void _handleDragUpdate(DragUpdateDetails d) {
    final dy = d.globalPosition.dy;
    final h = MediaQuery.of(context).size.height;
    if (dy < 120) {
      _startAutoScroll(-10);
    } else if (dy > h - 120) {
      _startAutoScroll(10);
    } else {
      _stopAutoScroll();
    }
  }

  void _startAutoScroll(int delta) {
    if (_autoScrollTimer != null) return;
    _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      final c = _scrollController;
      if (!c.hasClients) return;
      final next = c.offset + delta;
      if (next <= 0) {
        c.jumpTo(0);
        _stopAutoScroll();
      } else if (next >= c.position.maxScrollExtent) {
        c.jumpTo(c.position.maxScrollExtent);
        _stopAutoScroll();
      } else {
        c.jumpTo(next);
      }
    });
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
  }

  Future<void> _confirmDeleteBreak(BuildContext context, PokerProvider provider,
      int lineAnchorId, RecordSegment seg) async {
    final label = seg.isUngrouped ? tr('未分组') : tr('行程 {n}', {'n': seg.tripNo});
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('删除分界？')),
        content: Text(tr('删除后，下方相邻记录段将并入「{label}」，合并为一个行程', {'label': label})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('合并')),
          ),
        ],
      ),
    );
    if (ok == true) await provider.deleteBreak(lineAnchorId);
  }

  Widget _buildEmptyState(PokerProvider provider) {
    final filtered = provider.records.isNotEmpty;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
              filtered
                  ? Icons.filter_alt_off_outlined
                  : Icons.receipt_long_outlined,
              size: 64,
              color: AppColors.emptyIcon),
          const SizedBox(height: 16),
          Text(filtered ? tr('当前筛选条件下暂无记录') : tr('暂无记账记录'),
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 16)),
          const SizedBox(height: 8),
          Text(filtered ? tr('试试切换场地或时间范围') : tr('点击右下角 + 号添加第一条记录'),
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _buildBottomSummary(
      PokerProvider provider, List<PokerRecord> records, bool hidden) {
    final netHKD = provider.totalNetProfitHKD(records);
    final hkdColor = hidden
        ? AppColors.textSecondary
        : (netHKD > 0
            ? AppColors.mint
            : (netHKD < 0 ? AppColors.coral : AppColors.textSecondary));

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceTint,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('净盈亏'),
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textMuted)),
              const SizedBox(height: 2),
              Text(
                hidden
                    ? '$kMaskedNumber HKD'
                    : '${netHKD >= 0 ? '+' : '-'}${netHKD.abs().toStringAsFixed(0)} HKD',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: hkdColor,
                    fontFeatures: AppColors.tabular),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 插入位置高亮指示线（拖拽悬停时显示在卡片上/下边缘）
class _InsertIndicator extends StatelessWidget {
  const _InsertIndicator();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 2,
      margin: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.mint,
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }
}

/// 账单卡片 — 点击进编辑页；同时作为行程分界线拖拽落点（悬停高亮插入位置）
class _DragTargetCard extends StatefulWidget {
  final PokerRecord record;
  final void Function(int lineAnchorId, PokerRecord target, bool above)
      onBreakDropped;

  const _DragTargetCard({required this.record, required this.onBreakDropped});

  @override
  State<_DragTargetCard> createState() => _DragTargetCardState();
}

class _DragTargetCardState extends State<_DragTargetCard> {
  final GlobalKey _cardKey = GlobalKey();
  bool _hoverUp = false;
  bool _hoverDown = false;

  /// 指针在卡片上半 → 线插到卡片上方（above=true）
  bool _isAbove(Offset globalPos) {
    final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return true;
    final centerY = box.localToGlobal(Offset(0, box.size.height / 2)).dy;
    return globalPos.dy < centerY;
  }

  void _setHover(Offset globalPos) {
    final above = _isAbove(globalPos);
    if (above != _hoverUp || !above != _hoverDown) {
      setState(() {
        _hoverUp = above;
        _hoverDown = !above;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final provider = context.read<PokerProvider>();
    final hidden = context.watch<PrivacyProvider>().hidden;
    final rate = provider.exchangeRate;
    final isProfit = record.isProfit;
    final color = isProfit ? AppColors.win : AppColors.loss;
    final hkdAmount = record.getAmountIn('HKD', rate);
    final cnyAmount = record.displayCny(rate);

    return DragTarget<int>(
      onWillAcceptWithDetails: (d) {
        _setHover(d.offset);
        return true;
      },
      onMove: (d) => _setHover(d.offset),
      onLeave: (_) {
        if (_hoverUp || _hoverDown) {
          setState(() {
            _hoverUp = false;
            _hoverDown = false;
          });
        }
      },
      onAcceptWithDetails: (d) {
        final above = _isAbove(d.offset);
        setState(() {
          _hoverUp = false;
          _hoverDown = false;
        });
        widget.onBreakDropped(d.data, record, above);
      },
      builder: (context, candidates, _) {
        final dragging = candidates.isNotEmpty;
        return Column(
          children: [
            if (dragging && _hoverUp) const _InsertIndicator(),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _TimelineRail(isProfit: isProfit),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Card(
                      key: _cardKey,
                      elevation: 1,
                      margin: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(color: AppColors.cardBorder)),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  RecordEditPage(existingRecord: record),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${DateFormat('yyyy-MM-dd HH:mm').format(record.recordTime)} · ${record.duration.toStringAsFixed(1)}h',
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: AppColors.textSecondary),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${record.location} · ${record.blindLevel}',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textMuted),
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
                                        : '${isProfit ? '+' : '-'}${hkdAmount.abs().toStringAsFixed(0)} HKD',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                      color: hidden
                                          ? AppColors.textSecondary
                                          : color,
                                      fontFeatures: AppColors.tabular,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    hidden
                                        ? '$kMaskedNumber CNY'
                                        : '${isProfit ? '+' : '-'}${cnyAmount.abs().toStringAsFixed(0)} CNY',
                                    style: TextStyle(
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
                    ),
                  ),
                ],
              ),
            ),
            if (dragging && _hoverDown) const _InsertIndicator(),
          ],
        );
      },
    );
  }
}

/// 顶部终止条：行程已封顶，新记录将自动开启新行程；× 取消封顶
class _TripEndedBar extends StatelessWidget {
  final VoidCallback onCancel;
  const _TripEndedBar({required this.onCancel});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceTint,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          const Icon(Icons.flag_outlined, size: 13, color: AppColors.gold),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              tr('行程已结束 · 新记录将开启新行程'),
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AppColors.gold),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          InkWell(
            onTap: onCancel,
            borderRadius: BorderRadius.circular(4),
            child: const Padding(
              padding: EdgeInsets.all(2),
              child: Icon(Icons.close, size: 13, color: AppColors.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

/// 段内加线间隙：时间轴上的小 + 节点，整行可点 = 在该记录下方插入行程终止线
class _InsertGap extends StatelessWidget {
  final PokerRecord record;
  final VoidCallback onInsert;

  const _InsertGap({required this.record, required this.onInsert});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        onTap: onInsert,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 132,
          height: 20,
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      top: 0,
                      bottom: 0,
                      child: Container(width: 1, color: AppColors.hairline),
                    ),
                    Container(
                      width: 16,
                      height: 16,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.pageBg,
                        border: Border.all(color: AppColors.hairline),
                      ),
                      child: const Icon(Icons.add,
                          size: 10, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

/// 行程分界线：通栏窄条，左侧行程信息 + 右侧小计盈亏
/// 长按拖动可调整边界位置；右侧 × 删除分界（合并行程）
class _BreakBar extends StatelessWidget {
  final RecordSegment segment;
  final int? lineAnchorId; // null = 底部纯展示条（不可拖/不可删）
  final VoidCallback? onDelete;
  final void Function(DragUpdateDetails details)? onDragUpdate;
  final VoidCallback? onDragStopped;

  const _BreakBar({
    required this.segment,
    this.lineAnchorId,
    this.onDelete,
    this.onDragUpdate,
    this.onDragStopped,
  });

  Widget _buildContent({bool floating = false, bool hidden = false}) {
    final seg = segment;
    final label = seg.isUngrouped ? tr('未分组') : tr('行程 {n}', {'n': seg.tripNo});
    final dateRange =
        '${DateFormat('M/d').format(seg.start)}–${DateFormat('M/d').format(seg.end)}';
    final net = seg.netHKD;
    final netColor = hidden
        ? AppColors.textMuted
        : (net >= 0 ? AppColors.win : AppColors.loss);
    final isUngrouped = seg.isUngrouped;

    return Container(
      height: 30,
      padding: const EdgeInsets.only(right: 4),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.gold.withValues(alpha: 0.28)),
        ),
        boxShadow: floating
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.15),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            height: 30,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(width: 1, height: 30, color: AppColors.hairline),
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                      color: AppColors.gold, shape: BoxShape.circle),
                ),
              ],
            ),
          ),
          Icon(
            lineAnchorId == null ? Icons.more_horiz : Icons.drag_indicator,
            size: 14,
            color: AppColors.textMuted,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              tr('{label} · {range} · {d}天',
                  {'label': label, 'range': dateRange, 'd': seg.days}),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color:
                    isUngrouped ? AppColors.textMuted : AppColors.textSecondary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(tr('小计'),
              style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
          const SizedBox(width: 4),
          Text(
            hidden
                ? '$kMaskedNumber HKD'
                : '${net >= 0 ? '+' : ''}${net.abs().toStringAsFixed(0)} HKD',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isUngrouped ? AppColors.textMuted : netColor,
              fontFeatures: AppColors.tabular,
            ),
          ),
          if (onDelete != null) ...[
            const SizedBox(width: 4),
            InkWell(
              onTap: onDelete,
              borderRadius: BorderRadius.circular(4),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(Icons.close, size: 13, color: AppColors.textMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hidden = context.watch<PrivacyProvider>().hidden;
    if (lineAnchorId == null) {
      return Padding(
        padding: EdgeInsets.zero,
        child: _buildContent(hidden: hidden),
      );
    }
    return LongPressDraggable<int>(
      data: lineAnchorId,
      feedback: Material(
        type: MaterialType.transparency,
        child: _buildContent(floating: true, hidden: hidden),
      ),
      childWhenDragging: Opacity(
        opacity: 0.3,
        child: Padding(
          padding: EdgeInsets.zero,
          child: _buildContent(hidden: hidden),
        ),
      ),
      onDragUpdate: onDragUpdate,
      onDragEnd: (_) => onDragStopped?.call(),
      onDraggableCanceled: (_, __) => onDragStopped?.call(),
      child: Padding(
        padding: EdgeInsets.zero,
        child: _buildContent(hidden: hidden),
      ),
    );
  }
}

/// 上桌计时条 — 筛选栏下方通栏
/// 未计时：一行「上桌计时」按钮；计时中：墨绿底实时走秒 + 「下桌」
class _TableTimerBar extends StatefulWidget {
  const _TableTimerBar();

  @override
  State<_TableTimerBar> createState() => _TableTimerBarState();
}

class _TableTimerBarState extends State<_TableTimerBar> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker(context.read<TableTimerProvider>());
  }

  /// 走秒中每秒刷新显示；暂停/停止则停掉 ticker（只重建本组件，不影响列表）
  void _syncTicker(TableTimerProvider timer) {
    if (timer.isTicking && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!timer.isTicking && _ticker != null) {
      _ticker!.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final timer = context.watch<TableTimerProvider>();
    _syncTicker(timer);
    if (timer.isRunning) return _buildRunning(context, timer);
    return _buildIdle(context);
  }

  /// 未计时状态：低调的「上桌计时」按钮
  Widget _buildIdle(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: SizedBox(
        width: double.infinity,
        height: 40,
        child: OutlinedButton.icon(
          onPressed: () => context.read<TableTimerProvider>().start(),
          icon: const Icon(Icons.timer_outlined, size: 18),
          label: Text(tr('打卡'), style: TextStyle(fontSize: 14)),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.gold,
            side: BorderSide(color: AppColors.gold.withValues(alpha: 0.45)),
            shape: const StadiumBorder(),
          ),
        ),
      ),
    );
  }

  /// 计时中状态：墨绿底 + 实时走秒 + 「暂停」「收工」
  /// 暂停中整条转暖灰、走秒冻结，右侧变「继续」「收工」
  Widget _buildRunning(BuildContext context, TableTimerProvider timer) {
    final paused = timer.isPaused;
    final d = timer.elapsed; // 净工时（暂停时为冻结值）
    final hh = d.inHours.toString().padLeft(2, '0');
    final mm = (d.inMinutes % 60).toString().padLeft(2, '0');
    final ss = (d.inSeconds % 60).toString().padLeft(2, '0');
    final bg = paused ? AppColors.surfaceTint : AppColors.cardBg;
    final fg = paused ? AppColors.textSecondary : AppColors.mint;
    final sub = AppColors.textMuted;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          Icon(
            paused ? Icons.pause_circle_outline : Icons.timer,
            size: 16,
            color: fg,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    paused ? tr('已暂停') : tr('工时'),
                    style: TextStyle(color: sub, fontSize: 13),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$hh:$mm:$ss',
                    style: TextStyle(
                      color: fg,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppColors.tabular,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: tr('本场牌谱'),
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            onPressed: () {
              final ms = timer.startTime?.millisecondsSinceEpoch;
              if (ms == null) return;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      HandListPage(sessionKey: ms, title: tr('本场牌谱')),
                ),
              );
            },
            icon: Icon(Icons.style_outlined, size: 18, color: sub),
          ),
          SizedBox(
            height: 36,
            child: OutlinedButton(
              onPressed: paused
                  ? () => context.read<TableTimerProvider>().resume()
                  : () => context.read<TableTimerProvider>().pause(),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.gold,
                side: BorderSide(color: AppColors.gold.withValues(alpha: 0.45)),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                minimumSize: const Size(0, 34),
                shape: const StadiumBorder(),
                textStyle:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
              ),
              child: Text(paused ? tr('继续') : tr('暂停')),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 36,
            child: FilledButton(
              onPressed: () => _finish(context),
              style: FilledButton.styleFrom(
                backgroundColor: paused ? AppColors.gold : AppColors.mint,
                foregroundColor: const Color(0xFF04150E),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                minimumSize: const Size(0, 34),
                shape: const StadiumBorder(),
                textStyle:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              child: Text(tr('收工')),
            ),
          ),
        ],
      ),
    );
  }

  /// 下桌：兜底确认（净工时不足5分钟=疑似误触 / 超12小时=疑似忘按）→ 停止计时 → 跳新增记账页（净时长为预填时长）
  Future<void> _finish(BuildContext context) async {
    final timer = context.read<TableTimerProvider>();
    final d = timer.elapsed; // 净工时
    final rest = timer.restTotal; // 累计休息（含当前这段未结束的暂停）

    if (d < const Duration(minutes: 5) || d > const Duration(hours: 12)) {
      final hint = d < const Duration(minutes: 5)
          ? tr('本次净工时不足 5 分钟，确定收工吗？')
          : tr('本次净工时已超过 12 小时，确定收工吗？');
      final restLine = rest >= const Duration(minutes: 1)
          ? tr('\n中间休息 {n} 分钟，时长已扣除。', {'n': rest.inMinutes})
          : '';
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('收工记一局？')),
          content: Text('$hint$restLine'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: Text(tr('取消本次计时')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'finish'),
              child: Text(tr('收工')),
            ),
          ],
        ),
      );
      if (action == 'cancel') {
        await timer.cancel();
        return;
      }
      if (action == null) return; // 点外部关闭 → 保持计时
    }

    final sessionKey = timer.startTime?.millisecondsSinceEpoch;
    final snap = timer.snapshot(); // 记账未保存时恢复用
    final duration = await timer.stop();
    if (!context.mounted) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RecordEditPage(
          initialDuration: duration.inMinutes / 60.0,
          restMinutes: rest.inMinutes,
          sessionKey: sessionKey,
        ),
      ),
    );
    // 记账页返回但没保存 = 本次不记录（方案A）：计时直接结束，
    // 底部给一次「恢复计时」的反悔窗口（恢复成暂停态，工时冻在收工那刻）
    if (saved != true && snap != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('本次未记录，已结束计时')),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: tr('恢复计时'),
            onPressed: () => timer.restore(snap),
          ),
        ),
      );
    }
  }
}

/// 顶部 Hero 卡：累计净盈亏（HKD）+ 折合人民币 + 三指标（场次 / 时长 / 胜率）
class _NetHeroCard extends StatelessWidget {
  final PokerProvider provider;
  final List<PokerRecord> records;
  final bool hidden;

  const _NetHeroCard({
    required this.provider,
    required this.records,
    required this.hidden,
  });

  @override
  Widget build(BuildContext context) {
    final netHKD = provider.totalNetProfitHKD(records);
    final netCNY = provider.totalNetProfitCNY(records);
    final sessions = provider.totalSessions(records);
    final hours = provider.totalDuration(records);
    final profit = provider.profitSessions(records);
    final decided = profit + provider.lossSessions(records);
    final winRate =
        decided > 0 ? '${(profit / decided * 100).toStringAsFixed(1)}%' : '—';
    final isWin = netHKD > 0;
    final isLoss = netHKD < 0;
    final sign = isWin ? '+' : (isLoss ? '-' : '');
    final amountColor = hidden
        ? AppColors.textSecondary
        : (isWin
            ? AppColors.mint
            : (isLoss ? AppColors.coral : AppColors.textSecondary));

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                    color: AppColors.gold, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(tr('累计净盈亏'),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: const Text('HKD',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: AppColors.gold)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              hidden
                  ? kMaskedNumber
                  : '$sign${netHKD.abs().toStringAsFixed(0)}',
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w700,
                color: amountColor,
                fontFeatures: AppColors.tabular,
                height: 1.08,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hidden
                ? '$kMaskedNumber CNY'
                : tr('折合人民币 {v}', {
                    'v':
                        '${netCNY >= 0 ? '+' : '-'}¥${netCNY.abs().toStringAsFixed(0)}',
                  }),
            style: const TextStyle(
                fontSize: 12,
                color: AppColors.textMuted,
                fontFeatures: AppColors.tabular),
          ),
          const SizedBox(height: 10),
          Container(height: 1, color: AppColors.hairline),
          const SizedBox(height: 10),
          Row(
            children: [
              _stat(tr('本区间'), tr('{n} 场', {'n': sessions})),
              _divider(),
              _stat(tr('总时长'), '${hours.toStringAsFixed(1)}h'),
              _divider(),
              _stat(tr('胜率'), winRate),
            ],
          ),
        ],
      ),
    );
  }

  Widget _divider() =>
      Container(width: 1, height: 26, color: AppColors.hairline);

  Widget _stat(String label, String value) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style:
                    const TextStyle(fontSize: 11, color: AppColors.textMuted)),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
                fontFeatures: AppColors.tabular,
              ),
            ),
          ],
        ),
      );
}

/// 时间轴轨道：竖线 + 居中筹码节点（绿=盈利 / 红=亏损）
class _TimelineRail extends StatelessWidget {
  final bool isProfit;

  const _TimelineRail({required this.isProfit});

  @override
  Widget build(BuildContext context) {
    final c = isProfit ? AppColors.mint : AppColors.coral;
    return SizedBox(
      width: 22,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 0,
            bottom: 0,
            child: Container(width: 1, color: AppColors.hairline),
          ),
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.pageBg,
              border: Border.all(color: c, width: 2),
            ),
            child: Center(
              child: Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(shape: BoxShape.circle, color: c),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
