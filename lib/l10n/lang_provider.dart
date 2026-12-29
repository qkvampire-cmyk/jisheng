import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'i18n.dart';

/// 语言状态：zh / en，持久化 prefs `app_lang`
class LangProvider extends ChangeNotifier {
  static const _kLang = 'app_lang';
  String _lang = 'zh';

  String get lang => _lang;
  bool get isEn => _lang == 'en';

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    var l = prefs.getString(_kLang);
    if (l == null) {
      // 首次启动跟随系统：英文系统默认英文，其余中文
      final sys = ui.PlatformDispatcher.instance.locale.languageCode;
      l = sys == 'en' ? 'en' : 'zh';
    }
    _lang = l == 'en' ? 'en' : 'zh';
    I18n.lang = _lang;
    notifyListeners();
  }

  Future<void> setLang(String l) async {
    final next = l == 'en' ? 'en' : 'zh';
    if (next == _lang) return;
    _lang = next;
    I18n.lang = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLang, next);
    notifyListeners();
  }
}
