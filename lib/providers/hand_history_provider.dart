import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/database_helper.dart';
import '../models/hand_history.dart';
import '../utils/hand_text.dart';

/// 牌谱（手牌记录）数据中枢 + 准备页「上次设置」记忆
class HandHistoryProvider extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;

  List<HandHistory> _hands = [];
  bool _isLoading = false;
  String? _loadError;

  // 上次准备页设置（盲注 / 有效筹码 / 位置 / 前注抓头）
  String _lastBlinds = '50/100';
  double _lastEffBb = 100;
  String _lastSeat = 'BTN';
  double _lastAnteBb = 0;
  double _lastStrBb = 0;

  List<HandHistory> get hands => _hands;
  bool get isLoading => _isLoading;
  String? get loadError => _loadError;

  String get lastBlinds => _lastBlinds;
  double get lastEffBb => _lastEffBb;
  String get lastSeat => _lastSeat;
  double get lastAnteBb => _lastAnteBb;
  double get lastStrBb => _lastStrBb;

  Future<void> load() async {
    _isLoading = true;
    notifyListeners();
    try {
      final rows = await _db.getAllHandRows();
      _hands = rows.map((m) => HandHistory.fromMap(m)).toList();
      _loadError = null;
    } catch (e) {
      _loadError = '$e';
    }
    final prefs = await SharedPreferences.getInstance();
    _lastBlinds = prefs.getString('hand_last_blinds') ?? '50/100';
    _lastEffBb = prefs.getDouble('hand_last_eff') ?? 100;
    _lastSeat = prefs.getString('hand_last_seat') ?? 'BTN';
    _lastAnteBb = prefs.getDouble('hand_last_ante') ?? 0;
    _lastStrBb = prefs.getDouble('hand_last_str') ?? 0;
    _isLoading = false;
    notifyListeners();
  }

  Future<void> saveLastSetup({
    required String blinds,
    required double effBb,
    required String seat,
    required double anteBb,
    required double strBb,
  }) async {
    _lastBlinds = blinds;
    _lastEffBb = effBb;
    _lastSeat = seat;
    _lastAnteBb = anteBb;
    _lastStrBb = strBb;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('hand_last_blinds', blinds);
    await prefs.setDouble('hand_last_eff', effBb);
    await prefs.setString('hand_last_seat', seat);
    await prefs.setDouble('hand_last_ante', anteBb);
    await prefs.setDouble('hand_last_str', strBb);
  }

  /// 批量导入牌谱（换机还原用）：全部入库后只重载一次，再按场次刷新文字牌谱
  Future<int> addHands(List<HandHistory> list) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final recordIds = <int>{};
    var added = 0;
    for (final hand in list) {
      final map = hand.toMap()..remove('id');
      map['created_at'] = hand.createdAt ?? now;
      map['updated_at'] = now;
      await _db.insertHand(map);
      if (hand.recordId != null) recordIds.add(hand.recordId!);
      added++;
    }
    if (added > 0) await _reloadHands();
    for (final rid in recordIds) {
      await syncRecordNotes(rid);
    }
    return added;
  }

  Future<int> addHand(HandHistory hand) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = hand.toMap()..remove('id');
    map['created_at'] = hand.createdAt ?? now;
    map['updated_at'] = now;
    final id = await _db.insertHand(map);
    await _reloadHands();
    await syncRecordNotes(hand.recordId);
    return id;
  }

  Future<void> updateHand(HandHistory hand) async {
    if (hand.id == null) return;
    final map = hand.toMap();
    if (map['created_at'] == null) map.remove('created_at');
    map['updated_at'] = DateTime.now().millisecondsSinceEpoch;
    await _db.updateHand(map);
    await _reloadHands();
    await syncRecordNotes(hand.recordId);
  }

  Future<void> deleteHand(int id) async {
    int? recordId;
    for (final h in _hands) {
      if (h.id == id) {
        recordId = h.recordId;
        break;
      }
    }
    await _db.deleteHand(id);
    await _reloadHands();
    await syncRecordNotes(recordId);
  }

  /// 场次保存后回填：把打卡期间记的牌谱挂到该场次
  Future<void> linkSession(int sessionKey, int recordId) async {
    await _db.linkHandsToRecord(sessionKey, recordId);
    await _reloadHands();
    await syncRecordNotes(recordId);
  }

  /// 牌谱变化后重生成该场次的「牌谱备注」（文字牌谱，随 Excel 导出）
  /// 返回是否改动了记录（调用方据此刷新 PokerProvider）
  Future<bool> syncRecordNotes(int? recordId) async {
    if (recordId == null) return false;
    final rec = await _db.getRecordById(recordId);
    if (rec == null) return false;
    final hands = _hands.where((h) => h.recordId == recordId).toList();
    final text = buildHandNotesText(hands);
    final current = rec.handNotes ?? '';
    if (current == text) return false;
    await _db.updateRecord(rec.copyWith(handNotes: text));
    return true;
  }

  Future<void> _reloadHands() async {
    final rows = await _db.getAllHandRows();
    _hands = rows.map((m) => HandHistory.fromMap(m)).toList();
    notifyListeners();
  }

  HandHistory? byId(int id) {
    for (final h in _hands) {
      if (h.id == id) return h;
    }
    return null;
  }

  List<HandHistory> forRecord(int recordId) {
    return _hands.where((h) => h.recordId == recordId).toList();
  }

  /// 按场次筛选：recordId 精确匹配，或打卡 sessionKey 匹配（还没收工保存场次时）
  List<HandHistory> forSession({int? recordId, int? sessionKey}) {
    if (recordId == null && sessionKey == null) return _hands;
    return _hands
        .where((h) =>
            (recordId != null && h.recordId == recordId) ||
            (sessionKey != null && h.sessionKey == sessionKey))
        .toList();
  }
}
