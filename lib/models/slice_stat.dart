/// 统计切片聚合结果（按场地 / 盲注级别 / 星期 / 月份）
class SliceStat {
  final String label;

  /// 场次数
  final int sessions;

  /// 总时长（小时）
  final double hours;

  /// 净盈亏（HKD）
  final double hkd;

  /// 可解析盲注场次的 bb 汇总（hkd / 大盲值）
  final double bbTotal;

  /// 可解析盲注场次的时长合计（bb/h 分母）
  final double bbHours;

  const SliceStat({
    required this.label,
    required this.sessions,
    required this.hours,
    required this.hkd,
    required this.bbTotal,
    required this.bbHours,
  });

  /// 是否可算 BB/h（有可解析盲注且时长>0 的场次）
  bool get hasBb => bbHours > 0;

  /// BB/小时 = Σ(hkd/bb) ÷ Σ(可解析场次时长)；混合盲注按各自 bb 折算
  double get bbPerHour => hasBb ? bbTotal / bbHours : 0;

  /// 港币每小时
  double get hkdPerHour => hours > 0 ? hkd / hours : 0;
}
