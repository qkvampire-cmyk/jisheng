import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
import '../models/travel_expense.dart';

/// 行程开销（独立模块：与牌局无关的机票/酒店/餐饮等出行成本）
class TravelExpenseProvider extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;

  List<TravelExpense> _records = [];
  bool _isLoading = false;

  List<TravelExpense> get records => _records;
  bool get isLoading => _isLoading;

  Future<void> load() async {
    _isLoading = true;
    notifyListeners();
    try {
      _records = await _db.getAllExpenses();
    } catch (e) {
      debugPrint('TravelExpenseProvider.load 失败: $e');
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<int> add(TravelExpense e) async {
    final id = await _db.insertExpense(e);
    await load();
    return id;
  }

  Future<void> update(TravelExpense e) async {
    await _db.updateExpense(e);
    await load();
  }

  Future<void> remove(int id) async {
    await _db.deleteExpense(id);
    await load();
  }

  Future<void> addAll(List<TravelExpense> list) async {
    await _db.insertExpenses(list);
    await load();
  }
}
