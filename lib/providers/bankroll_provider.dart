import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 资金 BR 基准（用户手工输入的「现在港币 BR」+ 设定时间）
///
/// 当前 BR 不存库，始终由 [computeBankroll] 从基准 + 场次 + 兑换流水实时算出，
/// 删改记录/改汇率自动重算不会漂。这里只负责基准值的持久化。
class BankrollProvider extends ChangeNotifier {
  static const _kAnchorValue = 'br_anchor_value';
  static const _kAnchorTime = 'br_anchor_time';

  double? _anchorValue;
  DateTime? _anchorTime;
  bool _loaded = false;

  double? get anchorValue => _anchorValue;
  DateTime? get anchorTime => _anchorTime;
  bool get isSet => _anchorValue != null && _anchorTime != null;
  bool get isLoaded => _loaded;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _anchorValue = prefs.getDouble(_kAnchorValue);
    final ms = prefs.getInt(_kAnchorTime);
    _anchorTime = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    _loaded = true;
    notifyListeners();
  }

  /// 设置 / 重设基准：value = 当前实际港币 BR，time 默认取现在
  Future<void> setAnchor({required double value, DateTime? time}) async {
    _anchorValue = value;
    _anchorTime = time ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kAnchorValue, value);
    await prefs.setInt(_kAnchorTime, _anchorTime!.millisecondsSinceEpoch);
    notifyListeners();
  }
}
