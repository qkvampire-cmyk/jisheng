import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/hand_history.dart';
import '../providers/hand_history_provider.dart';
import '../theme/app_colors.dart';
import '../utils/hand_engine.dart';
import '../widgets/app_appbar.dart';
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
  List<String> _villain = [];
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
    _villain = parseCards(widget.hand.villainCards ?? '');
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
      heroCards: _setup.heroCards,
      events: [..._events],
      resultBb: resultBb,
      winnerSeat: winnerSeat,
      villainCards: (vc == null || vc.isEmpty) ? null : cardsToStr(vc),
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
      _handId = await provider.addHand(hand);
    } else {
      await provider.updateHand(hand);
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
    final label = _eventChipLabel(removed.first);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已回到「$label」前，后续 ${removed.length} 步已撤销'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: '恢复',
          onPressed: () {
            setState(() => _events = [..._events, ...removed]);
            _persist();
            _scrollCrumbToEnd();
          },
        ),
      ),
    );
  }

  Future<void> _handleSystemBack() async {
    if (_dirty && _events.isNotEmpty) {
      _undo();
      return;
    }
    await _exit();
  }

  Future<void> _exit() async {
    final id = _handId;
    final provider = context.read<HandHistoryProvider>();
    if (_events.isEmpty && id != null) {
      // 空草稿：删掉空壳
      _handId = null;
      await provider.deleteHand(id);
    } else if (_events.isNotEmpty) {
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
          title: state.phase == 'done' ? '牌谱' : '记一手牌',
          actions: [
            IconButton(
              tooltip: '撤销一步',
              icon: const Icon(Icons.undo),
              onPressed: _events.isEmpty ? null : _undo,
            ),
            IconButton(
              tooltip: '保存并退出',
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
          colors: [Color(0xFF16261F), Color(0xFF0A1510)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: PokerTable(
        height: 214,
        seatWidth: 62,
        seatHeight: 56,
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
                ] else ...[
                  const PlayingCard(card: '', faceDown: true, width: 9, height: 12),
                  const SizedBox(width: 1),
                  const PlayingCard(card: '', faceDown: true, width: 9, height: 12),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: isActor
                    ? const Color(0xFF1F7A4D)
                    : const Color(0xFF16382B),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isActor
                      ? Colors.amber.shade300
                      : (isHero
                          ? Colors.amber.shade300
                          : const Color(0xFF3E6452)),
                  width: isActor ? 1.4 : (isHero ? 1.1 : 0.7),
                ),
              ),
              child: Text(
                positionCn(seat),
                style: TextStyle(
                  fontSize: 8.5,
                  color: isActor ? Colors.white : const Color(0xFFE8F2EC),
                  fontWeight: isActor ? FontWeight.w800 : FontWeight.w600,
                ),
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
                ),
              ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          '底池 ${fmtBb(state.pot)}BB',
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
        '${positionCn(_setup.heroSeat)}·${fmtBb(_setup.effectiveBb)}BB·${parseCards(_setup.heroCards).map(cardLabel).join()}',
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
                  ? Colors.grey.shade300
                  : AppColors.seed.withValues(alpha: 0.35),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              color: index == null ? AppColors.textSecondary : AppColors.seed,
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
        return '余下全弃×${e.seats.length}';
      case 'checkAll':
        return '其余全过×${e.seats.length}';
      case 'board':
        return e.cards.map(cardLabel).join(' ');
      case 'result':
        final r = e.resultBb ?? 0;
        return '结果 ${r >= 0 ? '+' : '-'}${fmtBb(r.abs())}';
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
              style:
                  const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(
            mainLine,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: hero ? AppColors.seed : AppColors.textPrimary,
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
    final subLine = toCall > 0
        ? '需跟 ${fmtBb(toCall)} BB（约 ${(toCall * _setup.bbHkd).toStringAsFixed(0)} HKD）'
        : (state.currentMax > 0 ? '' : '无人下注 · 可过牌或下注');
    return Column(
      children: [
        const Spacer(),
        _promptBox(
          topLine:
              '${kStreetLabelsCn[state.street]} · 底池 ${fmtBb(state.pot)} BB',
          mainLine: '${positionCn(actor)}${isHero ? '（我）' : ''} 行动',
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
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Expanded(
            child: _bigBtn(
              '弃牌',
              color: AppColors.loss,
              onTap: () => _addEvent(HandEvent.action(actor, 'fold')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _bigBtn(
              toCall > 0 ? '跟注 ${fmtBb(toCall)}' : '过牌',
              color: AppColors.textPrimary,
              onTap: () {
                if (toCall > 0) {
                  _addEvent(HandEvent.action(actor, 'call', toCall));
                } else {
                  _addEvent(HandEvent.action(actor, 'check'));
                }
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _bigBtn(
              isRaise ? '加注' : '下注',
              filled: true,
              color: AppColors.seed,
              onTap: () => setState(() => _betMode = isRaise ? 'raise' : 'bet'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShortcutRow(HandState state) {
    final actor = state.actor;
    if (actor == null || actor == _setup.heroSeat) {
      return const SizedBox(height: 32);
    }
    if (state.hasAggressive) {
      return SizedBox(
        height: 32,
        child: TextButton.icon(
          onPressed: () => _addEvent(HandEvent.foldAll(state.pending)),
          icon: const Icon(Icons.fast_forward, size: 16),
          label: Text('余下全弃牌（${state.pendingCount} 人）',
              style: const TextStyle(fontSize: 12.5)),
        ),
      );
    }
    return SizedBox(
      height: 32,
      child: TextButton.icon(
        onPressed: () => _addEvent(HandEvent.checkAll(state.pending)),
        icon: const Icon(Icons.fast_forward, size: 16),
        label: Text('其余全过牌（${state.pendingCount} 人）',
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
        ['满池', 1.0],
      ];
      for (final f in fracs) {
        final v = _roundHalf(pot * (f[1] as double));
        if (v <= 0) continue;
        if (opts.any((o) => (o.value - v).abs() < 1e-9)) continue;
        opts.add(MapEntry('${f[0]} · ${fmtBb(v)}BB', v));
      }
    }

    final remaining = _setup.effectiveBb - (state.contrib[actor] ?? 0);
    final allinDelta = remaining < toCall ? toCall : remaining;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                isRaise ? '加注到 (BB)' : '下注 (BB)',
                style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() => _betMode = null),
                child: const Text('取消'),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final o in opts)
                _chipBtn(o.key, onTap: () => _commitTo(o.value, state)),
              _chipBtn('自定义…', onTap: () async {
                final v = await showNumberPad(
                  context,
                  title: isRaise ? '加注到 (BB)' : '下注 (BB)',
                  initial: opts.isNotEmpty
                      ? opts.first.value
                      : state.currentMax + 1,
                  suffix: 'BB',
                );
                if (v != null && mounted) _commitTo(v, state);
              }),
              _chipBtn('全下 ${fmtBb(allinDelta)}',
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
    _addEvent(HandEvent.action(
        actor, _betMode == 'raise' ? 'raise' : 'bet', delta));
  }

  Widget _chipBtn(
    String label, {
    bool active = false,
    bool danger = false,
    VoidCallback? onTap,
  }) {
    final color = danger ? AppColors.loss : AppColors.seed;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.14) : AppColors.surfaceTint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: active ? color : Colors.grey.shade300),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: active
                ? color
                : (danger ? AppColors.loss : AppColors.textPrimary),
          ),
        ),
      ),
    );
  }

  // ---- 发公共牌 ----

  Widget _buildDealPhase(HandState state) {
    final need = state.nextDealCount;
    final label = state.nextDealLabelCn;
    final disabled = {...state.usedCards};
    return Column(
      children: [
        _promptBox(
          topLine: '底池 ${fmtBb(state.pot)} BB',
          mainLine: '$label · 点 $need 张公共牌',
          subLine: need == 3 ? '按发牌顺序点 3 张' : null,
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
              onSelectedTap: (card) =>
                  setState(() => _boardPick.remove(card)),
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
                  const Text('已保存',
                      style: TextStyle(
                          fontSize: 12, color: AppColors.textSecondary)),
                  const Spacer(),
                  TextButton(
                    onPressed: _openCard,
                    child: const Text('查看牌谱卡 ›'),
                  ),
                ],
              ),
            ),
          _promptBox(
            topLine: '底池 ${fmtBb(state.pot)} BB',
            mainLine: state.lastStanding != null
                ? '${positionCn(state.lastStanding!)} 收池'
                : '摊牌 · 结算',
            subLine:
                state.lastStanding != null ? '对手弃牌，自动结算' : '选择赢家 / 填写结果',
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _noteCtrl,
            maxLines: 1,
            onChanged: (_) {
              _dirty = true;
            },
            decoration: const InputDecoration(
              isDense: true,
              hintText: '一句话备注（选填）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          if (aliveOthers.isNotEmpty) ...[
            const Text('赢家座位（我输时选，选填）',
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
                    onTap: () => setState(
                        () => _winnerSel = _winnerSel == s ? null : s),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              const Text('对手亮牌（选填）',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(width: 8),
              for (final c in _villain) ...[
                PlayingCard(card: c, width: 22, height: 30),
                const SizedBox(width: 3),
              ],
              TextButton(
                onPressed: _pickVillainCards,
                child: Text(_villain.isEmpty ? '选牌' : '重选'),
              ),
            ],
          ),
          const SizedBox(height: 6),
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
                child: Text('我赢了  +${fmtBb(winAmt)} BB'),
              ),
            ),
          if (!heroFolded) const SizedBox(height: 8),
          if (state.lastStanding == null || heroFolded)
            SizedBox(
              height: 54,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.loss,
                  side: const BorderSide(color: AppColors.loss),
                  textStyle: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
                onPressed: _finalizing
                    ? null
                    : () => _finalize(
                        loseAmt, _winnerSel ?? state.defaultWinnerSeat),
                child: Text('我输了  -${fmtBb(loseAmt.abs())} BB'),
              ),
            ),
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
      _events.removeWhere((e) => e.kind == 'result');
      _events.add(HandEvent.result(
        resultBb: resultBb,
        winnerSeat: winnerSeat,
        villainCards: _villain.isEmpty ? null : [..._villain],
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

  Future<void> _pickVillainCards() async {
    final picked = <String>[];
    final result = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final used = {...parseCards(_setup.heroCards), ...picked};
          return AlertDialog(
            title: const Text('对手亮牌（选 2 张）'),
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
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: picked.length == 2
                    ? () => Navigator.pop(ctx, [...picked])
                    : null,
                child: const Text('确定'),
              ),
            ],
          );
        },
      ),
    );
    if (result != null) setState(() => _villain = result);
  }
}
