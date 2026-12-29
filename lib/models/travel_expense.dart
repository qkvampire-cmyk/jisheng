/// 未关联任何行程的开销 bucket key（仅用于界面分组，不落库）
const int kExpenseUnlinked = -999;

/// 行程开销（与牌局无关的出行成本：机票/高铁/酒店/餐饮/当地交通/其他）
///
/// tripId 语义：
///   0     = 当前行程（未分组段，跟随账单页「未分组」记录）
///   null  = 不关联（明确不属于任何行程）
///   >0    = 具体行程（与 poker_records.trip_id 同一套编号）
class TravelExpense {
  final int? id;
  final DateTime spentAt;
  final String category;
  final double amount;
  final String currency; // CNY / HKD
  final int? tripId;
  final String? remark;

  const TravelExpense({
    this.id,
    required this.spentAt,
    required this.category,
    required this.amount,
    this.currency = 'CNY',
    this.tripId = 0,
    this.remark,
  });

  /// 预设类别（存库为中文，显示走 tr 翻译）
  static const List<String> categories = [
    '机票',
    '高铁',
    '酒店',
    '餐饮',
    '当地交通',
    '其他',
  ];

  /// 折合港币（1 HKD = exchangeRate CNY）
  double hkdValue(double exchangeRate) =>
      currency == 'HKD' ? amount : amount / exchangeRate;

  /// 折合人民币
  double cnyValue(double exchangeRate) =>
      currency == 'CNY' ? amount : amount * exchangeRate;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'spent_at': spentAt.millisecondsSinceEpoch,
      'category': category,
      'amount': amount,
      'currency': currency,
      'trip_id': tripId,
      'remark': remark,
    };
  }

  factory TravelExpense.fromMap(Map<String, dynamic> map) {
    double numOf(Object? v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? 0;
      return 0;
    }

    final t = map['spent_at'];
    return TravelExpense(
      id: map['id'] as int?,
      spentAt:
          t is int ? DateTime.fromMillisecondsSinceEpoch(t) : DateTime.now(),
      category: (map['category'] as String?) ?? '其他',
      amount: numOf(map['amount']),
      currency: (map['currency'] as String?) ?? 'CNY',
      tripId: map['trip_id'] as int?,
      remark: map['remark'] as String?,
    );
  }

  TravelExpense copyWith({
    int? id,
    DateTime? spentAt,
    String? category,
    double? amount,
    String? currency,
    int? tripId,
    String? remark,
  }) {
    return TravelExpense(
      id: id ?? this.id,
      spentAt: spentAt ?? this.spentAt,
      category: category ?? this.category,
      amount: amount ?? this.amount,
      currency: currency ?? this.currency,
      tripId: tripId ?? this.tripId,
      remark: remark ?? this.remark,
    );
  }
}
