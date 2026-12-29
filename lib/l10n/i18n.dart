import 'strings_en.dart';

/// 轻量国际化：key = 中文原文，英文查 [kEnStrings]；未翻译时回落中文。
/// 带插值的文案用 `{name}` 占位，例如：
///   tr('累计 {n} 场 · 胜率 {r}%', {'n': 12, 'r': '55.5'})
///
/// 纯 Dart（不依赖 Flutter），utils 里的纯计算/引擎代码也能直接用。
class I18n {
  static String lang = 'zh';

  static bool get isEn => lang == 'en';

  static String t(String zh, [Map<String, Object?>? args]) {
    var s = isEn ? (kEnStrings[zh] ?? zh) : zh;
    if (args != null && args.isNotEmpty) {
      for (final e in args.entries) {
        s = s.replaceAll('{${e.key}}', '${e.value}');
      }
    }
    return s;
  }
}

/// 全局翻译函数（不依赖 BuildContext）
String tr(String zh, [Map<String, Object?>? args]) => I18n.t(zh, args);
