import 'package:flutter/foundation.dart';

/// 金额隐私遮罩：隐藏时盈利金额统一显示固定 4 个星号（不泄露位数）
const String kMaskedNumber = '****';

/// 金额隐私开关（仅本次运行有效，不落盘；重启 APP 自动恢复显示）
class PrivacyProvider extends ChangeNotifier {
  bool _hidden = false;
  bool get hidden => _hidden;

  void toggle() {
    _hidden = !_hidden;
    notifyListeners();
  }
}
