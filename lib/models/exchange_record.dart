/// 兑换方向
enum ExchangeDirection {
  /// 港币 → 人民币（结汇：取现港币，换人民币到银行卡）
  hkdToCny,

  /// 人民币 → 港币（购汇：用人民币换港币现金）
  cnyToHkd,
}

/// 存储/显示用的方向标识
extension ExchangeDirectionX on ExchangeDirection {
  /// 存库值（也用于 Excel 兼容解析）
  String get id =>
      this == ExchangeDirection.cnyToHkd ? 'cny2hkd' : 'hkd2cny';

  /// 显示名（卡片刻度/Excel 方向列）
  String get label =>
      this == ExchangeDirection.cnyToHkd ? '人民币→港币' : '港币→人民币';
}

/// 解析方向（数据库旧值/Excel 文本都容忍；认不出默认港币→人民币，老数据都是这个方向）
ExchangeDirection parseExchangeDirection(Object? raw) {
  final s = (raw ?? '').toString().trim().toLowerCase();
  if (s.isEmpty) return ExchangeDirection.hkdToCny;
  if (s.contains('cny2hkd') ||
      s.contains('cnytohkd') ||
      s.contains('cny→hkd') ||
      s.contains('cny->hkd') ||
      s.contains('人民币→港币') ||
      s.contains('人民币->港币') ||
      s.contains('购汇')) {
    return ExchangeDirection.cnyToHkd;
  }
  return ExchangeDirection.hkdToCny;
}

/// 港币存取兑换流水记录
class ExchangeRecord {
  final int? id;

  /// 兑换方向（默认港币→人民币，兼容老数据）
  final ExchangeDirection direction;

  final DateTime createTime; // 取现/操作时间

  /// 港币金额（港币→人民币 = 换出的港币；人民币→港币 = 收到的港币）
  final double hkdCash;

  /// 人民币金额（港币→人民币 = 到账人民币，0 表示待结汇；人民币→港币 = 付出人民币）
  final double bankCny;

  /// 实际成交汇率，人民币对港币（CNY / HKD），正反方向同口径
  final double actualRate;

  /// 手续费（币种随方向：港币→人民币=港币；人民币→港币=人民币）
  /// 列名沿用旧库 fee_hkd 以兼容老数据
  final double fee;

  final String? remark; // 备注

  const ExchangeRecord({
    this.id,
    this.direction = ExchangeDirection.hkdToCny,
    required this.createTime,
    required this.hkdCash,
    required this.bankCny,
    required this.actualRate,
    this.fee = 0,
    this.remark,
  });

  /// 手续费币种（跟随付出的币种）
  String get feeCurrency =>
      direction == ExchangeDirection.cnyToHkd ? 'CNY' : 'HKD';

  bool get isCnyToHkd => direction == ExchangeDirection.cnyToHkd;

  /// 从 hkdCash 和 bankCny 自动计算 actualRate
  factory ExchangeRecord.fromAmounts({
    int? id,
    ExchangeDirection direction = ExchangeDirection.hkdToCny,
    required DateTime createTime,
    required double hkdCash,
    required double bankCny,
    double fee = 0,
    String? remark,
  }) {
    final rate = hkdCash > 0 ? bankCny / hkdCash : 0.0;
    return ExchangeRecord(
      id: id,
      direction: direction,
      createTime: createTime,
      hkdCash: hkdCash,
      bankCny: bankCny,
      actualRate: rate,
      fee: fee,
      remark: remark,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'direction': direction.id,
      'create_time': createTime.millisecondsSinceEpoch,
      'hkd_cash': hkdCash,
      'bank_cny': bankCny,
      'actual_rate': actualRate,
      'fee_hkd': fee,
      'remark': remark,
    };
  }

  factory ExchangeRecord.fromMap(Map<String, dynamic> map) {
    // 容错解析：旧库可能缺列/null（曾导致整张兑换表读成空表、导出空表）
    double numOf(Object? v, [double fallback = 0]) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? fallback;
      return fallback;
    }

    final timeRaw = map['create_time'];
    final createTime = timeRaw is int
        ? DateTime.fromMillisecondsSinceEpoch(timeRaw)
        : DateTime.now();
    final hkd = numOf(map['hkd_cash']);
    final cny = numOf(map['bank_cny']);
    final rateRaw = map['actual_rate'];
    final rate = rateRaw == null
        ? (hkd > 0 ? cny / hkd : 0.0)
        : numOf(rateRaw);

    return ExchangeRecord(
      id: map['id'] as int?,
      direction: parseExchangeDirection(map['direction']),
      createTime: createTime,
      hkdCash: hkd,
      bankCny: cny,
      actualRate: rate,
      fee: numOf(map['fee_hkd']),
      remark: map['remark'] as String?,
    );
  }

  ExchangeRecord copyWith({
    int? id,
    ExchangeDirection? direction,
    DateTime? createTime,
    double? hkdCash,
    double? bankCny,
    double? actualRate,
    double? fee,
    String? remark,
  }) {
    return ExchangeRecord(
      id: id ?? this.id,
      direction: direction ?? this.direction,
      createTime: createTime ?? this.createTime,
      hkdCash: hkdCash ?? this.hkdCash,
      bankCny: bankCny ?? this.bankCny,
      actualRate: actualRate ?? this.actualRate,
      fee: fee ?? this.fee,
      remark: remark ?? this.remark,
    );
  }
}
