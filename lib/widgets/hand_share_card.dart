import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/hand_history.dart';
import '../utils/hand_engine.dart';
import 'playing_card.dart';
import 'poker_table.dart';

/// 牌谱分享卡（深色长图，参考扑克牌谱图版式）：
/// 牌桌（8 座 + 手牌 + 公共牌 + 底池）→ 信息带 → 四街动作列 → 结算 → 备注
///
/// 查看页直接显示它（可滚动），分享时用 RepaintBoundary 截成 PNG。
class HandShareCard extends StatelessWidget {
  final HandHistory hand;
  final HandState state;

  const HandShareCard({super.key, required this.hand, required this.state});

  static const Color _bg = Color(0xFF0D141A);
  static const Color _panel = Color(0xFF17222E);
  static const Color _panel2 = Color(0xFF22344A);
  static const Color _gold = Color(0xFFE7C36A);
  static const Color _win = Color(0xFF4ADE80);
  static const Color _loss = Color(0xFFF87171);
  static const Color _sub = Color(0xFF93A4B8);
  static const Color _text = Color(0xFFEAF1F8);

  String? get _winner => state.winnerSeat ?? state.lastStanding;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _bg,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          const SizedBox(height: 4),
          _table(),
          const SizedBox(height: 8),
          _infoBar(),
          const SizedBox(height: 8),
          _streets(),
          const SizedBox(height: 8),
          _settlement(),
          if (hand.note != null && hand.note!.isNotEmpty) ...[
            const SizedBox(height: 6),
            _noteBox(),
          ],
          const SizedBox(height: 8),
          const Center(
            child: Text(
              '积胜 · ELITE · BY VICQ',
              style: TextStyle(
                fontSize: 8,
                color: _sub,
                letterSpacing: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        const Text(
          '积胜 · 牌谱',
          style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.w800, color: _gold),
        ),
        const Spacer(),
        Text(
          DateFormat('yyyy-MM-dd HH:mm').format(hand.playedAt),
          style: const TextStyle(fontSize: 9.5, color: _sub),
        ),
      ],
    );
  }

  Widget _table() {
    return PokerTable(
      height: 228,
      seatWidth: 60,
      seatHeight: 48,
      seatBuilder: (ctx, seat) => _seat(seat),
      center: _tableCenter(),
    );
  }

  Widget _seat(String seat) {
    final isHero = seat == hand.heroSeat;
    final folded = state.folded.contains(seat);
    final isWinner = seat == _winner;
    final isVillainRevealed =
        isWinner && !isHero && state.villainCards.isNotEmpty;
    List<String> cards = const [];
    if (isHero) cards = parseCards(hand.heroCards);
    if (isVillainRevealed) cards = state.villainCards;

    return Opacity(
      opacity: folded ? 0.38 : 1.0,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 2; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 0.8),
                  child: cards.isNotEmpty
                      ? PlayingCard(
                          card: i < cards.length ? cards[i] : '',
                          width: 17,
                          height: 23)
                      : const PlayingCard(
                          card: '', faceDown: true, width: 10, height: 14),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
            decoration: BoxDecoration(
              color: isHero
                  ? _gold.withValues(alpha: 0.22)
                  : _panel2,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: isWinner
                    ? _gold
                    : (isHero ? _gold.withValues(alpha: 0.6) : Colors.transparent),
                width: isWinner ? 1.2 : 0.8,
              ),
            ),
            child: Text(
              isHero ? '$seat·我' : seat,
              style: TextStyle(
                fontSize: 7.5,
                fontWeight: FontWeight.w700,
                color: isWinner ? _gold : _text,
              ),
            ),
          ),
          if (isWinner)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                'WINNER',
                style: TextStyle(
                  fontSize: 6,
                  fontWeight: FontWeight.w900,
                  color: _gold,
                  letterSpacing: 0.5,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tableCenter() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '底池 ${fmtBb(state.pot)} BB',
          style: const TextStyle(
              fontSize: 11, fontWeight: FontWeight.w700, color: _gold),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 5; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: PlayingCard(
                  card: i < state.board.length ? state.board[i] : '',
                  width: 26,
                  height: 36,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _infoBar() {
    final extra = hand.anteBb > 0
        ? ' · ANTE ${fmtBb(hand.anteBb)}BB'
        : (hand.strBb > 0 ? ' · STR ${fmtBb(hand.strBb)}BB' : '');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '8-MAX · BLINDS ${hand.blinds} · EFF ${fmtBb(hand.effectiveBb)}BB$extra',
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: _sub,
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  Widget _streets() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var s = 0; s < 4; s++) Expanded(child: _streetColumn(s)),
      ],
    );
  }

  Widget _streetColumn(int s) {
    final rows = state.rows.where((r) => r.street == s).toList();
    final pot = state.streetStartPots[s];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            kStreetLabelsEn[s],
            style: const TextStyle(
                fontSize: 10.5, fontWeight: FontWeight.w800, color: _text),
          ),
          const SizedBox(height: 1),
          Text(
            pot == null ? ' ' : 'POT ${fmtBb(pot)}',
            style: const TextStyle(
                fontSize: 8, fontWeight: FontWeight.w600, color: _gold),
          ),
          const SizedBox(height: 4),
          if (rows.isEmpty && s > 0)
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Text('—', style: TextStyle(fontSize: 9, color: _sub)),
            ),
          if (s == 0) ..._postBlocks(),
          for (final r in rows) _actionBlock(r),
        ],
      ),
    );
  }

  /// 翻前列顶部：盲注 / 前注 / 抓头的 POST 记录
  List<Widget> _postBlocks() {
    final blocks = <Widget>[];
    if (hand.anteBb > 0) {
      blocks.add(_smallBlock('ALL', '前注 ${fmtBb(hand.anteBb)} BB', hand.anteBb));
    }
    if (hand.strBb > 0) {
      blocks.add(_smallBlock('UTG', 'STR ${fmtBb(hand.strBb)} BB', hand.strBb));
    }
    blocks.add(_smallBlock('SB', 'POST 0.5 BB', 0.5));
    blocks.add(_smallBlock('BB', 'POST 1 BB', 1.0));
    return blocks;
  }

  Widget _smallBlock(String seat, String text, double amountBb) {
    final hkd = amountBb * hand.setup.bbHkd;
    return Container(
      margin: const EdgeInsets.only(bottom: 3),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            seat,
            style: const TextStyle(
                fontSize: 7, fontWeight: FontWeight.w800, color: _sub),
          ),
          const SizedBox(height: 1),
          Text(
            text,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              height: 1.15,
              color: _sub.withValues(alpha: 0.95),
            ),
          ),
          Text(
            '(${hkd.toStringAsFixed(0)})',
            style: TextStyle(
              fontSize: 7.5,
              color: _sub.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionBlock(HandActionRow r) {
    final isHero = r.seat == hand.heroSeat;
    final isFold = r.action == 'fold';
    final fg = isFold ? _sub.withValues(alpha: 0.65) : _text;
    final hkd = r.amount * hand.setup.bbHkd;
    return Container(
      margin: const EdgeInsets.only(bottom: 3),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: isHero ? _gold.withValues(alpha: 0.25) : Colors.transparent,
          width: 0.6,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isHero ? '${r.seat}·我' : r.seat,
            style: TextStyle(
              fontSize: 7,
              fontWeight: FontWeight.w800,
              color: isHero ? _gold : _sub,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            actionLabelCn(r.action, r.amount),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              height: 1.15,
              color: r.action == 'allin' ? _loss : fg,
            ),
          ),
          if (r.amount > 0)
            Text(
              '(${hkd.toStringAsFixed(0)})',
              style: TextStyle(
                fontSize: 7.5,
                color: _sub.withValues(alpha: 0.8),
              ),
            ),
        ],
      ),
    );
  }

  Widget _settlement() {
    final winner = _winner;
    final heroNet = state.resultBb ?? 0;
    final entries = <MapEntry<String, double>>[];
    for (final s in kPositions) {
      final c = state.contrib[s] ?? 0;
      if (c <= 0 && s != hand.heroSeat && s != winner) continue;
      double net;
      if (s == hand.heroSeat) {
        net = heroNet;
      } else if (s == winner) {
        net = state.pot - c;
      } else {
        net = -c;
      }
      entries.add(MapEntry(s, net));
    }
    entries.sort((a, b) => b.value.compareTo(a.value));

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '结算',
            style: TextStyle(
                fontSize: 10, fontWeight: FontWeight.w800, color: _text),
          ),
          const SizedBox(height: 4),
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: Row(
                children: [
                  Text(
                    e.key == hand.heroSeat ? '${e.key} · 我' : e.key,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: e.key == hand.heroSeat ? _gold : _sub,
                    ),
                  ),
                  if (e.key == hand.heroSeat)
                    Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: Text(
                        hand.heroCardList.map(cardLabel).join(' '),
                        style: const TextStyle(fontSize: 8.5, color: _sub),
                      ),
                    ),
                  if (e.key == winner &&
                      e.key != hand.heroSeat &&
                      state.villainCards.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: Text(
                        state.villainCards.map(cardLabel).join(' '),
                        style: const TextStyle(fontSize: 8.5, color: _gold),
                      ),
                    ),
                  const Spacer(),
                  Text(
                    '${e.value >= 0 ? '+' : '-'}${fmtBb(e.value.abs())} BB',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: e.value >= 0 ? _win : _loss,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _noteBox() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        hand.note!,
        style: const TextStyle(fontSize: 9.5, color: _sub, height: 1.35),
      ),
    );
  }
}
