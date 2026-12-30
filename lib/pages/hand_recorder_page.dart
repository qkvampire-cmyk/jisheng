import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/i18n.dart';
import '../models/hand_history.dart';
import '../providers/hand_history_provider.dart';
import '../providers/poker_provider.dart';
import '../theme/app_colors.dart';
import '../utils/hand_engine.dart';
import '../widgets/app_appbar.dart';
import '../widgets/app_chip.dart';
import '../widgets/card_picker.dart';
import '../widgets/number_pad_sheet.dart';
import '../widgets/playing_card.dart';
import '../widgets/poker_table.dart';
import 'hand_view_page.dart';

/// 牌谱记录页（节点流）：按位置逐个行动 → 自动推进 → 每步可回退/撤销
class HandRecorderPage extends StatefulWidget {
  final HandHistory hand;

  const HandRecorderPage({super.key, required this.hand});

  @override
  State<HandRecorderPage> createState() => _HandRecorderPageState();
}

class _HandRecorderPageState extends State<HandRecorderPage> {
  late HandSetup _setup;
  late List<HandEvent> _events;
  late TextEditingController _noteCtrl;
  final ScrollController _crumbCtrl = ScrollController();

  List<String> _boardPick = [];
  String? _betMode; // 'bet' | 'raise'
  String? _winnerSel;

  /// 各座位摊牌亮出的牌（seat → 2 张牌）
  final Map<String, List<String>> _shownCards = {};
  int? _handId;
  bool _finalizing = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _setup = widget.hand.setup;
    _events = [...widget.hand.events];
    _noteCtrl = TextEditingController(text: widget.hand.note ?? '');
    _handId = widget.hand.id;
    _winnerSel = widget.hand.winnerSeat;
    for (final e in _events) {
      if (e.kind == 'show' && e.seat != null && e.cards.isNotEmpty) {
        _shownCards[e.seat!] = [...e.cards];
      }
    }
    // 旧版牌谱（只有 result.villainCards）：归到赢家头上
    final legacy = parseCards(widget.hand.villainCards ?? '');
    if (_shownCards.isEmpty && legacy.isNotEmpty && _winnerSel != null) {
      _shownCards[_winnerSel!] = legacy;
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _crumbCtrl.dispose();
    super.dispose();
  }

  // ========== 持久化 ==========

  HandHistory _buildHand() {
    double resultBb = 0;
    String? winnerSeat;
    List<String>? vc;
    for (var i = _events.length - 1; i >= 0; i--) {
      if (_events[i].kind == 'result') {
        resultBb = _events[i].resultBb ?? 0;
        winnerSeat = _events[i].winnerSeat;
        vc = _events[i].villainCards;
        break;
      }
    }
    final done = _events.any((e) => e.kind == 'result');
    final noteText = _noteCtrl.text.trim();
    final winnerShown = winnerSeat == null ? null : _shownCards[winnerSeat];
    return HandHistory(
      id: _handId,
      recordId: widget.hand.recordId,
      sessionKey: widget.hand.sessionKey,
      playedAt: widget.hand.playedAt,
      tableSize: _setup.tableSize,
      blinds: _setup.blinds,
      anteBb: _setup.anteBb,
      strBb: _setup.strBb,
      heroSeat: _setup.heroSeat,
      effectiveBb: _setup.effectiveBb,
      stacks: Map<String, double>.of(_setup.stacks),
      heroCards: _setup.heroCards,
      events: [..._events],
      resultBb: resultBb,
      winnerSeat: winnerSeat,
      villainCards: winnerShown == null || winnerShown.isEmpty
          ? ((vc == null || vc.isEmpty) ? null : cardsToStr(vc))
          : cardsToStr(winnerShown),
      note: noteText.isEmpty ? null : noteText,
      isDraft: !done,
      createdAt: widget.hand.createdAt,
    );
  }

  Future<void> _persist() async {
    if (!mounted) return;
    final provider = context.read<HandHistoryProvider>();
    final hand = _buildHand();
    if (_handId == null) {
      final newId = await provider.addHand(hand);
      _handId = newId;
    } else {
      await provider.updateHand(hand);
    }
    if (!mounted) return;
    // 已挂场次：牌谱变化会重写该场次的「牌谱备注」，通知账单/统计刷新
    if (hand.recordId != null) {
      await context.read<PokerProvider>().loadRecords();
    }
  }

  // ========== 步骤操作 ==========

  void _addEvent(HandEvent e) {
    setState(() {
      _events.add(e);
      _betMode = null;
      _boardPick = [];
      _dirty = true;
    });
    _persist();
    _scrollCrumbToEnd();
  }

  void _undo() {
    if (_events.isEmpty) return;
    setState(() {
      _events.removeLast();
      _betMode = null;
      _boardPick = [];
      _dirty = true;
    });
    _persist();
  }

  void _jumpTo(int index) {
    if (index < 0 || index >= _events.length) return;
    final removed = _events.sublist(index);
    setState(() {
      _events = _events.sublist(0, index);
      _betMode = null;
      _boardPick = [];
      _dirty = true;
    });
    _persist();
    _scrollCrumbToEnd();
    if (removed.isEmpty) return;
    final baseLen = _events.length;
    final label = _eventChipLabel(removed.first);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr('已回到「{label}」前，后续 {n} 步已撤销',
            {'label': label, 'n': removed.length})),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: tr('恢复'),
          onPressed: () {
            // 期间又记了新步骤 / 页面已退出 → 不允许把旧事件拼回末尾
            if (!mounted || _events.length != baseLen) return;
            setState(() => _events = [..._events, ...removed]);
            _persist();
            _scrollCrumbToEnd();
          },
        ),
      ),
    );
  }

  /// 系统返回键 = 保存并退出（撤销用顶部撤销按钮，不再用返回键当撤销）
  Future<void> _handleSystemBack() async {
    await _exit();
  }

  Future<void> _exit() async {
    final id = _handId;
    final provider = context.read<HandHistoryProvider>();
    if (_events.isEmpty && id != null) {
      if (!widget.hand.isDraft) {
        // 已结算牌谱被撤到 0 步：不静默删除，先确认
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('丢弃这手牌谱？')),
            content: Text(tr('这手牌已经结算过，但步骤已被全部撤销。退出将删除这手牌谱。')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('继续编辑')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('丢弃并退出')),
              ),
            ],
          ),
        );
        if (ok != true || !mounted) return;
      }
      // 空草稿：删掉空壳
      _handId = null;
      await provider.deleteHand(id);
    } else if (_events.isNotEmpty || _dirty) {
      await _persist();
    }
    if (mounted) Navigator.pop(context);
  }

  void _scrollCrumbToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_crumbCtrl.hasClients) return;
      _crumbCtrl.animateTo(
        _crumbCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    });
  }

  // ========== 构建 ==========

  @override
  Widget build(BuildContext context) {
    final state = replayHand(_setup, _events);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleSystemBack();
      },
      child: Scaffold(
        appBar: AppAppBar(
          title: state.phase == 'done' ? tr('牌谱') : tr('记一手牌'),
          actions: [
            IconButton(
              tooltip: tr('撤销一步'),
              icon: const Icon(Icons.undo),
              onPressed: _events.isEmpty ? null : _undo,
            ),
            IconButton(
              tooltip: tr('保存并退出'),
              icon: const Icon(Icons.close),
              onPressed: _exit,
            ),
          ],
        ),
        body: Column(
          children: [
            _buildMiniTable(state),
            _buildBreadcrumb(),
            Expanded(child: _buildPhase(state)),
          ],
        ),
      ),
    );
  }

  // ---- 迷你牌桌 ----

  Widget _buildMiniTable(HandState state) {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 6, 8, 0),
      padding: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.feltBoardTop, AppColors.feltBoardBottom],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: PokerTable(
        height: 232,
        seatWidth: 62,
        seatHeight: 64,
        seatBuilder: (ctx, seat) => _miniSeat(state, seat),
        center: _miniCenter(state),
      ),
    );
  }

  /// 翻前还没行动的盲注位显示已贴的盲注
  String _seatPostTag(HandState state, String seat) {
    if (state.street != 0 || state.folded.contains(seat)) return '';
    if (seat == 'SB') return 'POST 0.5';
    if (seat == 'BB') return 'POST 1';
    if (_setup.strBb > 0 && seat == 'UTG') {
      return 'POST ${fmtBb(_setup.strBb)}';
    }
    return '';
  }

  Widget _miniSeat(HandState state, String seat) {
    final isHero = seat == _setup.heroSeat;
    final folded = state.folded.contains(seat);
    final isActor = state.phase == 'action' && state.actor == seat;
    final row = state.currentStreetRowOf(seat);
    final actionText = row == null ? '' : actionShortCn(row.action, row.amount);
    final postTag = row == null ? _seatPostTag(state, seat) : '';
    final tag = actionText.isNotEmpty ? actionText : postTag;
    final isPost = actionText.isEmpty && postTag.isNotEmpty;
    final heroCards = parseCards(_setup.heroCards);
    final shown = state.shownCards[seat];
    // 该座位当前后手（起始筹码 − 已投入），每次行动后实时变化
    final remaining = _setup.stackOf(seat) - (state.contrib[seat] ?? 0);
    final remText = fmtBb(remaining < 0 ? 0 : remaining);
    return Opacity(
      opacity: folded ? 0.4 : 1.0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: row == null ? null : () => _jumpTo(row.eventIndex),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isHero) ...[
                  PlayingCard(
                      card: heroCards.isNotEmpty ? heroCards[0] : '',
                      width: 13,
                      height: 18),
                  const SizedBox(width: 1),
                  PlayingCard(
                      card: heroCards.length > 1 ? heroCards[1] : '',
                      width: 13,
                      height: 18),
                ] else if (shown != null && shown.isNotEmpty) ...[
                  PlayingCard(
                      card: shown.isNotEmpty ? shown[0] : '',
                      width: 13,
                      height: 18),
                  const SizedBox(width: 1),
                  PlayingCard(
                      card: shown.length > 1 ? shown[1] : '',
                      width: 13,
                      height: 18),
                ] else ...[
                  const PlayingCard(
                      card: '', faceDown: true, width: 9, height: 12),
                  const SizedBox(width: 1),
                  const PlayingCard(
                      card: '', faceDown: true, width: 9, height: 12),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: isActor ? AppColors.feltSeatActive : AppColors.feltSeat,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isActor
                      ? Colors.amber.shade300
                      : (isHero
                          ? Colors.amber.shade300
                          : AppColors.feltSeatBorder),
                  width: isActor ? 1.4 : (isHero ? 1.1 : 0.7),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    positionCn(seat),
                    style: TextStyle(
                      fontSize: 8.5,
                      color: isActor ? Colors.white : AppColors.feltSeatText,
                      fontWeight: isActor ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${remText}BB',
                    style: TextStyle(
                      fontSize: 7.5,
                      height: 1.15,
                      color: (isActor ? Colors.white : AppColors.feltSeatText)
                          .withValues(alpha: 0.85),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (tag.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: isPost
                      ? const Color(0xFF23362C)
                      : const Color(0xFF3A2F12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  tag,
                  style: TextStyle(
                    fontSize: 8,
                    color: isPost
                        ? const Color(0xFFA9C2B3)
                        : const Color(0xFFFFD54F),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _miniCenter(HandState state) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 5; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: PlayingCard(
                  card: i < state.board.length ? state.board[i] : '',
                  width: 17,
                  height: 23,
                  onDark: true,
                ),
              ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          tr('底池 {v}BB', {'v': fmtBb(state.pot)}),
          style: TextStyle(
            fontSize: 10,
            color: Colors.white.withValues(alpha: 0.92),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  // ---- 步骤条 ----

  Widget _buildBreadcrumb() {
    final chips = <Widget>[
      _crumbChip(
        '${positionCn(_setup.heroSeat)}·${fmtBb(_setup.stackOf(_setup.heroSeat))}BB·${parseCards(_setup.heroCards).map(cardLabel).join()}',
        null,
      ),
    ];
    for (var i = 0; i < _events.length; i++) {
      chips.add(_crumbChip(_eventChipLabel(_events[i]), i));
    }
    return Container(
      height: 36,
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        controller: _crumbCtrl,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(children: chips),
      ),
    );
  }

  Widget _crumbChip(String label, int? index) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: GestureDetector(
        onTap: index == null ? null : () => _jumpTo(index),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: index == null
                ? AppColors.surfaceTint
                : AppColors.seed.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: index == null
                  ? AppColors.barLine
                  : AppColors.seed.withValues(alpha: 0.35),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              color: index == null ? AppColors.textSecondary : AppColors.mint,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  String _eventChipLabel(HandEvent e) {
    switch (e.kind) {
      case 'action':
        return '${positionCn(e.seat ?? '')} ${actionShortCn(e.action ?? '', e.amount ?? 0)}';
      case 'foldAll':
        return tr('余下全弃×{n}', {'n': e.seats.length});
      case 'checkAll':
        return tr('其余全过×{n}', {'n': e.seats.length});
      case 'board':
        return e.cards.map(cardLabel).join(' ');
      case 'show':
        return tr('{p} 亮 {cards}', {
          'p': positionCn(e.seat ?? ''),
          'cards': e.cards.map(cardLabel).join(),
        });
      case 'result':
        final r = e.resultBb ?? 0;
        return tr('结果 {v}', {
          'v': '${r >= 0 ? '+' : '-'}${fmtBb(r.abs())}',
        });
    }
    return e.kind;
  }

  // ---- 阶段面板 ----

  Widget _buildPhase(HandState state) {
    switch (state.phase) {
      case 'action':
        return _buildActionPhase(state);
      case 'deal':
        return _buildDealPhase(state);
      case 'result':
      case 'done':
        return _buildResultPhase(state);
    }
    return const SizedBox.shrink();
  }

  Widget _promptBox({
    required String topLine,
    required String mainLine,
    String? subLine,
    bool hero = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(topLine,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(
            mainLine,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: hero ? AppColors.mint : AppColors.textPrimary,
            ),
          ),
          if (subLine != null && subLine.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(subLine,
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textMuted)),
            ),
        ],
      ),
    );
  }

  Widget _buildActionPhase(HandState state) {
    final actor = state.actor!;
    final isHero = actor == _setup.heroSeat;
    final toCall = state.toCall;
    final remaining = _setup.stackOf(actor) - (state.contrib[actor] ?? 0);
    final baseSub = toCall > 0
        ? tr('需跟 {v} BB（约 {h} HKD）', {
            'v': fmtBb(toCall),
            'h': (toCall * _setup.bbHkd).toStringAsFixed(0),
          })
        : (state.currentMax > 0 ? '' : tr('无人下注 · 可过牌或下注'));
    final subLine = tr('{s} · 筹码 {v}BB', {'s': baseSub, 'v': fmtBb(remaining)});
    return Column(
      children: [
        const Spacer(),
        _promptBox(
          topLine: tr('{st} · 底池 {v} BB',
              {'st': tr(kStreetLabelsCn[state.street]), 'v': fmtBb(state.pot)}),
          mainLine:
              '${positionCn(actor)}${isHero ? tr('（我）') : ''}${tr(' 行动')}',
          subLine: subLine,
          hero: isHero,
        ),
        const SizedBox(height: 10),
        if (_betMode == null)
          _buildMainButtons(state)
        else
          _buildAmountPanel(state),
        if (_betMode == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: _buildShortcutRow(state),
          )
        else
          const SizedBox(height: 10),
      ],
    );
  }

  Widget _bigBtn(
    String label, {
    bool filled = false,
    required Color color,
    required VoidCallback onTap,
  }) {
    const h = 54.0;
    if (filled) {
      return SizedBox(
        height: h,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: color,
            padding: EdgeInsets.zero,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            textStyle:
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          child: Text(label),
        ),
      );
    }
    return SizedBox(
      height: h,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          padding: EdgeInsets.zero,
          side: BorderSide(color: color.withValues(alpha: 0.55), width: 1.2),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        child: Text(label),
      ),
    );
  }

  Widget _buildMainButtons(HandState state) {
    final actor = state.actor!;
    final toCall = state.toCall;
    final isRaise = state.currentMax > 0;
    final remaining = _setup.stackOf(actor) - (state.contrib[actor] ?? 0);
    final shortCall = toCall > 0 && toCall >= remaining - 1e-9;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Expanded(
            child: _bigBtn(
              tr('弃牌'),
              color: AppColors.loss,
              onTap: () => _addEvent(HandEvent.action(actor, 'fold')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _bigBtn(
              shortCall
                  ? tr('全下 {v}', {'v': fmtBb(remaining)})
                  : (toCall > 0
                      ? tr('跟注 {v}', {'v': fmtBb(toCall)})
                      : tr('过牌')),
              color: AppColors.textPrimary,
              onTap: () {
                if (toCall > 0) {
                  if (shortCall) {
                    _addEvent(HandEvent.action(actor, 'allin', remaining));
                  } else {
                    _addEvent(HandEvent.action(actor, 'call', toCall));
                  }
                } else {
                  _addEvent(HandEvent.action(actor, 'check'));
                }
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _bigBtn(
              isRaise ? tr('加注') : tr('下注'),
              filled: true,
              color: AppColors.seed,
              onTap: () => setState(() => _betMode = isRaise ? 'raise' : 'bet'),
            ),
          ),
        ],
      ),
    );
  }

  /// 「余下全弃牌」实际会弃掉的座位（与引擎 foldAll 的停止条件一致）：
  /// 逐个弃牌直到轮到 hero / 只剩一名未弃牌玩家
  List<String> _foldAllSeats(HandState state) {
    final seats = <String>[];
    var alive = state.alive.length;
    for (final s in state.pending) {
      if (s == _setup.heroSeat) break;
      if (alive <= 1) break;
      seats.add(s);
      alive -= 1;
      if (alive <= 1) break;
    }
    return seats;
  }

  Widget _buildShortcutRow(HandState state) {
    final actor = state.actor;
    if (actor == null || actor == _setup.heroSeat) {
      return const SizedBox(height: 32);
    }
    final heroPending = state.pending.contains(_setup.heroSeat);
    // 有人下注/加注，或翻前还欠盲注 → 可一键弃掉其余对手
    // 引擎遇 hero 自动停 / 只剩一人自动停，不会替 hero 做决定
    if (state.hasAggressive || state.toCall > 1e-9) {
      final seats = _foldAllSeats(state);
      if (seats.isEmpty) return const SizedBox(height: 32);
      return SizedBox(
        height: 32,
        child: TextButton.icon(
          onPressed: () => _addEvent(HandEvent.foldAll(seats)),
          icon: const Icon(Icons.fast_forward, size: 16),
          label: Text(tr('余下全弃牌（{n} 人）', {'n': seats.length}),
              style: const TextStyle(fontSize: 12.5)),
        ),
      );
    }
    // 无人下注才能全过牌；hero 还没行动时不能用（会替 hero 过牌）
    if (heroPending) return const SizedBox(height: 32);
    return SizedBox(
      height: 32,
      child: TextButton.icon(
        onPressed: () => _addEvent(HandEvent.checkAll(state.pending)),
        icon: const Icon(Icons.fast_forward, size: 16),
        label: Text(tr('其余全过牌（{n} 人）', {'n': state.pendingCount}),
            style: const TextStyle(fontSize: 12.5)),
      ),
    );
  }

  Widget _buildAmountPanel(HandState state) {
    final actor = state.actor!;
    final isRaise = _betMode == 'raise';
    final toCall = state.toCall;

    final opts = <MapEntry<String, double>>[];
    if (isRaise) {
      final candidates = <double>[
        if (state.street == 0 && state.currentMax <= 1.5) ...[2.5, 3, 4, 5],
        state.currentMax * 2.5,
        state.currentMax * 3,
        state.currentMax + state.pot + toCall,
      ];
      final seen = <double>[];
      for (final c in candidates) {
        final v = _roundHalf(c);
        if (v <= state.currentMax + 1e-9) continue;
        if (seen.any((x) => (x - v).abs() < 1e-9)) continue;
        seen.add(v);
        opts.add(MapEntry('${fmtBb(v)}BB', v));
        if (opts.length >= 4) break;
      }
    } else {
      final pot = state.pot;
      final fracs = <List<Object>>[
        ['1/3', 1 / 3],
        ['1/2', 1 / 2],
        ['2/3', 2 / 3],
        [tr('满池'), 1.0],
      ];
      for (final f in fracs) {
        final v = _roundHalf(pot * (f[1] as double));
        if (v <= 0) continue;
        if (opts.any((o) => (o.value - v).abs() < 1e-9)) continue;
        opts.add(MapEntry('${f[0]} · ${fmtBb(v)}BB', v));
      }
    }

    final remaining = _setup.stackOf(actor) - (state.contrib[actor] ?? 0);
    final allinDelta = remaining < 0 ? 0.0 : remaining;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                isRaise ? tr('加注到 (BB)') : tr('下注 (BB)'),
                style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() => _betMode = null),
                child: Text(tr('取消')),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final o in opts)
                _chipBtn(o.key, onTap: () => _commitTo(o.value, state)),
              _chipBtn(tr('自定义…'), onTap: () async {
                final v = await showNumberPad(
                  context,
                  title: isRaise ? tr('加注到 (BB)') : tr('下注 (BB)'),
                  suffix: 'BB',
                );
                if (v != null && mounted) _commitTo(v, state);
              }),
              _chipBtn(tr('全下 {v}', {'v': fmtBb(allinDelta)}),
                  danger: true,
                  onTap: () =>
                      _addEvent(HandEvent.action(actor, 'allin', allinDelta))),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  double _roundHalf(double v) => (v * 2).round() / 2;

  void _commitTo(double toValue, HandState state) {
    final actor = state.actor!;
    final myStreet = state.streetContrib[actor] ?? 0;
    final delta = toValue - myStreet;
    if (delta <= 1e-9) return;
    final remaining = _setup.stackOf(actor) - (state.contrib[actor] ?? 0);
    if (delta >= remaining - 1e-9) {
      // 加注额超过剩余筹码 → 只能全下
      _addEvent(
          HandEvent.action(actor, 'allin', remaining < 0 ? 0 : remaining));
      return;
    }
    _addEvent(
        HandEvent.action(actor, _betMode == 'raise' ? 'raise' : 'bet', delta));
  }

  Widget _chipBtn(
    String label, {
    bool active = false,
    bool danger = false,
    VoidCallback? onTap,
  }) {
    return AppChip(label, selected: active, danger: danger, onTap: onTap);
  }

  // ---- 发公共牌 ----

  Widget _buildDealPhase(HandState state) {
    final need = state.nextDealCount;
    final label = state.nextDealLabelCn;
    final disabled = {...state.usedCards};
    return Column(
      children: [
        _promptBox(
          topLine: tr('底池 {v} BB', {'v': fmtBb(state.pot)}),
          mainLine:
              tr('{label} · 点 {need} 张公共牌', {'label': label, 'need': need}),
          subLine: need == 3 ? tr('按发牌顺序点 3 张') : null,
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < need; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: PlayingCard(
                  card: i < _boardPick.length ? _boardPick[i] : '',
                  width: 26,
                  height: 36,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: CardPickerGrid(
              cellHeight: 34,
              disabled: disabled,
              selected: _boardPick.toSet(),
              onPick: (card) => _pickBoard(state, card),
              onSelectedTap: (card) => setState(() => _boardPick.remove(card)),
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  void _pickBoard(HandState state, String card) {
    final need = state.nextDealCount;
    setState(() {
      _boardPick.add(card);
      if (_boardPick.length >= need) {
        _events.add(HandEvent.board([..._boardPick]));
        _boardPick = [];
        _dirty = true;
      }
    });
    _persist();
    _scrollCrumbToEnd();
  }

  // ---- 结果 ----

  Widget _buildResultPhase(HandState state) {
    final heroSeat = _setup.heroSeat;
    final heroFolded = state.folded.contains(heroSeat);
    final winAmt = state.heroNetIfWin;
    final loseAmt = state.heroNetIfLose;
    final aliveOthers = state.alive.where((s) => s != heroSeat).toList();
    // 单挑摊牌时对手唯一 → 赢家不用选；多人摊牌才需要手动选赢家
    final autoWinner = aliveOthers.length == 1 ? aliveOthers.first : null;
    final needWinnerPick = state.lastStanding == null && autoWinner == null;
    final done = state.phase == 'done';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (done)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                children: [
                  const Icon(Icons.check_circle,
                      size: 15, color: AppColors.win),
                  const SizedBox(width: 4),
                  Text(tr('已保存'),
                      style: TextStyle(
                          fontSize: 12, color: AppColors.textSecondary)),
                  const Spacer(),
                  TextButton(
                    onPressed: _openCard,
                    child: Text(tr('查看牌谱卡 ›')),
                  ),
                ],
              ),
            ),
          _promptBox(
            topLine: tr('底池 {v} BB', {'v': fmtBb(state.pot)}),
            mainLine: state.lastStanding != null
                ? tr('{p} 收池', {'p': positionCn(state.lastStanding!)})
                : tr('摊牌 · 结算'),
            subLine: state.lastStanding != null
                ? tr('对手弃牌，自动结算')
                : tr('选择赢家 / 填写结果'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _noteCtrl,
            maxLines: 1,
            onChanged: (_) {
              _dirty = true;
            },
            decoration: InputDecoration(
              isDense: true,
              hintText: tr('一句话备注（选填）'),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          if (needWinnerPick) ...[
            Text(tr('赢家座位（我输时选）'),
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in aliveOthers)
                  _chipBtn(
                    positionCn(s),
                    active: _winnerSel == s,
                    onTap: () =>
                        setState(() => _winnerSel = _winnerSel == s ? null : s),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          if (aliveOthers.isNotEmpty) ...[
            Text(tr('摊牌亮牌（选填 · 看到谁亮就记谁）'),
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in aliveOthers)
                  _chipBtn(
                    _shownCards[s] == null
                        ? tr('{p} 亮牌', {'p': positionCn(s)})
                        : '${positionCn(s)} ${_shownCards[s]!.map(cardLabel).join()}',
                    active: _shownCards[s] != null,
                    onTap: () => _pickShownCards(s),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          if (!heroFolded)
            SizedBox(
              height: 54,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.win,
                  textStyle: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
                onPressed:
                    _finalizing ? null : () => _finalize(winAmt, heroSeat),
                child: Text(tr('我赢了  +{v} BB', {'v': fmtBb(winAmt)})),
              ),
            ),
          if (!heroFolded) const SizedBox(height: 8),
          if (state.lastStanding == null || heroFolded) ...[
            if (needWinnerPick && _winnerSel == null)
              Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text(tr('先在上面选赢家座位，才能记录输赢'),
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ),
            SizedBox(
              height: 54,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.loss,
                  side: const BorderSide(color: AppColors.loss),
                  textStyle: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
                onPressed:
                    (_finalizing || (needWinnerPick && _winnerSel == null))
                        ? null
                        : () => _finalize(
                            loseAmt,
                            state.lastStanding ??
                                autoWinner ??
                                _winnerSel ??
                                state.defaultWinnerSeat),
                child: Text(tr('我输了  -{v} BB', {'v': fmtBb(loseAmt.abs())})),
              ),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  void _openCard() {
    final id = _handId;
    if (id == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => HandViewPage(handId: id)),
    );
  }

  Future<void> _finalize(double resultBb, String? winnerSeat) async {
    if (_finalizing) return;
    setState(() {
      _finalizing = true;
      _dirty = true;
      _events.removeWhere((e) => e.kind == 'result' || e.kind == 'show');
      // 亮牌事件放在结算前，重放时能按座位读出
      _shownCards.forEach((seat, cards) {
        if (cards.length == 2) {
          _events.add(HandEvent.show(seat, [...cards]));
        }
      });
      final winnerShown = winnerSeat == null ? null : _shownCards[winnerSeat];
      _events.add(HandEvent.result(
        resultBb: resultBb,
        winnerSeat: winnerSeat,
        villainCards: winnerShown == null || winnerShown.isEmpty
            ? null
            : [...winnerShown],
      ));
    });
    await _persist();
    if (!mounted) return;
    final id = _handId;
    if (id != null) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HandViewPage(handId: id)),
      );
    } else {
      setState(() => _finalizing = false);
    }
  }

  /// 记录某座位摊牌亮出的两张牌（再点一次可清除）
  Future<void> _pickShownCards(String seat) async {
    final picked = <String>[...?_shownCards[seat]];
    final result = await showDialog<List<String>?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final used = {
            ...parseCards(_setup.heroCards),
            ...picked,
          };
          // 其它座位已亮出的牌也算已用
          _shownCards.forEach((other, cards) {
            if (other != seat) used.addAll(cards);
          });
          return AlertDialog(
            title: Text(tr('{p} 亮牌（选 2 张）', {'p': positionCn(seat)})),
            contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            content: SizedBox(
              width: 300,
              child: SingleChildScrollView(
                child: CardPickerGrid(
                  cellHeight: 28,
                  disabled: used,
                  selected: picked.toSet(),
                  onPick: (c) {
                    if (picked.length >= 2) return;
                    setSt(() => picked.add(c));
                  },
                  onSelectedTap: (c) => setSt(() => picked.remove(c)),
                ),
              ),
            ),
            actions: [
              if (_shownCards.containsKey(seat))
                TextButton(
                  onPressed: () => Navigator.pop(ctx, <String>[]),
                  child: Text(tr('清除')),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr('取消')),
              ),
              TextButton(
                onPressed: picked.length == 2
                    ? () => Navigator.pop(ctx, [...picked])
                    : null,
                child: Text(tr('确定')),
              ),
            ],
          );
        },
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (result.isEmpty) {
        _shownCards.remove(seat);
      } else {
        _shownCards[seat] = [...result];
      }
      _dirty = true;
    });
  }
}
