import '../models/hand_history.dart';
import 'hand_engine.dart';

/// 牌谱 → 文字牌谱（写进场次记录的「牌谱备注」，随 Excel 导出）
///
/// 格式示例：
/// 手牌1 HERO BTN AsKd 100BB
/// 翻前: UTG fold, HJ open 3BB, CO fold, HERO call 3BB, SB fold, BB call 3BB
/// 翻牌 Kd 7s 2c: BB check, HJ bet 5BB, HERO raise 15BB, BB fold, HJ call
/// 转牌 4h: HJ check, HERO bet 25BB, HJ call
/// 河牌 9d: HJ check, HERO check
/// 结算: HERO 赢 +53BB (5300) · HJ 亮 AhKd

/// 一个场次下所有已结算牌谱拼成整段文字（草稿不写入）
String buildHandNotesText(List<HandHistory> hands) {
  final settled =
      hands.where((h) => h.hasResult && h.events.isNotEmpty).toList()
        ..sort((a, b) {
          final ta = a.createdAt ?? a.playedAt.millisecondsSinceEpoch;
          final tb = b.createdAt ?? b.playedAt.millisecondsSinceEpoch;
          return ta.compareTo(tb);
        });
  if (settled.isEmpty) return '';
  final buf = StringBuffer();
  for (var i = 0; i < settled.length; i++) {
    if (i > 0) buf.writeln();
    buf.write(handToText(settled[i], i + 1));
  }
  return buf.toString().trimRight();
}

String handToText(HandHistory h, int index) {
  final setup = h.setup;
  final state = replayHand(setup, h.events);
  final hero = setup.heroSeat;
  final buf = StringBuffer();
  buf.writeln(
      '手牌$index HERO $hero ${h.heroCards} ${fmtBb(setup.stackOf(hero))}BB');

  String who(String seat) => seat == hero ? 'HERO' : seat;

  List<String> boardOf(int street) {
    if (street == 1) return state.board.take(3).toList();
    if (street == 2) return state.board.length >= 4 ? [state.board[3]] : [];
    if (street == 3) return state.board.length >= 5 ? [state.board[4]] : [];
    return const [];
  }

  for (var st = 0; st < 4; st++) {
    final rows = state.rows.where((r) => r.street == st).toList();
    final board = boardOf(st);
    if (rows.isEmpty && board.isEmpty) continue;
    final label = kStreetLabelsCn[st];
    final boardStr = board.isEmpty ? '' : ' ${board.map(cardLabel).join(' ')}';
    final parts = <String>[];
    var firstAggressive = true;
    for (final r in rows) {
      final n = who(r.seat);
      switch (r.action) {
        case 'fold':
          parts.add('$n fold');
          break;
        case 'check':
          parts.add('$n check');
          break;
        case 'call':
          parts.add('$n call ${fmtBb(r.amount)}BB');
          break;
        case 'bet':
          parts.add('$n bet ${fmtBb(r.amount)}BB');
          firstAggressive = false;
          break;
        case 'raise':
          parts.add('$n ${firstAggressive && st == 0 ? 'open' : 'raise'} '
              '${fmtBb(r.amount)}BB');
          firstAggressive = false;
          break;
        case 'allin':
          parts.add('$n all-in ${fmtBb(r.amount)}BB');
          firstAggressive = false;
          break;
        default:
          parts.add('$n ${r.action}');
      }
    }
    buf.writeln('$label$boardStr: ${parts.join(', ')}');
  }

  final winner = state.winnerSeat ?? state.lastStanding;
  final net = state.resultBb ??
      (winner == hero ? state.heroNetIfWin : state.heroNetIfLose);
  final hkd = (net.abs() * setup.bbHkd).toStringAsFixed(0);
  var resultLine = net >= 0
      ? '结算: HERO 赢 +${fmtBb(net.abs())}BB ($hkd)'
      : '结算: HERO 输 -${fmtBb(net.abs())}BB ($hkd)';
  if (winner != null && winner != hero) {
    resultLine += ' · 赢家 $winner';
  }
  // 摊牌亮牌（谁亮就记谁；hero 手牌已在抬头）
  final shows = <String>[];
  state.shownCards.forEach((seat, cards) {
    if (seat == hero || cards.isEmpty) return;
    shows.add('$seat 亮 ${cards.map(cardLabel).join('')}');
  });
  if (shows.isNotEmpty) {
    resultLine += ' · ${shows.join(' · ')}';
  }
  buf.write(resultLine);
  return buf.toString();
}
