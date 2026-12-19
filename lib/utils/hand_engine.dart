/// 手牌牌谱引擎：位置定义 + 事件重放（底池 / 当前行动者 / 阶段 / 结算）
///
/// 纯 Dart，无 Flutter 依赖。所有金额单位 = BB。
///
/// 事件（HandEvent.kind）：
///  - action  单个座位动作（seat/action/amount，amount = 本次投入增量 BB）
///  - foldAll 批量：当前待行动者全弃牌（只剩一人时停）
///  - checkAll 批量：当前待行动者全过牌
///  - board   发公共牌（翻牌 3 张 / 转牌 1 张 / 河牌 1 张）
///  - result  结算（resultBb = 我的净输赢，winnerSeat / villainCards 选填）
library;

const List<String> kPositions = [
  'UTG',
  'UTG+1',
  'MP',
  'HJ',
  'CO',
  'BTN',
  'SB',
  'BB',
];

const Map<String, String> kPositionCn = {
  'UTG': '枪口',
  'UTG+1': '枪口+1',
  'MP': '中位',
  'HJ': '高劫持',
  'CO': '关煞',
  'BTN': '庄位',
  'SB': '小盲',
  'BB': '大盲',
};

/// 翻前行动顺序（枪口先动）
const List<String> kPreOrder = [
  'UTG',
  'UTG+1',
  'MP',
  'HJ',
  'CO',
  'BTN',
  'SB',
  'BB',
];

/// 翻后行动顺序（小盲先动）
const List<String> kPostOrder = [
  'SB',
  'BB',
  'UTG',
  'UTG+1',
  'MP',
  'HJ',
  'CO',
  'BTN',
];

/// 牌桌环形布局角度（从正上方顺时针，单位度）
const Map<String, double> kSeatAngle = {
  'UTG+1': 0,
  'MP': 45,
  'HJ': 90,
  'CO': 135,
  'BTN': 180,
  'SB': 225,
  'BB': 270,
  'UTG': 315,
};

const int kStreetPreflop = 0;
const int kStreetFlop = 1;
const int kStreetTurn = 2;
const int kStreetRiver = 3;

const List<String> kStreetLabelsCn = ['翻前', '翻牌', '转牌', '河牌'];

const List<String> kStreetLabelsEn = ['Pre-Flop', 'Flop', 'Turn', 'River'];

const List<String> kRanks = [
  'A',
  'K',
  'Q',
  'J',
  'T',
  '9',
  '8',
  '7',
  '6',
  '5',
  '4',
  '3',
  '2'
];

const List<String> kSuits = ['s', 'h', 'd', 'c'];

String positionCn(String seat) => kPositionCn[seat] ?? seat;

/// BB 数值格式化：整数不带小数，否则最多 1 位有效小数
String fmtBb(double v) {
  if ((v - v.roundToDouble()).abs() < 1e-9) return v.toStringAsFixed(0);
  var s = v.toStringAsFixed(2);
  if (s.endsWith('0')) s = s.substring(0, s.length - 1);
  return s;
}

/// 牌面编码 'As' → 显示 'A♠'（'T' 显示为 '10'）
String cardLabel(String card) {
  if (card.length < 2) return card;
  final r = card[0] == 'T' ? '10' : card[0];
  final s = card[1];
  final sym = s == 's'
      ? '♠'
      : s == 'h'
          ? '♥'
          : s == 'd'
              ? '♦'
              : s == 'c'
                  ? '♣'
                  : s;
  return '$r$sym';
}

String rankLabel(String card) {
  if (card.isEmpty) return '';
  return card[0] == 'T' ? '10' : card[0];
}

String suitSymbol(String card) {
  if (card.length < 2) return '';
  switch (card[1]) {
    case 's':
      return '♠';
    case 'h':
      return '♥';
    case 'd':
      return '♦';
    case 'c':
      return '♣';
  }
  return '';
}

bool isRedCard(String card) =>
    card.length > 1 && (card[1] == 'h' || card[1] == 'd');

/// 连续牌串 'AsKdTh' → ['As', 'Kd', 'Th']
List<String> parseCards(String s) {
  final res = <String>[];
  for (var i = 0; i + 1 < s.length; i += 2) {
    res.add(s.substring(i, i + 2));
  }
  return res;
}

String cardsToStr(List<String> cards) => cards.join();

String actionLabelCn(String action, double amount) {
  switch (action) {
    case 'fold':
      return '弃牌';
    case 'check':
      return '过牌';
    case 'call':
      return '跟注 ${fmtBb(amount)} BB';
    case 'bet':
      return '下注 ${fmtBb(amount)} BB';
    case 'raise':
      return '加注 ${fmtBb(amount)} BB';
    case 'allin':
      return '全下 ${fmtBb(amount)} BB';
  }
  return action;
}

/// 动作短标签（面包屑 / 牌桌小标签用）
String actionShortCn(String action, double amount) {
  switch (action) {
    case 'fold':
      return '弃';
    case 'check':
      return '过';
    case 'call':
      return '跟${fmtBb(amount)}';
    case 'bet':
      return '注${fmtBb(amount)}';
    case 'raise':
      return '加到${fmtBb(amount)}';
    case 'allin':
      return '全下${fmtBb(amount)}';
  }
  return action;
}

// ========== 初始参数 ==========

class HandSetup {
  /// 盲注文本，如 '50/100'（1BB = 大盲）
  final String blinds;

  /// 前注（每人，BB；0 = 无）
  final double anteBb;

  /// 抓头（枪口贴，BB；0 = 无）
  final double strBb;

  final String heroSeat;
  final double effectiveBb;

  /// 每个座位的起步筹码（BB）。空 = 全部按 effectiveBb（默认一致）
  final Map<String, double> stacks;

  /// 我的手牌，如 'AsKd'
  final String heroCards;

  final int tableSize;

  const HandSetup({
    this.blinds = '50/100',
    this.anteBb = 0,
    this.strBb = 0,
    this.heroSeat = 'BTN',
    this.effectiveBb = 100,
    this.stacks = const {},
    this.heroCards = '',
    this.tableSize = 8,
  });

  /// 某座位本手牌起始筹码（BB）
  double stackOf(String seat) => stacks[seat] ?? effectiveBb;

  /// 是否有座位单独设了筹码
  bool get hasCustomStacks =>
      kPositions.any((s) => (stackOf(s) - effectiveBb).abs() > 1e-9);

  /// 1BB 折合港币（取盲注文本的大盲值）
  double get bbHkd {
    final parts = blinds.split('/');
    if (parts.length < 2) return 100;
    return double.tryParse(parts[1].trim()) ?? 100;
  }
}

// ========== 事件 ==========

class HandEvent {
  final String kind; // action | foldAll | checkAll | board | result
  final String? seat;
  final String? action; // fold | check | call | bet | raise | allin
  final double? amount; // 本次投入增量（BB）
  final List<String> seats;
  final List<String> cards;
  final double? resultBb;
  final String? winnerSeat;
  final List<String>? villainCards;

  const HandEvent({
    required this.kind,
    this.seat,
    this.action,
    this.amount,
    this.seats = const [],
    this.cards = const [],
    this.resultBb,
    this.winnerSeat,
    this.villainCards,
  });

  factory HandEvent.action(String seat, String action, [double amount = 0]) {
    return HandEvent(kind: 'action', seat: seat, action: action, amount: amount);
  }

  factory HandEvent.foldAll(List<String> seats) {
    return HandEvent(kind: 'foldAll', seats: seats);
  }

  factory HandEvent.checkAll(List<String> seats) {
    return HandEvent(kind: 'checkAll', seats: seats);
  }

  factory HandEvent.board(List<String> cards) {
    return HandEvent(kind: 'board', cards: cards);
  }

  /// 亮牌：某座位摊牌时秀出的两张牌
  factory HandEvent.show(String seat, List<String> cards) {
    return HandEvent(kind: 'show', seat: seat, cards: cards);
  }

  factory HandEvent.result({
    required double resultBb,
    String? winnerSeat,
    List<String>? villainCards,
  }) {
    return HandEvent(
      kind: 'result',
      resultBb: resultBb,
      winnerSeat: winnerSeat,
      villainCards: villainCards,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'kind': kind,
      if (seat != null) 'seat': seat,
      if (action != null) 'action': action,
      if (amount != null) 'amount': amount,
      if (seats.isNotEmpty) 'seats': seats,
      if (cards.isNotEmpty) 'cards': cards,
      if (resultBb != null) 'resultBb': resultBb,
      if (winnerSeat != null) 'winnerSeat': winnerSeat,
      if (villainCards != null && villainCards!.isNotEmpty)
        'villainCards': villainCards,
    };
  }

  factory HandEvent.fromJson(Map<String, dynamic> m) {
    return HandEvent(
      kind: (m['kind'] ?? 'action').toString(),
      seat: m['seat']?.toString(),
      action: m['action']?.toString(),
      amount: (m['amount'] as num?)?.toDouble(),
      seats: (m['seats'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
      cards: (m['cards'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
      resultBb: (m['resultBb'] as num?)?.toDouble(),
      winnerSeat: m['winnerSeat']?.toString(),
      villainCards:
          (m['villainCards'] as List?)?.map((e) => e.toString()).toList(),
    );
  }
}

/// 已发生的动作行（展示 / 分享图用）
class HandActionRow {
  final int street;
  final String seat;
  final String action;

  /// 展示金额：fold/check=0；call/bet=投入；raise/allin=本街累计到
  final double amount;
  final double potAfter;
  final int eventIndex;

  const HandActionRow({
    required this.street,
    required this.seat,
    required this.action,
    required this.amount,
    required this.potAfter,
    required this.eventIndex,
  });
}

/// 底池分层（主池 / 边池）
class PotLayer {
  /// 该层底池总额（BB）
  final double amount;

  /// 有资格争夺该层的座位（未弃牌且投入达到该层封顶）
  final List<String> eligible;

  /// 该层封顶（BB）
  final double cap;

  const PotLayer({
    required this.amount,
    required this.eligible,
    required this.cap,
  });
}

bool _sameSeats(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (final s in a) {
    if (!b.contains(s)) return false;
  }
  return true;
}

/// 按各座位投入分层计算主池 / 边池。
/// 例：A 投 20（全下）、B/C 各投 100 → 主池 60（A/B/C 可争）+ 边池 160（B/C 可争）。
/// 注意：没全下的玩家虽然投得少，仍可继续跟注，因此对更高层也有资格；
/// 只有「已弃牌」或「已全下且投入不足该层封顶」的座位被排除在资格之外。
List<PotLayer> computePotLayers(
    Map<String, double> contrib, Set<String> folded, Set<String> allIn) {
  final levels = contrib.values
      .where((v) => v > 1e-9)
      .map((v) => double.parse(v.toStringAsFixed(4)))
      .toSet()
      .toList()
    ..sort();
  final layers = <PotLayer>[];
  var prev = 0.0;
  for (final lv in levels) {
    final n = contrib.values.where((v) => v >= lv - 1e-9).length;
    final amount = (lv - prev) * n;
    if (amount > 1e-9) {
      final eligible = contrib.keys
          .where((s) =>
              !folded.contains(s) &&
              (contrib[s]! >= lv - 1e-9 || !allIn.contains(s)))
          .toList();
      if (layers.isNotEmpty && _sameSeats(layers.last.eligible, eligible)) {
        layers[layers.length - 1] = PotLayer(
          amount: layers.last.amount + amount,
          eligible: eligible,
          cap: lv,
        );
      } else {
        layers.add(PotLayer(amount: amount, eligible: eligible, cap: lv));
      }
    }
    prev = lv;
  }
  return layers;
}

/// 某座位若能收下全部可争的池，能赢到的底池总额（BB）
double winnablePotOf(List<PotLayer> layers, String seat) {
  var sum = 0.0;
  for (final l in layers) {
    if (l.eligible.contains(seat)) sum += l.amount;
  }
  return sum;
}

// ========== 状态 ==========

class HandState {
  final HandSetup setup;
  final int street; // 0 preflop .. 3 river
  final String phase; // action | deal | result | done
  final String? actor;
  final double pot;
  final Map<String, double> contrib;
  final Map<String, double> streetContrib;
  final Set<String> folded;
  final Set<String> allIn;
  final List<String> board;
  final double toCall;
  final double currentMax;
  final List<String> pending;
  final bool hasAggressive;
  final double streetStartPot;
  final List<HandActionRow> rows;
  final double? resultBb;
  final String? winnerSeat;
  final List<String> villainCards;

  /// 各座位摊牌亮出的牌（seat → 2 张牌）
  final Map<String, List<String>> shownCards;

  /// 底池分层（主池 / 边池），按投入封顶分层
  final List<PotLayer> potLayers;
  final String? lastStanding;
  final String? defaultWinnerSeat;
  final double heroNetIfWin;
  final double heroNetIfLose;
  final List<String> alive;
  final Map<int, double> streetStartPots;

  const HandState({
    required this.setup,
    required this.street,
    required this.phase,
    required this.actor,
    required this.pot,
    required this.contrib,
    required this.streetContrib,
    required this.folded,
    required this.allIn,
    required this.board,
    required this.toCall,
    required this.currentMax,
    required this.pending,
    required this.hasAggressive,
    required this.streetStartPot,
    required this.rows,
    this.resultBb,
    this.winnerSeat,
    required this.villainCards,
    this.shownCards = const {},
    this.potLayers = const [],
    required this.lastStanding,
    required this.defaultWinnerSeat,
    required this.heroNetIfWin,
    required this.heroNetIfLose,
    required this.alive,
    required this.streetStartPots,
  });

  int get pendingCount => pending.length;

  bool get isActorHero => actor == setup.heroSeat;

  /// 还要发几张公共牌（deal 阶段用）：0 张已发 → 翻牌 3 张；否则 1 张
  int get nextDealCount => board.isEmpty ? 3 : 1;

  String get nextDealLabelCn {
    if (board.isEmpty) return '翻牌';
    if (board.length == 3) return '转牌';
    return '河牌';
  }

  int get nextDealStreet => board.isEmpty
      ? kStreetFlop
      : (board.length == 3 ? kStreetTurn : kStreetRiver);

  /// 已占用的牌（手牌 + 已发公共牌）
  List<String> get usedCards => [...parseCards(setup.heroCards), ...board];

  /// 当前街某座位的最后一个动作行
  HandActionRow? currentStreetRowOf(String seat) {
    for (var i = rows.length - 1; i >= 0; i--) {
      final r = rows[i];
      if (r.street == street && r.seat == seat) return r;
    }
    return null;
  }
}

// ========== 重放 ==========

HandState replayHand(HandSetup setup, List<HandEvent> events) {
  final contrib = <String, double>{for (final s in kPositions) s: 0.0};
  var streetContrib = <String, double>{for (final s in kPositions) s: 0.0};
  final folded = <String>{};
  final allIn = <String>{};
  final board = <String>[];
  final rows = <HandActionRow>[];
  final streetStartPots = <int, double>{};
  var pot = 0.0;
  var street = 0;
  var streetStartPot = 0.0;
  var currentMax = 0.0;
  var acted = <String>{};
  var nextIndex = 0;
  var hasAggressive = false;
  double? resultBb;
  String? winnerSeat;
  var villainCards = <String>[];
  final shownCards = <String, List<String>>{};
  String? lastAggressor;

  // 前注（所有人，死钱）
  if (setup.anteBb > 0) {
    for (final s in kPositions) {
      contrib[s] = contrib[s]! + setup.anteBb;
      pot += setup.anteBb;
    }
  }
  // 盲注
  contrib['SB'] = contrib['SB']! + 0.5;
  streetContrib['SB'] = 0.5;
  pot += 0.5;
  contrib['BB'] = contrib['BB']! + 1.0;
  streetContrib['BB'] = 1.0;
  pot += 1.0;
  currentMax = 1.0;
  // 抓头：枪口贴 X BB（强制下注，不算激进动作，抓头者仍有最后行动权）
  if (setup.strBb > 0) {
    contrib['UTG'] = contrib['UTG']! + setup.strBb;
    streetContrib['UTG'] = setup.strBb;
    pot += setup.strBb;
    currentMax = setup.strBb;
    nextIndex = 1; // 枪口+1 先行动
  }
  streetStartPot = 0;
  streetStartPots[0] = pot;

  List<String> orderOf(int st) => st == 0 ? kPreOrder : kPostOrder;

  bool canAct(String s) => !folded.contains(s) && !allIn.contains(s);

  bool isSettled(String s) =>
      acted.contains(s) && (streetContrib[s]! - currentMax).abs() < 1e-9;

  List<String> computePending() {
    final order = orderOf(street);
    final res = <String>[];
    for (var k = 0; k < order.length; k++) {
      final s = order[(nextIndex + k) % order.length];
      if (!canAct(s)) continue;
      if (isSettled(s)) continue;
      res.add(s);
    }
    return res;
  }

  void record(int eventIndex, String seat, String action, double displayAmt) {
    rows.add(HandActionRow(
      street: street,
      seat: seat,
      action: action,
      amount: displayAmt,
      potAfter: pot,
      eventIndex: eventIndex,
    ));
  }

  void applyAction(int eventIndex, String seat, String action, double amount) {
    if (!kPositions.contains(seat)) return;
    final order = orderOf(street);
    final idx = order.indexOf(seat);
    if (idx >= 0) nextIndex = (idx + 1) % order.length;
    switch (action) {
      case 'fold':
        folded.add(seat);
        record(eventIndex, seat, 'fold', 0);
        break;
      case 'check':
        acted.add(seat);
        record(eventIndex, seat, 'check', 0);
        break;
      case 'call':
        var amt = amount;
        final cap = setup.stackOf(seat) - contrib[seat]!;
        if (amt > cap + 1e-9) {
          // 筹码不够跟注 → 只能全下（短全下）
          amt = cap < 0 ? 0.0 : cap;
          allIn.add(seat);
        }
        contrib[seat] = contrib[seat]! + amt;
        streetContrib[seat] = streetContrib[seat]! + amt;
        pot += amt;
        acted.add(seat);
        record(eventIndex, seat, 'call', amt);
        break;
      case 'bet':
        contrib[seat] = contrib[seat]! + amount;
        streetContrib[seat] = streetContrib[seat]! + amount;
        pot += amount;
        currentMax = streetContrib[seat]!;
        acted = {seat};
        hasAggressive = true;
        lastAggressor = seat;
        record(eventIndex, seat, 'bet', amount);
        break;
      case 'raise':
        contrib[seat] = contrib[seat]! + amount;
        streetContrib[seat] = streetContrib[seat]! + amount;
        pot += amount;
        currentMax = streetContrib[seat]!;
        acted = {seat};
        hasAggressive = true;
        lastAggressor = seat;
        record(eventIndex, seat, 'raise', streetContrib[seat]!);
        break;
      case 'allin':
        var amt = amount;
        final cap = setup.stackOf(seat) - contrib[seat]!;
        if (amt > cap + 1e-9) amt = cap < 0 ? 0.0 : cap;
        contrib[seat] = contrib[seat]! + amt;
        streetContrib[seat] = streetContrib[seat]! + amt;
        pot += amt;
        allIn.add(seat);
        if (streetContrib[seat]! > currentMax + 1e-9) {
          currentMax = streetContrib[seat]!;
          acted = {seat};
          hasAggressive = true;
          lastAggressor = seat;
        } else {
          acted.add(seat);
        }
        record(eventIndex, seat, 'allin', streetContrib[seat]!);
        break;
    }
  }

  for (var ei = 0; ei < events.length; ei++) {
    final e = events[ei];
    if (e.kind == 'board') {
      board.addAll(e.cards);
      street = board.length >= 5 ? 3 : (board.length >= 4 ? 2 : 1);
      streetContrib = {for (final s in kPositions) s: 0.0};
      currentMax = 0;
      acted = {};
      hasAggressive = false;
      lastAggressor = null;
      nextIndex = 0;
      streetStartPot = pot;
      streetStartPots[street] = pot;
      continue;
    }
    if (e.kind == 'result') {
      resultBb = e.resultBb;
      winnerSeat = e.winnerSeat;
      villainCards = [...?e.villainCards];
      continue;
    }
    if (e.kind == 'show') {
      final s = e.seat;
      if (s != null && e.cards.isNotEmpty) {
        shownCards[s] = [...e.cards];
      }
      continue;
    }
    if (e.kind == 'action') {
      applyAction(ei, e.seat ?? '', e.action ?? '', e.amount ?? 0);
      continue;
    }
    if (e.kind == 'foldAll') {
      var guard = 0;
      while (guard++ < 12) {
        final pending = computePending();
        if (pending.isEmpty) break;
        final aliveBefore =
            kPositions.where((s) => !folded.contains(s)).length;
        if (aliveBefore <= 1) break;
        // 不替 hero 做决定：轮到 hero 就停
        if (pending.first == setup.heroSeat) break;
        applyAction(ei, pending.first, 'fold', 0);
        final aliveAfter = kPositions.where((s) => !folded.contains(s)).length;
        if (aliveAfter <= 1) break;
      }
      continue;
    }
    if (e.kind == 'checkAll') {
      var guard = 0;
      while (guard++ < 12) {
        final pending = computePending();
        if (pending.isEmpty) break;
        final s = pending.first;
        // 有人还欠注（需要跟注）→ 不能用「全过牌」批量跳过
        final need = currentMax - (streetContrib[s] ?? 0);
        if (need > 1e-9) break;
        applyAction(ei, s, 'check', 0);
      }
      continue;
    }
  }

  final alive = kPositions.where((s) => !folded.contains(s)).toList();
  final pending = computePending();
  String phase;
  String? actor;
  if (events.any((e) => e.kind == 'result')) {
    phase = 'done';
  } else if (alive.length <= 1) {
    phase = 'result';
  } else if (pending.isNotEmpty) {
    phase = 'action';
    actor = pending.first;
  } else if (street >= 3) {
    phase = 'result';
  } else {
    phase = 'deal';
  }

  final heroContrib = contrib[setup.heroSeat] ?? 0;
  final winnerByFold = alive.length == 1 ? alive.first : null;
  String? defaultWinner;
  if (winnerByFold != null && winnerByFold != setup.heroSeat) {
    defaultWinner = winnerByFold;
  } else if (lastAggressor != null && lastAggressor != setup.heroSeat) {
    defaultWinner = lastAggressor;
  }

  final double tc = actor == null
      ? 0.0
      : (currentMax - (streetContrib[actor] ?? 0))
          .clamp(0.0, 99999.0)
          .toDouble();

  final layers = computePotLayers(contrib, folded, allIn);
  final heroWinnable = winnablePotOf(layers, setup.heroSeat);

  return HandState(
    setup: setup,
    street: street,
    phase: phase,
    actor: actor,
    pot: pot,
    contrib: contrib,
    streetContrib: streetContrib,
    folded: folded,
    allIn: allIn,
    board: List.unmodifiable(board),
    toCall: tc,
    currentMax: currentMax,
    pending: pending,
    hasAggressive: hasAggressive,
    streetStartPot: streetStartPot,
    rows: rows,
    resultBb: resultBb,
    winnerSeat: winnerSeat,
    villainCards: villainCards,
    shownCards: shownCards,
    potLayers: layers,
    lastStanding: winnerByFold,
    defaultWinnerSeat: defaultWinner,
    heroNetIfWin: heroWinnable - heroContrib,
    heroNetIfLose: -heroContrib,
    alive: alive,
    streetStartPots: streetStartPots,
  );
}
