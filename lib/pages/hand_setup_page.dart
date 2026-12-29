import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/i18n.dart';
import '../models/hand_history.dart';
import '../providers/hand_history_provider.dart';
import '../theme/app_colors.dart';
import '../utils/hand_engine.dart';
import '../widgets/app_appbar.dart';
import '../widgets/app_chip.dart';
import '../widgets/card_picker.dart';
import '../widgets/number_pad_sheet.dart';
import '../widgets/playing_card.dart';
import '../widgets/poker_table.dart';
import 'hand_recorder_page.dart';

/// 记录一手牌 · 准备页
///
/// 8 人桌点座位选位置 → 有效筹码 100/150/200/300BB → 盲注（记住上次）→
/// 选填 ANTE / STR → 底部 52 张牌键盘点两张手牌 → 开始记录。
class HandSetupPage extends StatefulWidget {
  /// 挂到某条场次记录（场次编辑页补录用）
  final int? recordId;

  /// 挂到打卡中的场次（打卡开始时间戳）
  final int? sessionKey;

  /// 沿用上一手设置（「记下一手」入口传入）：盲注/筹码/前注/各座位筹码
  final HandSetup? initial;

  const HandSetupPage({
    super.key,
    this.recordId,
    this.sessionKey,
    this.initial,
  });

  @override
  State<HandSetupPage> createState() => _HandSetupPageState();
}

class _HandSetupPageState extends State<HandSetupPage> {
  late String _heroSeat;
  late double _effBb;
  late String _blinds;
  late String _anteMode; // none | ante | str
  late double _anteBb;
  late double _strBb;
  final List<String> _heroCards = [];
  bool _starting = false;
  bool _showSettings = false;

  /// 单独改过筹码的座位（空 = 全部按 _effBb）
  final Map<String, double> _stacks = {};

  double _stackOf(String seat) => _stacks[seat] ?? _effBb;

  static const List<double> _effOptions = [100, 150, 200, 300];
  static const List<String> _blindOptions = ['50/100', '100/200', '200/400'];

  /// 改默认有效筹码 → 清掉所有单独设置（回到全桌一致）
  void _setEffBb(double v) {
    setState(() {
      _effBb = v;
      _stacks.clear();
    });
  }

  /// 长按座位 → 单独设该座位筹码
  Future<void> _editSeatStack(String seat) async {
    final v = await showNumberPad(
      context,
      title: tr('{p} 筹码 (BB)', {'p': positionCn(seat)}),
      initial: _stackOf(seat),
      suffix: 'BB',
    );
    if (v == null || v <= 0 || !mounted) return;
    setState(() {
      if ((v - _effBb).abs() < 0.01) {
        _stacks.remove(seat);
      } else {
        _stacks[seat] = v;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    final p = context.read<HandHistoryProvider>();
    final init = widget.initial;
    if (init != null) {
      _heroSeat = kPositions.contains(init.heroSeat) ? init.heroSeat : 'BTN';
      _effBb = init.effectiveBb > 0 ? init.effectiveBb : 100;
      _blinds = init.blinds.isNotEmpty ? init.blinds : '50/100';
      _anteBb = init.anteBb > 0 ? init.anteBb : 0.5;
      _strBb = init.strBb > 0 ? init.strBb : 2;
      _anteMode = init.anteBb > 0 ? 'ante' : (init.strBb > 0 ? 'str' : 'none');
      init.stacks.forEach((seat, v) {
        if (kPositions.contains(seat) && v > 0) _stacks[seat] = v;
      });
      return;
    }
    _heroSeat = kPositions.contains(p.lastSeat) ? p.lastSeat : 'BTN';
    _effBb = p.lastEffBb > 0 ? p.lastEffBb : 100;
    _blinds = p.lastBlinds.isNotEmpty ? p.lastBlinds : '50/100';
    _anteBb = p.lastAnteBb > 0 ? p.lastAnteBb : 0.5;
    _strBb = p.lastStrBb > 0 ? p.lastStrBb : 2;
    _anteMode = p.lastAnteBb > 0 ? 'ante' : (p.lastStrBb > 0 ? 'str' : 'none');
  }

  Future<void> _start() async {
    if (_starting) return;
    if (_heroCards.length < 2) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('请先选择两张手牌'))));
      return;
    }
    setState(() => _starting = true);
    final provider = context.read<HandHistoryProvider>();
    final anteBb = _anteMode == 'ante' ? _anteBb : 0.0;
    final strBb = _anteMode == 'str' ? _strBb : 0.0;
    await provider.saveLastSetup(
      blinds: _blinds,
      effBb: _effBb,
      seat: _heroSeat,
      anteBb: anteBb,
      strBb: strBb,
    );
    final hand = HandHistory(
      recordId: widget.recordId,
      sessionKey: widget.sessionKey,
      playedAt: DateTime.now(),
      tableSize: 8,
      blinds: _blinds,
      anteBb: anteBb,
      strBb: strBb,
      heroSeat: _heroSeat,
      effectiveBb: _effBb,
      stacks: Map<String, double>.of(_stacks),
      heroCards: cardsToStr(_heroCards),
      events: const [],
      resultBb: 0,
      isDraft: true,
    );
    final id = await provider.addHand(hand);
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => HandRecorderPage(hand: hand.copyWith(id: id)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppAppBar(title: tr('记一手牌')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [AppColors.feltBoardTop, AppColors.feltBoardBottom],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: PokerTable(
              height: 244,
              seatWidth: 62,
              seatHeight: 54,
              onTapSeat: (seat) => setState(() => _heroSeat = seat),
              onLongPressSeat: _editSeatStack,
              center: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${positionCn(_heroSeat)} · ${fmtBb(_stackOf(_heroSeat))}BB',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.85),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('点座位选我的位置 · 长按座位改筹码'),
                    style: TextStyle(
                        fontSize: 10,
                        color: Colors.white.withValues(alpha: 0.5)),
                  ),
                ],
              ),
              seatBuilder: (ctx, seat) {
                final selected = seat == _heroSeat;
                final custom = _stacks.containsKey(seat);
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 4),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.feltSeatActive
                            : AppColors.feltSeat,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: selected
                              ? Colors.amber.shade300
                              : AppColors.feltSeatBorder,
                          width: selected ? 1.5 : 0.7,
                        ),
                      ),
                      child: Text(
                        positionCn(seat),
                        style: TextStyle(
                          fontSize: 9.5,
                          color:
                              selected ? Colors.white : AppColors.feltSeatText,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '${fmtBb(_stackOf(seat))}BB${custom ? '*' : ''}',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w600,
                          color: custom
                              ? Colors.amber.shade300
                              : Colors.white.withValues(alpha: 0.75),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          _buildSettingsToggle(),
          if (_showSettings) ...[
            const SizedBox(height: 8),
            _sectionTitle(tr('有效筹码')),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final v in _effOptions)
                  _chip('${fmtBb(v)}BB', (_effBb - v).abs() < 0.01, () {
                    _setEffBb(v);
                  }),
                _chip(
                  _effOptions.any((v) => (v - _effBb).abs() < 0.01)
                      ? tr('自定义')
                      : '${fmtBb(_effBb)}BB',
                  !_effOptions.any((v) => (v - _effBb).abs() < 0.01),
                  () async {
                    final v = await showNumberPad(context,
                        title: tr('有效筹码 (BB)'), initial: _effBb, suffix: 'BB');
                    if (v != null && v > 0) _setEffBb(v);
                  },
                ),
              ],
            ),
            if (_stacks.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  tr('有座位单独设了筹码（带 * 号）；改上面的有效筹码会全部重置'),
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _sectionTitle(tr('盲注')),
                for (final b in _blindOptions)
                  _chip(b, _blinds == b, () => setState(() => _blinds = b)),
                _chip(
                  _blindOptions.contains(_blinds) ? tr('自定义') : _blinds,
                  !_blindOptions.contains(_blinds),
                  _editBlinds,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _sectionTitle(tr('前注 / 抓头')),
                _chip(tr('无'), _anteMode == 'none',
                    () => setState(() => _anteMode = 'none')),
                _chip(
                  _anteMode == 'ante' ? 'ANTE ${fmtBb(_anteBb)}BB' : 'ANTE',
                  _anteMode == 'ante',
                  () => setState(() => _anteMode = 'ante'),
                ),
                _chip(
                  _anteMode == 'str' ? 'STR ${fmtBb(_strBb)}BB' : 'STR',
                  _anteMode == 'str',
                  () => setState(() => _anteMode = 'str'),
                ),
              ],
            ),
            if (_anteMode != 'none')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Text(
                      _anteMode == 'ante' ? tr('每人前注') : tr('枪口抓头到'),
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary),
                    ),
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () async {
                        final v = await showNumberPad(
                          context,
                          title: _anteMode == 'ante'
                              ? tr('前注 (BB)')
                              : tr('抓头 (BB)'),
                          initial: _anteMode == 'ante' ? _anteBb : _strBb,
                          suffix: 'BB',
                        );
                        if (v != null && v > 0) {
                          setState(() {
                            if (_anteMode == 'ante') {
                              _anteBb = v;
                            } else {
                              _strBb = v;
                            }
                          });
                        }
                      },
                      child: Text(
                        '${fmtBb(_anteMode == 'ante' ? _anteBb : _strBb)} BB',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              _sectionTitle(tr('我的手牌')),
              const SizedBox(width: 10),
              PlayingCard(
                card: _heroCards.isNotEmpty ? _heroCards[0] : '',
                width: 34,
                height: 46,
              ),
              const SizedBox(width: 4),
              PlayingCard(
                card: _heroCards.length > 1 ? _heroCards[1] : '',
                width: 34,
                height: 46,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _heroCards.isEmpty
                      ? tr('点下面的牌选择（点已选的牌可取消）')
                      : _heroCards.map(cardLabel).join(' '),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          CardPickerGrid(
            cellHeight: 36,
            disabled: const {},
            selected: _heroCards.toSet(),
            onPick: (card) {
              if (_heroCards.length >= 2) return;
              setState(() => _heroCards.add(card));
            },
            onSelectedTap: (card) {
              setState(() => _heroCards.remove(card));
            },
          ),
          const SizedBox(height: 6),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: _starting ? null : _start,
              child: Text(
                _heroCards.length < 2 ? tr('开始记录（先选 2 张手牌）') : tr('开始记录 ▸'),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _setupSummary {
    final parts = <String>[
      '${fmtBb(_effBb)}BB',
      _blinds,
      if (_anteMode == 'ante') 'ANTE ${fmtBb(_anteBb)}',
      if (_anteMode == 'str') 'STR ${fmtBb(_strBb)}',
      if (_stacks.isNotEmpty) tr('{n} 座单独筹码', {'n': _stacks.length}),
    ];
    return parts.join(' · ');
  }

  /// 盲注/筹码/前注一般一场不变：收起成一行摘要，首屏直接看到手牌键盘
  Widget _buildSettingsToggle() {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() => _showSettings = !_showSettings),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.surfaceTint,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.barLine),
        ),
        child: Row(
          children: [
            const Icon(Icons.tune, size: 15, color: AppColors.textSecondary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _setupSummary,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              _showSettings ? tr('收起') : tr('调整'),
              style:
                  const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            Icon(
              _showSettings ? Icons.expand_less : Icons.expand_more,
              size: 18,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String t) {
    return Text(
      t,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return AppChip(label, selected: selected, onTap: onTap);
  }

  Future<void> _editBlinds() async {
    final parts = _blinds.split('/');
    final sbCtrl =
        TextEditingController(text: parts.isNotEmpty ? parts[0] : '');
    final bbCtrl =
        TextEditingController(text: parts.length > 1 ? parts[1] : '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('自定义盲注')),
        content: Row(
          children: [
            Expanded(
              child: TextField(
                controller: sbCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('小盲')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: bbCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('大盲')),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('确定')),
          ),
        ],
      ),
    );
    if (saved == true) {
      final sb = double.tryParse(sbCtrl.text.trim());
      final bb = double.tryParse(bbCtrl.text.trim());
      if (sb != null && bb != null && sb > 0 && bb > 0 && bb >= sb) {
        setState(() => _blinds =
            '${sb == sb.roundToDouble() ? sb.toStringAsFixed(0) : fmtBb(sb)}/${bb == bb.roundToDouble() ? bb.toStringAsFixed(0) : fmtBb(bb)}');
      }
    }
  }
}
