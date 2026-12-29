import '../models/exchange_record.dart';
import '../models/poker_record.dart';
import '../l10n/i18n.dart';

/// 单条 BR 变动（明细页流水）
class BankrollEntry {
  final DateTime time;
  final String title;

  /// 港币变动额（正 = 增加，负 = 减少）
  final double delta;

  /// 'session' 场次 / 'exchangeIn' 购汇 / 'exchangeOut' 结汇
  final String kind;

  const BankrollEntry({
    required this.time,
    required this.title,
    required this.delta,
    required this.kind,
  });
}

/// BR 计算结果（基准 + 基准时间点之后的场次与港币存取）
class BankrollSnapshot {
  final bool isSet;
  final double anchorValue;
  final DateTime? anchorTime;
  final double sessionNet;
  final double exchangeNet;
  final int sessionCount;
  final int exchangeCount;

  /// 基准时间点之前、未计入 BR 的场次 / 兑换笔数（仅提示用）
  final int skippedSessionCount;
  final int skippedExchangeCount;
  final double current;
  final List<BankrollEntry> entries;

  const BankrollSnapshot({
    required this.isSet,
    required this.anchorValue,
    required this.anchorTime,
    required this.sessionNet,
    required this.exchangeNet,
    required this.sessionCount,
    required this.exchangeCount,
    this.skippedSessionCount = 0,
    this.skippedExchangeCount = 0,
    required this.current,
    required this.entries,
  });

  static const empty = BankrollSnapshot(
    isSet: false,
    anchorValue: 0,
    anchorTime: null,
    sessionNet: 0,
    exchangeNet: 0,
    sessionCount: 0,
    exchangeCount: 0,
    current: 0,
    entries: [],
  );
}

/// 计算当前资金 BR：
///   BR = 基准值 + 基准时间点之后的场次盈亏(HKD) + 基准时间点之后的港币存取净额
///
/// 口径（用户拍板）：
/// - 场次全部按港币计（若出现 CNY 记录，按传入汇率折算成 HKD，与账单页一致）
/// - 港币→人民币（取现结汇）：BR 减 hkdCash
/// - 人民币→港币（购汇）：BR 加 hkdCash
/// - 不计手续费（用户口径：取现没有手续费这回事）
/// - 基准时间点之前的记录不计入（基准数值本身已包含它们）
BankrollSnapshot computeBankroll({
  required double? anchorValue,
  required DateTime? anchorTime,
  required List<PokerRecord> records,
  required List<ExchangeRecord> exchanges,
  required double exchangeRate,
}) {
  if (anchorValue == null || anchorTime == null) {
    return BankrollSnapshot.empty;
  }

  var sessionNet = 0.0;
  var exchangeNet = 0.0;
  var sessionCount = 0;
  var exchangeCount = 0;
  var skippedSessions = 0;
  var skippedExchanges = 0;
  final entries = <BankrollEntry>[];

  for (final r in records) {
    if (r.recordTime.isBefore(anchorTime)) {
      skippedSessions++;
      continue;
    }
    final hkd = r.getAmountIn('HKD', exchangeRate);
    sessionNet += hkd;
    sessionCount++;
    entries.add(BankrollEntry(
      time: r.recordTime,
      title: tr('场次 · {loc}', {'loc': r.location}),
      delta: hkd,
      kind: 'session',
    ));
  }

  for (final e in exchanges) {
    if (e.createTime.isBefore(anchorTime)) {
      skippedExchanges++;
      continue;
    }
    final isIn = e.direction == ExchangeDirection.cnyToHkd;
    final delta = isIn ? e.hkdCash : -e.hkdCash;
    exchangeNet += delta;
    exchangeCount++;
    entries.add(BankrollEntry(
      time: e.createTime,
      title: isIn ? tr('购汇 · 人民币→港币') : tr('结汇 · 港币→人民币'),
      delta: delta,
      kind: isIn ? 'exchangeIn' : 'exchangeOut',
    ));
  }

  entries.sort((a, b) => b.time.compareTo(a.time));

  return BankrollSnapshot(
    isSet: true,
    anchorValue: anchorValue,
    anchorTime: anchorTime,
    sessionNet: sessionNet,
    exchangeNet: exchangeNet,
    sessionCount: sessionCount,
    exchangeCount: exchangeCount,
    skippedSessionCount: skippedSessions,
    skippedExchangeCount: skippedExchanges,
    current: anchorValue + sessionNet + exchangeNet,
    entries: entries,
  );
}
