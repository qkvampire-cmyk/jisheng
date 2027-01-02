import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/database_helper.dart';
import '../models/poker_record.dart';
import '../models/record_segment.dart';
import '../models/slice_stat.dart';
import '../models/time_range.dart';
import '../utils/volatility_calculator.dart' show bbValueOf;

class PokerProvider extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;

  List<PokerRecord> _records = [];
  List<String> _locations = [];
  double _exchangeRate = 0.8678; // 默认 1 HKD = 0.8678 CNY (2026-07-11 实时中间价)
  String _lastLocation = '';
  String _lastTableType = '';
  String _lastBlind = '';
  TimeRangeSelection _timeRange = const TimeRangeSelection();
  bool _isLoading = false;
  bool _tripEnded = false; // 行程已封顶：新记录自动开新行程
  String? _locationFilter; // 场地筛选：null = 全部场地

  List<PokerRecord> get records => _records;
  List<String> get locations => _locations;
  double get exchangeRate => _exchangeRate;
  String get lastLocation => _lastLocation;
  String get lastTableType => _lastTableType;
  String get lastBlind => _lastBlind;
  TimeRangeSelection get timeRange => _timeRange;
  bool get isLoading => _isLoading;
  bool get tripEnded => _tripEnded;
  String? get locationFilter => _locationFilter;

  /// 常用盲注级别
  static const List<String> presetBlinds = [
    '50/100',
    '100/200',
    '200/400',
    '300/600',
    '500/1000',
    '1000/2000',
  ];

  Future<void> init() async {
    _isLoading = true;
    notifyListeners();

    try {
      await _loadExchangeRate();
      await _loadLastLocation();
      await _loadLastTableType();
      await _loadLastBlind();
      await _loadTimeRange();
      await _loadTripEnded();
      await loadRecords();
      await loadLocations();
    } catch (e) {
      // 任何一步失败也不能让账单页永久转圈
      debugPrint('PokerProvider.init 失败: $e');
      try {
        await loadRecords();
      } catch (_) {}
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> _loadExchangeRate() async {
    final prefs = await SharedPreferences.getInstance();
    _exchangeRate = prefs.getDouble('exchange_rate') ?? 0.8678;
  }

  Future<void> _loadLastLocation() async {
    final prefs = await SharedPreferences.getInstance();
    _lastLocation = prefs.getString('last_location') ?? '';
  }

  Future<void> _loadLastTableType() async {
    final prefs = await SharedPreferences.getInstance();
    _lastTableType = prefs.getString('last_table_type') ?? '';
  }

  Future<void> _loadLastBlind() async {
    final prefs = await SharedPreferences.getInstance();
    _lastBlind = prefs.getString('last_blind') ?? '';
  }

  Future<void> setExchangeRate(double rate) async {
    _exchangeRate = rate;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('exchange_rate', rate);
    notifyListeners();
  }

  Future<void> setLastLocation(String location) async {
    _lastLocation = location;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_location', location);
  }

  Future<void> setLastBlind(String blind) async {
    _lastBlind = blind;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_blind', blind);
  }

  Future<void> setLastTableType(String tableType) async {
    _lastTableType = tableType;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_table_type', tableType);
  }

  Future<void> _loadTimeRange() async {
    final prefs = await SharedPreferences.getInstance();
    final typeStr = prefs.getString('time_range_type') ?? 'all';
    final type = TimeRangeType.values.firstWhere(
      (t) => t.name == typeStr,
      orElse: () => TimeRangeType.all,
    );
    DateTime? customStart;
    final startMs = prefs.getInt('time_range_custom_start');
    if (startMs != null)
      customStart = DateTime.fromMillisecondsSinceEpoch(startMs);
    DateTime? customEnd;
    final endMs = prefs.getInt('time_range_custom_end');
    if (endMs != null) customEnd = DateTime.fromMillisecondsSinceEpoch(endMs);
    List<int>? tripIds;
    final tripStr = prefs.getString('time_range_trip_ids');
    if (tripStr != null && tripStr.isNotEmpty) {
      tripIds = <int>[];
      for (final part in tripStr.split(',')) {
        final v = int.tryParse(part.trim());
        if (v != null) tripIds.add(v);
      }
    }
    _timeRange = TimeRangeSelection(
        type: type,
        customStart: customStart,
        customEnd: customEnd,
        tripIds: tripIds);
  }

  Future<void> _loadTripEnded() async {
    final prefs = await SharedPreferences.getInstance();
    _tripEnded = prefs.getBool('trip_ended') ?? false;
  }

  Future<void> setTimeRange(TimeRangeSelection range) async {
    _timeRange = range;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('time_range_type', range.type.name);
    if (range.type == TimeRangeType.custom &&
        range.customStart != null &&
        range.customEnd != null) {
      await prefs.setInt(
          'time_range_custom_start', range.customStart!.millisecondsSinceEpoch);
      await prefs.setInt(
          'time_range_custom_end', range.customEnd!.millisecondsSinceEpoch);
    } else {
      await prefs.remove('time_range_custom_start');
      await prefs.remove('time_range_custom_end');
    }
    if (range.type == TimeRangeType.trip) {
      await prefs.setString(
          'time_range_trip_ids', (range.tripIds ?? []).join(','));
    } else {
      await prefs.remove('time_range_trip_ids');
    }
    notifyListeners();
  }

  Future<void> loadRecords() async {
    _records = await _db.getAllRecords();
    notifyListeners();
  }

  Future<void> loadLocations() async {
    _locations = await _db.getAllLocations();
    // 场地被删空/改名后，残留的场地筛选会恒空 → 归位为「全部场地」
    if (_locationFilter != null && !_locations.contains(_locationFilter)) {
      _locationFilter = null;
    }
    notifyListeners();
  }

  Future<int> addRecord(PokerRecord record) async {
    var r = record;
    // 行程已封顶：新记录自动开启新行程，并解除封顶
    if (_tripEnded) {
      final newTripId = await _db.maxTripId() + 1;
      r = record.copyWith(tripId: newTripId);
      _tripEnded = false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('trip_ended', false);
    }
    final id = await _db.insertRecord(r);
    await loadRecords();
    return id;
  }

  Future<void> updateRecord(PokerRecord record) async {
    await _db.updateRecord(record);
    await loadRecords();
  }

  Future<void> deleteRecord(int id) async {
    await _db.deleteRecord(id);
    await loadRecords();
  }

  /// 批量导入记录（一个事务，只通知一次）
  Future<void> addRecords(List<PokerRecord> records) async {
    await _db.insertRecords(records);
    // 导入可能带来自定义地点（换机场景）：补进地点表，
    // 否则新手机上这些地点不在下拉里，编辑/新增都选不到
    final names = <String>{for (final r in records) r.location};
    for (final name in names) {
      if (name.trim().isNotEmpty) await _db.addLocation(name);
    }
    await loadRecords();
    if (names.isNotEmpty) await loadLocations();
  }

  Future<void> addLocation(String name) async {
    await _db.addLocation(name);
    await loadLocations();
  }

  // ========== 行程分界 ==========

  /// 当前过滤范围内的行程段（降序，与列表一致）
  /// 行程分段（仅按时间范围；分界/拖拽等结构写操作一律用它，
  /// 避免场地筛选把同一趟行程的记录拆裂）
  List<RecordSegment> get segments => _buildSegments(_timeFilteredRecords);

  /// 列表展示用的分段（时间范围 + 场地筛选），只影响显示，不参与写操作
  /// 行程编号沿用全量行程的编号，避免筛选后「行程 N」编号漂移
  List<RecordSegment> get filteredSegments {
    final segs = _buildSegments(filteredRecords);
    if (_locationFilter == null) return segs;
    final noByTrip = <int, int>{};
    for (final s in allSegments) {
      if (s.tripId != null) noByTrip[s.tripId!] = s.tripNo;
    }
    for (final s in segs) {
      final id = s.tripId;
      if (id != null && noByTrip.containsKey(id)) {
        s.tripNo = noByTrip[id]!;
      }
    }
    return segs;
  }

  /// 全部记录的行程段（不受时间范围过滤影响，用于行程选择弹窗）
  List<RecordSegment> get allSegments => _buildSegments(_records);

  /// 按 tripId 连续分组构建行程段；行程编号按时间升序自动编号
  /// （未分组段 tripNo = 0，不占编号）
  List<RecordSegment> _buildSegments(List<PokerRecord> list) {
    final result = <RecordSegment>[];
    for (final r in list) {
      if (result.isEmpty || result.last.tripId != r.tripId) {
        result.add(RecordSegment(
          tripId: r.tripId,
          records: [r],
          netHKD: r.getAmountIn('HKD', _exchangeRate),
        ));
      } else {
        final seg = result.last;
        seg.records.add(r);
        seg.netHKD += r.getAmountIn('HKD', _exchangeRate);
      }
    }
    // 编号：段按最早记录时间升序，非未分组段依次编号
    final ordered = [...result]..sort((a, b) => a.start.compareTo(b.start));
    var no = 0;
    for (final seg in ordered) {
      if (seg.tripId != null) seg.tripNo = ++no;
    }
    return result;
  }

  /// 在 anchor 记录处切分（终止线）：加号位于 anchor 与其下一条之间，
  /// anchor 及以上保留在当前行程，更旧的记录（不含 anchor）封存为新行程
  Future<void> insertBreakAt(PokerRecord anchor) async {
    final segs = segments;
    final segIdx =
        segs.indexWhere((s) => s.records.any((r) => r.id == anchor.id));
    if (segIdx < 0) return;
    final seg = segs[segIdx];
    // 按列表下标切分（列表已按时间降序），避免同分钟记录用时间比较切错
    final pos = seg.records.indexWhere((r) => r.id == anchor.id);
    if (pos < 0) return;
    final ids =
        seg.records.sublist(pos + 1).map((r) => r.id).whereType<int>().toList();
    if (ids.isEmpty) return;
    final newTripId = await _db.maxTripId() + 1;
    await _db.assignTrip(ids, newTripId);
    await loadRecords();
  }

  /// 顶部终止线：把当前行程（未分组记录）封存为一趟行程，
  /// 并标记行程已结束 —— 之后新增的记录自动开启新行程
  /// 只封存当前筛选范围内的未分组记录（所见即所得）
  Future<void> markTripEnded() async {
    // 结构写操作只看时间范围，不受场地筛选影响（否则行程被按场地拆裂）
    final ungrouped = _timeFilteredRecords
        .where((r) => r.tripId == null)
        .map((r) => r.id)
        .whereType<int>()
        .toList();
    if (ungrouped.isNotEmpty) {
      final newTripId = await _db.maxTripId() + 1;
      await _db.assignTrip(ungrouped, newTripId);
      // 当前行程（trip_id=0）的开销一起封存进新行程
      await _db.reassignTripExpenses(0, newTripId);
    }
    _tripEnded = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('trip_ended', true);
    await loadRecords();
  }

  /// 取消封顶（删除顶部终止线）
  Future<void> clearTripEnded() async {
    _tripEnded = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('trip_ended', false);
    notifyListeners();
  }

  /// 移动分界线：lineAnchorId = 分界线下方的段（B）最新记录 id
  /// target = 拖拽落点记录；above = 落点在卡片上半（线移到 target 上方）
  /// 边界只能在相邻两段之间移动，越界落点忽略
  Future<void> moveBreak(
      int lineAnchorId, PokerRecord target, bool above) async {
    final segs = segments;
    final bIdx =
        segs.indexWhere((s) => s.records.any((r) => r.id == lineAnchorId));
    if (bIdx <= 0) return; // 无上方段
    final a = segs[bIdx - 1];
    final b = segs[bIdx];
    final tIdx =
        segs.indexWhere((s) => s.records.any((r) => r.id == target.id));
    if (tIdx != bIdx - 1 && tIdx != bIdx) return; // 只调相邻两段边界
    List<int> ids;
    if (tIdx == bIdx - 1) {
      // 落点在上方段 A：above → 线到 T 上方（[T..A尾] 归 B）；否则 → 线到 T 下方（T 之后更旧的归 B）
      final pos = a.records.indexWhere((r) => r.id == target.id);
      if (pos < 0) return;
      ids = a.records
          .sublist(above ? pos : pos + 1)
          .map((r) => r.id)
          .whereType<int>()
          .toList();
      if (ids.isNotEmpty) await _db.assignTrip(ids, b.tripId);
    } else {
      // 落点在下方段 B：above → 线到 T 上方（[B头..T 之前] 归 A）；否则 → [B头..T] 归 A
      final pos = b.records.indexWhere((r) => r.id == target.id);
      if (pos < 0) return;
      ids = b.records
          .sublist(0, above ? pos : pos + 1)
          .map((r) => r.id)
          .whereType<int>()
          .toList();
      if (ids.isNotEmpty) await _db.assignTrip(ids, a.tripId);
    }
    await loadRecords();
  }

  /// 删除分界线：下方段整体并入上方段（合并行程）
  Future<void> deleteBreak(int lineAnchorId) async {
    final segs = segments;
    final bIdx =
        segs.indexWhere((s) => s.records.any((r) => r.id == lineAnchorId));
    if (bIdx <= 0) return; // 最顶段/未分组上方无线，无可合并
    final a = segs[bIdx - 1];
    final b = segs[bIdx];
    final ids = b.records.map((r) => r.id).whereType<int>().toList();
    if (ids.isNotEmpty) await _db.assignTrip(ids, a.tripId);
    // 下方行程被并入上方：它的开销一起改挂（a.tripId 为 null 时归「当前行程」0）
    if (b.tripId != null) {
      await _db.reassignTripExpenses(b.tripId!, a.tripId ?? 0);
    }
    await loadRecords();
  }

  // ========== 统计计算 ==========

  /// 获取指定月份的记录，null表示全部
  List<PokerRecord> getFilteredRecords(int? year, int? month) {
    if (year == null || month == null) return _records;
    return _records.where((r) {
      return r.recordTime.year == year && r.recordTime.month == month;
    }).toList();
  }

  /// 设置场地筛选（null = 全部场地）
  void setLocationFilter(String? location) {
    if (_locationFilter == location) return;
    _locationFilter = location;
    notifyListeners();
  }

  /// 根据当前选中的时间范围过滤记录（未叠加场地筛选）
  List<PokerRecord> get _timeFilteredRecords {
    final now = DateTime.now();
    switch (_timeRange.type) {
      case TimeRangeType.all:
        return _records;
      case TimeRangeType.thisMonth:
        return _records
            .where((r) =>
                r.recordTime.year == now.year &&
                r.recordTime.month == now.month)
            .toList();
      case TimeRangeType.thisYear:
        return _records.where((r) => r.recordTime.year == now.year).toList();
      case TimeRangeType.last7Days:
        {
          final cutoff = now.subtract(const Duration(days: 7));
          return _records.where((r) => r.recordTime.isAfter(cutoff)).toList();
        }
      case TimeRangeType.last30Days:
        {
          final cutoff = now.subtract(const Duration(days: 30));
          return _records.where((r) => r.recordTime.isAfter(cutoff)).toList();
        }
      case TimeRangeType.custom:
        {
          if (_timeRange.customStart == null || _timeRange.customEnd == null) {
            return _records;
          }
          final start = _timeRange.customStart!;
          final end = _timeRange.customEnd!.add(const Duration(days: 1));
          return _records
              .where((r) =>
                  !r.recordTime.isBefore(start) && r.recordTime.isBefore(end))
              .toList();
        }
      case TimeRangeType.trip:
        {
          final ids = _timeRange.tripIds;
          if (ids == null || ids.isEmpty) return const [];
          return _records.where((r) {
            final t = r.tripId;
            if (t == null) return ids.contains(-1); // -1 = 未分组
            return ids.contains(t);
          }).toList();
        }
    }
  }

  /// 仅按时间范围过滤的记录（统计页用，不受场地筛选影响）
  List<PokerRecord> get timeFilteredRecords => _timeFilteredRecords;

  /// 当前生效的记录：时间范围 + 场地筛选
  List<PokerRecord> get filteredRecords {
    final base = _timeFilteredRecords;
    final loc = _locationFilter;
    if (loc == null) return base;
    return base.where((r) => r.location == loc).toList();
  }

  /// 总场次
  int totalSessions(List<PokerRecord> list) => list.length;

  /// 总对局时长
  double totalDuration(List<PokerRecord> list) {
    return list.fold(0, (sum, r) => sum + r.duration);
  }

  /// 盈利场次
  int profitSessions(List<PokerRecord> list) {
    return list.where((r) => r.isProfit).length;
  }

  /// 亏损场次
  int lossSessions(List<PokerRecord> list) {
    return list.where((r) => r.amount < 0).length;
  }

  /// 保本场次（盈亏 0）
  int breakevenSessions(List<PokerRecord> list) {
    return list.where((r) => r.amount == 0).length;
  }

  /// 累计净盈亏（港币）
  double totalNetProfitHKD(List<PokerRecord> list) {
    return list.fold(0, (sum, r) => sum + r.getAmountIn('HKD', _exchangeRate));
  }

  /// 累计净盈亏（人民币）
  double totalNetProfitCNY(List<PokerRecord> list) {
    return list.fold(0, (sum, r) => sum + r.displayCny(_exchangeRate));
  }

  /// 单场最大盈利（港币）
  double maxProfitHKD(List<PokerRecord> list) {
    if (list.isEmpty) return 0;
    final profits = list
        .where((r) => r.isProfit)
        .map((r) => r.getAmountIn('HKD', _exchangeRate));
    if (profits.isEmpty) return 0;
    return profits.reduce((a, b) => a > b ? a : b);
  }

  /// 单场最大亏损（港币，绝对值）
  double maxLossHKD(List<PokerRecord> list) {
    if (list.isEmpty) return 0;
    final losses = list
        .where((r) => r.amount < 0)
        .map((r) => r.getAmountIn('HKD', _exchangeRate).abs());
    if (losses.isEmpty) return 0;
    return losses.reduce((a, b) => a > b ? a : b);
  }

  /// 按场地分组统计盈亏（港币）
  Map<String, double> profitByLocation(List<PokerRecord> list) {
    final Map<String, double> result = {};
    for (final r in list) {
      result[r.location] =
          (result[r.location] ?? 0) + r.getAmountIn('HKD', _exchangeRate);
    }
    return result;
  }

  // ========== 统计切片（v2.6.4：按场地/级别/星期/月份聚合）==========

  /// 通用聚合：keyOf 决定分组维度
  List<SliceStat> _sliceStats(
      List<PokerRecord> list, String Function(PokerRecord) keyOf) {
    final acc = <String, _SliceAcc>{};
    for (final r in list) {
      final k = keyOf(r);
      final a = acc.putIfAbsent(k, () => _SliceAcc());
      final hkd = r.getAmountIn('HKD', _exchangeRate);
      a.sessions++;
      a.hours += r.duration;
      a.hkd += hkd;
      // BB/h 只统计盲注可解析且时长>0 的场次（混合盲注按各自大盲折算）
      final bb = bbValueOf(r.blindLevel);
      if (bb != null && r.duration > 0) {
        a.bbTotal += hkd / bb;
        a.bbHours += r.duration;
      }
    }
    return acc.entries
        .map((e) => SliceStat(
              label: e.key,
              sessions: e.value.sessions,
              hours: e.value.hours,
              hkd: e.value.hkd,
              bbTotal: e.value.bbTotal,
              bbHours: e.value.bbHours,
            ))
        .toList();
  }

  /// 按场地（按盈亏从高到低）
  List<SliceStat> statsByLocation(List<PokerRecord> list) {
    final stats = _sliceStats(list, (r) => r.location);
    stats.sort((a, b) => b.hkd.compareTo(a.hkd));
    return stats;
  }

  /// 按盲注级别（按场次从多到少，场次相同按 BB/h 降序）
  List<SliceStat> statsByBlind(List<PokerRecord> list) {
    final stats = _sliceStats(
        list, (r) => r.blindLevel.trim().isEmpty ? '-' : r.blindLevel.trim());
    stats.sort((a, b) {
      final c = b.sessions.compareTo(a.sessions);
      if (c != 0) return c;
      return b.bbPerHour.compareTo(a.bbPerHour);
    });
    return stats;
  }

  /// 按星期几（1=周一 … 7=周日，只返回有数据的行，顺序 周一到周日）
  List<SliceStat> statsByWeekday(List<PokerRecord> list) {
    const labels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final stats = _sliceStats(list, (r) => labels[r.recordTime.weekday - 1]);
    const order = {
      '周一': 1,
      '周二': 2,
      '周三': 3,
      '周四': 4,
      '周五': 5,
      '周六': 6,
      '周日': 7
    };
    stats.sort((a, b) => (order[a.label] ?? 9).compareTo(order[b.label] ?? 9));
    return stats;
  }

  /// 按月（yyyy-MM，时间升序；调用方自行累加“累计”）
  List<SliceStat> statsByMonth(List<PokerRecord> list) {
    final stats = _sliceStats(
        list,
        (r) =>
            '${r.recordTime.year}-${r.recordTime.month.toString().padLeft(2, '0')}');
    stats.sort((a, b) => a.label.compareTo(b.label));
    return stats;
  }

  /// 按情绪/状态五档（v10，按 moodLabels 顺序，未评排最后）
  List<SliceStat> statsByMood(List<PokerRecord> list) {
    final stats = _sliceStats(
        list,
        (r) => r.mood == null
            ? '未评'
            : PokerRecord.moodLabels[
                r.mood!.clamp(0, PokerRecord.moodLabels.length - 1)]);
    int rank(String label) {
      final i = PokerRecord.moodLabels.indexOf(label);
      return i >= 0 ? i : 99;
    }

    stats.sort((a, b) => rank(a.label).compareTo(rank(b.label)));
    return stats;
  }

  /// 按情绪事件标签（一场可带多标签 → 各自累计；按场次从多到少）
  List<SliceStat> statsByMoodTag(List<PokerRecord> list) {
    final acc = <String, _SliceAcc>{};
    for (final r in list) {
      final tags = r.moodTagList;
      if (tags.isEmpty) continue;
      final hkd = r.getAmountIn('HKD', _exchangeRate);
      final bb = bbValueOf(r.blindLevel);
      for (final tag in tags) {
        final a = acc.putIfAbsent(tag, () => _SliceAcc());
        a.sessions++;
        a.hours += r.duration;
        a.hkd += hkd;
        if (bb != null && r.duration > 0) {
          a.bbTotal += hkd / bb;
          a.bbHours += r.duration;
        }
      }
    }
    final stats = acc.entries
        .map((e) => SliceStat(
              label: e.key,
              sessions: e.value.sessions,
              hours: e.value.hours,
              hkd: e.value.hkd,
              bbTotal: e.value.bbTotal,
              bbHours: e.value.bbHours,
            ))
        .toList();
    stats.sort((a, b) => b.sessions.compareTo(a.sessions));
    return stats;
  }

  /// 获取所有可用的月份列表（倒序）
  List<DateTime> getAvailableMonths() {
    final Set<String> months = {};
    for (final r in _records) {
      months.add('${r.recordTime.year}-${r.recordTime.month}');
    }
    final sorted = months.toList()..sort((a, b) => b.compareTo(a));
    return sorted.map((s) {
      final parts = s.split('-');
      return DateTime(int.parse(parts[0]), int.parse(parts[1]));
    }).toList();
  }
}

/// 切片聚合累加器（可变）
class _SliceAcc {
  int sessions = 0;
  double hours = 0;
  double hkd = 0;
  double bbTotal = 0;
  double bbHours = 0;
}
