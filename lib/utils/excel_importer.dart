import 'dart:convert';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import '../models/exchange_record.dart';
import '../models/hand_history.dart';
import '../models/poker_record.dart';
import '../models/travel_expense.dart';
import '../utils/hand_engine.dart';

/// 导入结果汇总
class ImportResult {
  final List<PokerRecord> newRecords;
  final int duplicateCount;
  final int failedCount;
  final List<String> failedDetails;

  /// 导入的兑换记录（换机备份还原用）
  final List<ExchangeRecord> newExchangeRecords;
  final int exchangeDuplicateCount;
  final String? errorMessage;

  /// 兑换表处理情况（诊断用：找到哪张表/解析成功几条），弹窗里直接展示
  final String? exchangeInfo;

  /// 资金 BR 基准（换机还原用；老文件/未设置 BR 时为 null）
  final double? bankrollAnchorValue;
  final DateTime? bankrollAnchorTime;

  /// 行程开销（v8 换机还原）
  final List<TravelExpense> newExpenses;
  final int expenseDuplicateCount;
  final String? expenseInfo;

  /// 手牌牌谱（v10 结构化牌谱换机还原）
  final List<HandHistory> newHands;

  /// 与 newHands 一一对应的场次键；settings_page 在记录入库后据此解析 record_id
  final List<String> newHandKeys;
  final int handDuplicateCount;
  final String? handInfo;

  ImportResult({
    required this.newRecords,
    required this.duplicateCount,
    required this.failedCount,
    required this.failedDetails,
    this.newExchangeRecords = const [],
    this.exchangeDuplicateCount = 0,
    this.errorMessage,
    this.exchangeInfo,
    this.bankrollAnchorValue,
    this.bankrollAnchorTime,
    this.newExpenses = const [],
    this.expenseDuplicateCount = 0,
    this.expenseInfo,
    this.newHands = const [],
    this.newHandKeys = const [],
    this.handDuplicateCount = 0,
    this.handInfo,
  });
}

/// Excel 导入工具
class ExcelImporter {
  // 列名 → 匹配关键词（中英文混合，用户表格千变万化）
  static const Map<String, List<String>> _columnKeywords = {
    'time': ['时间', '日期', 'date', 'time'],
    'amount': ['金额', '盈亏', '筹码', 'result', 'amount', 'profit', 'win', 'loss'],
    'blind': ['盲注', '盲', 'blind', '级别', 'stake', 'level'],
    'currency': ['币种', '货币', 'currency', '币别'],
    'location': ['地点', '赌场', '场地', 'location', 'casino', 'place', 'venue'],
    'duration': ['时长', '小时', 'duration', 'hour', 'length', 'time'],
    'remark': ['备注', '说明', 'remark', 'note', 'comment', 'memo'],
    'trip': ['行程', 'trip'],
    'tableType': ['桌型', 'tabletype', 'table'],
    'handNotes': ['牌谱', 'handnote', 'hand'],
    'cnyAmount': ['人民币'],
    'mood': ['状态评分', 'mood', '状态'],
    'moodTags': ['状态标签', '标签', 'tag'],
  };

  static const List<String> _requiredColumns = ['time', 'amount', 'blind'];

  /// 从 Excel 字节流导入，返回结果
  static Future<ImportResult> importFromBytes(
    List<int> bytes,
    List<PokerRecord> existingRecords, {
    List<ExchangeRecord> existingExchangeRecords = const [],
    List<TravelExpense> existingExpenses = const [],
    List<HandHistory> existingHands = const [],
  }) async {
    try {
      final excel = Excel.decodeBytes(bytes);
      if (excel.sheets.isEmpty) {
        return _error('文件为空或无法读取');
      }

      // 选工作表：导出文件里除账单表外还有「兑换记录」表，且工作簿常带一张空的
      // 默认表（Excel.createExcel() 的 Sheet1）——若直接取第一张会读到空表，
      // 报「工作表为空」（2026-11 实测）。改为：按名字优先级 + 能识别表头 + 非空 来挑。
      Sheet? sheet;
      List<Data?>? headerRow;
      // 第一优先：能同时认出「时间/金额/盲注」三列的表（账单表）
      for (final entry in _orderedSheets(excel)) {
        final s = entry.value;
        if (s.rows.isEmpty) continue;
        final h = _findHeaderRow(s, _columnKeywords);
        if (h == null) continue;
        final cm = _matchColumns(h, _columnKeywords);
        if (!_requiredColumns.every(cm.containsKey)) continue;
        sheet = s;
        headerRow = h;
        break;
      }
      // 第二优先：任何能认出表头的非空表（让后面的「缺少必填列」提示更准确）
      if (sheet == null) {
        for (final entry in _orderedSheets(excel)) {
          final s = entry.value;
          if (s.rows.isEmpty) continue;
          final h = _findHeaderRow(s, _columnKeywords);
          if (h == null) continue;
          sheet = s;
          headerRow = h;
          break;
        }
      }
      if (sheet == null) {
        final anyNonEmpty = excel.sheets.values.any((s) => s.rows.isNotEmpty);
        final msg = anyNonEmpty
            ? '无法识别表头行。\n请确保表格第一行包含「时间」「金额」「盲注」等列名'
            : '工作表为空：这个文件里没有可读取的数据';
        return _error('$msg\n\n文件里的工作表：${_describeSheets(excel)}');
      }

      final columnMap = _matchColumns(headerRow!, _columnKeywords);

      // 检查必填列
      final missingRequired =
          _requiredColumns.where((c) => !columnMap.containsKey(c)).toList();
      if (missingRequired.isNotEmpty) {
        final names =
            missingRequired.map((c) => _columnKeywords[c]!.first).join('、');
        return _error('缺少必填列：$names\n请确保表格包含这些列（名称不要求完全一致）');
      }

      // 构建已有记录的去重 key 集合
      final existingKeys = existingRecords.map((r) => _dedupKey(r)).toSet();

      // 行程还原：现有最大行程 id 基础上递增分配
      // 同一「行程」标记的记录共用同一 trip_id，未分组/空 = null
      final maxTripId = [
        ...existingRecords.map((r) => r.tripId ?? 0),
        ...existingExpenses.map((e) => e.tripId ?? 0),
      ].fold<int>(0, (m, v) => v > m ? v : m);
      final tripIdByLabel = <String, int>{};
      var nextTripId = maxTripId + 1;

      final newRecords = <PokerRecord>[];
      int duplicateCount = 0;
      int failedCount = 0;
      final failedDetails = <String>[];

      // ===== 兑换记录 sheet 解析（换机备份还原）=====
      final exchangeRecords = <ExchangeRecord>[];
      int exchangeDupCount = 0;
      String? exchangeInfo;
      final exEntry = _findExchangeSheet(excel);
      if (exEntry == null) {
        exchangeInfo = '兑换表：文件里没找到\n现有工作表：${_describeSheets(excel)}';
      } else {
        final exSheet = exEntry.value;
        final exHeader = _findHeaderRow(exSheet, _exColumnKeywords);
        if (exHeader == null) {
          exchangeInfo =
              '兑换表「${exEntry.key}」：未识别到表头\n首行内容：${_firstRowText(exSheet)}';
        } else {
          final existingExKeys =
              existingExchangeRecords.map((r) => _exDedupKey(r)).toSet();
          final exColMap = _matchColumns(exHeader, _exColumnKeywords);
          final exHeaderIndex = exSheet.rows.indexOf(exHeader);
          var parsed = 0;
          for (int i = exHeaderIndex + 1; i < exSheet.rows.length; i++) {
            final row = exSheet.rows[i];
            if (row.every((c) =>
                c == null || (c.value?.toString().trim() ?? '').isEmpty)) {
              continue;
            }
            try {
              final er = _parseExchangeRow(row, exColMap);
              if (er == null) continue;
              final key = _exDedupKey(er);
              if (existingExKeys.contains(key)) {
                exchangeDupCount++;
                continue;
              }
              exchangeRecords.add(er);
              existingExKeys.add(key);
              parsed++;
            } catch (_) {
              // 单行解析失败跳过，不阻塞整体导入
            }
          }
          exchangeInfo = '兑换表「${exEntry.key}」：识别列 '
              '${exColMap.keys.join('/')}，成功 $parsed 条'
              '${exchangeDupCount > 0 ? '，重复跳过 $exchangeDupCount 条' : ''}';
        }
      }

      // ===== 资金 BR 基准 sheet 解析（换机还原；老文件没有这张表则忽略）=====
      double? brAnchorValue;
      DateTime? brAnchorTime;
      final brEntry = _findBankrollSheet(excel);
      if (brEntry != null) {
        for (final row in brEntry.value.rows) {
          final first =
              row.isNotEmpty ? (row[0]?.value?.toString().trim() ?? '') : '';
          if (first.isEmpty) continue;
          final second = row.length > 1 ? row[1] : null;
          if (first.contains('基准金额')) {
            brAnchorValue = _cellNum(second);
          } else if (first.contains('基准时间')) {
            brAnchorTime = _cellDateTime(second);
          }
        }
      }

      // 从表头下一行开始解析数据
      final headerIndex = sheet.rows.indexOf(headerRow);
      for (int i = headerIndex + 1; i < sheet.rows.length; i++) {
        final row = sheet.rows[i];
        // 跳过全空行
        if (row.every(
            (c) => c == null || (c.value?.toString().trim() ?? '').isEmpty)) {
          continue;
        }
        // 导出文件末尾带「汇总统计/总场次/累计净盈亏/汇率」区块，
        // 不是数据行——直接结束解析，否则会报一堆「解析失败」
        if (_isSummaryRow(row)) break;

        try {
          var record = _parseRow(row, columnMap);
          if (record == null) {
            failedCount++;
            failedDetails.add('第 ${i + 1} 行：关键字段为空（时间/金额/盲注）');
            continue;
          }

          // 行程还原：按「行程」列分组，同组记录分配同一 trip_id
          final tripLabel =
              (_getCellValue(row, columnMap, 'trip')?.toString().trim() ?? '');
          if (tripLabel.isNotEmpty && !tripLabel.contains('未分组')) {
            final tid =
                tripIdByLabel.putIfAbsent(tripLabel, () => nextTripId++);
            record = record.copyWith(tripId: tid);
          }

          final key = _dedupKey(record);
          if (existingKeys.contains(key)) {
            duplicateCount++;
            continue;
          }

          newRecords.add(record);
          existingKeys.add(key); // 同批次去重
        } catch (e) {
          failedCount++;
          failedDetails.add('第 ${i + 1} 行：$e');
        }
      }

      // ===== 行程开销 sheet 解析（v8；老文件没有这张表则忽略）=====
      // 放在账单表之后解析：行程标签 → trip_id 复用上面已建好的 tripIdByLabel 映射
      final expenses = <TravelExpense>[];
      int expenseDupCount = 0;
      String? expenseInfo;
      final expEntry = _findExpenseSheet(excel);
      if (expEntry != null) {
        final eSheet = expEntry.value;
        final eHeader = _findHeaderRow(eSheet, _expColumnKeywords);
        if (eHeader != null) {
          final eColMap = _matchColumns(eHeader, _expColumnKeywords);
          final keys = existingExpenses.map((e) => _expDedupKey(e)).toSet();
          final hIdx = eSheet.rows.indexOf(eHeader);
          var parsed = 0;
          for (int i = hIdx + 1; i < eSheet.rows.length; i++) {
            final row = eSheet.rows[i];
            if (row.every((c) =>
                c == null || (c.value?.toString().trim() ?? '').isEmpty)) {
              continue;
            }
            try {
              final date =
                  _parseDateTime(_getCellValue(row, eColMap, 'exp_date'));
              final amount =
                  _parseDouble(_getCellValue(row, eColMap, 'exp_amount'));
              if (date == null || amount == null) continue;
              final catRaw =
                  (_getCellValue(row, eColMap, 'exp_category')?.toString() ??
                          '')
                      .trim();
              final cat = TravelExpense.categories.contains(catRaw)
                  ? catRaw
                  : (catRaw.isEmpty ? '其他' : catRaw);
              final curRaw =
                  (_getCellValue(row, eColMap, 'exp_currency')?.toString() ??
                          '')
                      .trim()
                      .toUpperCase();
              final cur = curRaw == 'HKD' ? 'HKD' : 'CNY';
              final tripRaw =
                  (_getCellValue(row, eColMap, 'exp_trip')?.toString() ?? '')
                      .trim();
              int? tripId;
              if (tripRaw.isEmpty) {
                tripId = null; // 不关联
              } else if (tripRaw.contains('未分组')) {
                tripId = 0; // 当前行程
              } else {
                tripId = tripIdByLabel.putIfAbsent(tripRaw, () => nextTripId++);
              }
              final remarkRaw =
                  _getCellValue(row, eColMap, 'exp_remark')?.toString().trim();
              // 人民币快照（选填）：老文件没有该列则留 null，按当前汇率换算
              final expCnySnap =
                  _parseDouble(_getCellValue(row, eColMap, 'exp_cny'));
              final exp = TravelExpense(
                spentAt: date,
                category: cat,
                amount: amount,
                currency: cur,
                cnyAmount: expCnySnap,
                tripId: tripId,
                remark:
                    (remarkRaw == null || remarkRaw.isEmpty) ? null : remarkRaw,
              );
              final key = _expDedupKey(exp);
              if (keys.contains(key)) {
                expenseDupCount++;
                continue;
              }
              expenses.add(exp);
              keys.add(key);
              parsed++;
            } catch (_) {
              // 单行解析失败跳过
            }
          }
          expenseInfo = '开销表「${expEntry.key}」：成功 $parsed 条'
              '${expenseDupCount > 0 ? '，重复跳过 $expenseDupCount 条' : ''}';
        }
      }

      // ===== 手牌牌谱 sheet 解析（v10 结构化牌谱换机还原）=====
      final hands = <HandHistory>[];
      final handKeys = <String>[];
      int handDupCount = 0;
      String? handInfo;
      final handEntry = _findHandSheet(excel);
      if (handEntry != null) {
        final hs = handEntry.value;
        final hHeader = _findHeaderRow(hs, _handColumnKeywords);
        if (hHeader != null) {
          final hCol = _matchColumns(hHeader, _handColumnKeywords);
          // 表头行下标：按「场次键 / matchkey」单元格定位（rows 每次访问可能是新 List，
          // indexOf(headerRow) 会返回 -1，把表头当数据行解析）
          var hIdx = 0;
          for (var i = 0; i < hs.rows.length; i++) {
            final cells = hs.rows[i];
            final isHeader = cells.any((c) {
              final t = (c?.value?.toString() ?? '').trim().toLowerCase();
              return t == '场次键' || t == 'matchkey';
            });
            if (isHeader) {
              hIdx = i;
              break;
            }
          }
          // 已有牌谱去重键：场次键|playedAt(ms)|手牌
          final recKeyById = {
            for (final r in existingRecords)
              if (r.id != null) r.id!: r.matchKey
          };
          final existKeys = <String>{
            for (final h in existingHands)
              '${h.recordId == null ? '' : recKeyById[h.recordId!] ?? ''}'
                  '|${h.playedAt.millisecondsSinceEpoch}|${h.heroCards}'
          };
          var parsed = 0;
          // 未挂场次（recordId==null）的旧牌谱没有场次键，只能按时间+手牌兜底去重
          final existLooseKeys = <String>{
            for (final h in existingHands)
              if (h.recordId == null)
                '${h.playedAt.millisecondsSinceEpoch}|${h.heroCards}'
          };
          for (int i = hIdx + 1; i < hs.rows.length; i++) {
            final row = hs.rows[i];
            if (row.every((c) =>
                c == null || (c.value?.toString().trim() ?? '').isEmpty)) {
              continue;
            }
            try {
              final key =
                  (_getCellValue(row, hCol, 'h_key')?.toString() ?? '').trim();
              final msVal = _parseDouble(_getCellValue(row, hCol, 'h_ms'));
              final dtVal = _parseDateTime(_getCellValue(row, hCol, 'h_time'));
              final playedAt = msVal != null
                  ? DateTime.fromMillisecondsSinceEpoch(msVal.toInt())
                  : (dtVal ?? DateTime.now());
              final heroSeat =
                  (_getCellValue(row, hCol, 'h_seat')?.toString() ?? '').trim();
              final heroCards =
                  (_getCellValue(row, hCol, 'h_cards')?.toString() ?? '')
                      .trim();
              if (heroCards.isEmpty) continue;
              final events = <HandEvent>[];
              final eventsRaw =
                  (_getCellValue(row, hCol, 'h_events')?.toString() ?? '')
                      .trim();
              if (eventsRaw.isNotEmpty) {
                try {
                  final list = jsonDecode(eventsRaw);
                  if (list is List) {
                    for (final m in list.whereType<Map>()) {
                      events.add(
                          HandEvent.fromJson(Map<String, dynamic>.from(m)));
                    }
                  }
                } catch (_) {
                  // 事件损坏：保留手牌，事件留空
                }
              }
              final stacks = <String, double>{};
              final stRaw =
                  (_getCellValue(row, hCol, 'h_stacks')?.toString() ?? '')
                      .trim();
              if (stRaw.isNotEmpty) {
                try {
                  final d = jsonDecode(stRaw);
                  if (d is Map) {
                    d.forEach((k, v) {
                      final dd =
                          v is num ? v.toDouble() : double.tryParse('$v');
                      if (dd != null) stacks['$k'] = dd;
                    });
                  }
                } catch (_) {}
              }
              final hand = HandHistory(
                playedAt: playedAt,
                tableSize:
                    (_parseDouble(_getCellValue(row, hCol, 'h_size')) ?? 8)
                        .toInt(),
                blinds: ((_getCellValue(row, hCol, 'h_blinds')?.toString() ??
                            '50/100')
                        .trim()
                        .isEmpty)
                    ? '50/100'
                    : _getCellValue(row, hCol, 'h_blinds')!.toString().trim(),
                anteBb: _parseDouble(_getCellValue(row, hCol, 'h_ante')) ?? 0,
                strBb: _parseDouble(_getCellValue(row, hCol, 'h_str')) ?? 0,
                heroSeat: heroSeat.isEmpty ? 'BTN' : heroSeat,
                effectiveBb:
                    _parseDouble(_getCellValue(row, hCol, 'h_eff')) ?? 100,
                stacks: stacks,
                heroCards: heroCards,
                events: events,
                resultBb:
                    _parseDouble(_getCellValue(row, hCol, 'h_result')) ?? 0,
                winnerSeat: _emptyToNull(_getCellValue(row, hCol, 'h_winner')),
                villainCards:
                    _emptyToNull(_getCellValue(row, hCol, 'h_villain')),
                note: _emptyToNull(_getCellValue(row, hCol, 'h_note')),
                isDraft:
                    ((_parseDouble(_getCellValue(row, hCol, 'h_draft')) ?? 1)
                            .toInt() !=
                        0),
              );
              final dedup =
                  '$key|${playedAt.millisecondsSinceEpoch}|$heroCards';
              if (existKeys.contains(dedup) ||
                  existLooseKeys.contains(
                      '${playedAt.millisecondsSinceEpoch}|$heroCards')) {
                handDupCount++;
                continue;
              }
              existKeys.add(dedup);
              hands.add(hand);
              handKeys.add(key);
              parsed++;
            } catch (_) {
              // 单行解析失败跳过
            }
          }
          handInfo = '牌谱表「${handEntry.key}」：成功 $parsed 手'
              '${handDupCount > 0 ? '，重复跳过 $handDupCount 手' : ''}';
        }
      }

      return ImportResult(
        newRecords: newRecords,
        duplicateCount: duplicateCount,
        failedCount: failedCount,
        failedDetails: failedDetails,
        newExchangeRecords: exchangeRecords,
        exchangeDuplicateCount: exchangeDupCount,
        exchangeInfo: exchangeInfo,
        bankrollAnchorValue: brAnchorValue,
        bankrollAnchorTime: brAnchorTime,
        newExpenses: expenses,
        expenseDuplicateCount: expenseDupCount,
        expenseInfo: expenseInfo,
        newHands: hands,
        newHandKeys: handKeys,
        handDuplicateCount: handDupCount,
        handInfo: handInfo,
      );
    } catch (e) {
      return _error('文件解析失败：$e\n请确认文件是有效的 Excel 表格 (.xlsx) 格式');
    }
  }

  static ImportResult _error(String msg) {
    return ImportResult(
      newRecords: [],
      duplicateCount: 0,
      failedCount: 0,
      failedDetails: [],
      errorMessage: msg,
    );
  }

  /// 导出文件末尾的汇总区块标签
  static const List<String> _summaryLabels = [
    '汇总统计',
    '总场次',
    '总时长',
    '累计净盈亏',
    '汇率',
  ];

  /// 是否为「汇总统计」区块的行（只看第一个非空单元格）
  static bool _isSummaryRow(List<Data?> row) {
    for (final c in row) {
      final t = c?.value?.toString().trim() ?? '';
      if (t.isEmpty) continue;
      for (final label in _summaryLabels) {
        if (t.startsWith(label)) return true;
      }
      return false;
    }
    return false;
  }

  /// 扫描前 5 行，找关键词匹配最多的作为表头
  static List<Data?>? _findHeaderRow(
      Sheet sheet, Map<String, List<String>> keywords) {
    int bestScore = 0;
    List<Data?>? bestRow;
    final limit = sheet.rows.length > 5 ? 5 : sheet.rows.length;

    for (int i = 0; i < limit; i++) {
      final row = sheet.rows[i];
      int score = 0;
      for (final cell in row) {
        if (cell == null) continue;
        final text = cell.value?.toString().toLowerCase() ?? '';
        for (final kws in keywords.values) {
          if (kws.any((kw) => text.contains(kw.toLowerCase()))) {
            score++;
          }
        }
      }
      // 至少匹配 2 个关键词才算有效表头
      if (score > bestScore && score >= 2) {
        bestScore = score;
        bestRow = row;
      }
    }
    return bestRow;
  }

  /// 关键词贪心匹配列 → 列索引
  static Map<String, int> _matchColumns(
      List<Data?> headerRow, Map<String, List<String>> keywords) {
    final Map<String, int> assignment = {};
    final assignedCols = <int>{};

    for (final key in keywords.keys) {
      int bestCol = -1;
      int bestScore = 0;

      for (int col = 0; col < headerRow.length; col++) {
        if (assignedCols.contains(col)) continue;
        final cell = headerRow[col];
        if (cell == null) continue;
        final text = cell.value?.toString().toLowerCase() ?? '';

        int score = 0;
        for (final kw in keywords[key]!) {
          if (text.contains(kw.toLowerCase())) score++;
        }

        if (score > bestScore) {
          bestScore = score;
          bestCol = col;
        }
      }

      if (bestCol >= 0 && bestScore > 0) {
        assignment[key] = bestCol;
        assignedCols.add(bestCol);
      }
    }

    return assignment;
  }

  /// 解析单行数据，返回 PokerRecord 或 null（关键字段缺失）
  static PokerRecord? _parseRow(List<Data?> row, Map<String, int> colMap) {
    // 时间（必填）
    final time = _getCellValue(row, colMap, 'time');
    if (time == null) return null;
    final recordTime = _parseDateTime(time);
    if (recordTime == null) return null;

    // 金额（必填，支持正负号/文本盈亏表述）
    final amountVal = _getCellValue(row, colMap, 'amount');
    if (amountVal == null) return null;
    final amount = _parseAmount(amountVal);
    if (amount == null) return null;

    // 盲注（必填）
    final blindVal = _getCellValue(row, colMap, 'blind');
    if (blindVal == null) return null;
    final blind = blindVal.toString().trim();
    if (blind.isEmpty) return null;

    // 币种（选填，默认 HKD）
    String currency = 'HKD';
    final curVal = _getCellValue(row, colMap, 'currency');
    if (curVal != null) {
      final t = curVal.toString().trim().toUpperCase();
      if (t.contains('CNY') ||
          t.contains('CN') ||
          t.contains('人民币') ||
          t.contains('RMB')) {
        currency = 'CNY';
      }
    }

    // 地点（选填，默认威尼斯人）
    String location = '威尼斯人 (Venetian)';
    final locVal = _getCellValue(row, colMap, 'location');
    if (locVal != null) {
      final t = locVal.toString().trim();
      if (t.isNotEmpty) location = t;
    }

    // 时长（选填，默认 0）
    double duration = 0;
    final durVal = _getCellValue(row, colMap, 'duration');
    if (durVal != null) {
      duration = _parseDouble(durVal) ?? 0;
    }

    // 备注（选填）
    String? remark;
    final remVal = _getCellValue(row, colMap, 'remark');
    if (remVal != null) {
      final t = remVal.toString().trim();
      if (t.isNotEmpty) remark = t;
    }

    // 桌型（选填）
    String? tableType;
    final ttVal = _getCellValue(row, colMap, 'tableType');
    if (ttVal != null) {
      final t = ttVal.toString().trim();
      if (t.isNotEmpty) tableType = t;
    }

    // 牌谱备注（选填）
    String? handNotes;
    final hnVal = _getCellValue(row, colMap, 'handNotes');
    if (hnVal != null) {
      final t = hnVal.toString().trim();
      if (t.isNotEmpty) handNotes = t;
    }

    // 人民币金额快照（选填）：导出文件里的 CNY 数值，还原时保留当初汇率口径；
    // 缺列（老文件/外部表格）则留 null，展示时按当前汇率换算
    final cnySnapshot = _parseDouble(_getCellValue(row, colMap, 'cnyAmount'));

    // 状态评分（选填）：导出写的是五档中文标签，还原时映射回 0..4；
    // 也接受纯数字（老/手工表格）。认不出就留 null
    int? mood;
    final moodRaw =
        (_getCellValue(row, colMap, 'mood')?.toString() ?? '').trim();
    if (moodRaw.isNotEmpty) {
      final idx = PokerRecord.moodLabels.indexOf(moodRaw);
      if (idx >= 0) {
        mood = idx;
      } else {
        final n = int.tryParse(moodRaw);
        if (n != null && n >= 0 && n < PokerRecord.moodLabels.length) mood = n;
      }
    }
    String? moodTags;
    final tagsRaw =
        (_getCellValue(row, colMap, 'moodTags')?.toString() ?? '').trim();
    if (tagsRaw.isNotEmpty) moodTags = tagsRaw;

    return PokerRecord(
      recordTime: recordTime,
      duration: duration,
      location: location,
      currency: currency,
      amount: amount,
      cnyAmount: cnySnapshot,
      blindLevel: blind,
      remark: remark,
      tableType: tableType,
      handNotes: handNotes,
      mood: mood,
      moodTags: moodTags,
    );
  }

  /// 安全获取单元格值
  static dynamic _getCellValue(
      List<Data?> row, Map<String, int> colMap, String key) {
    final col = colMap[key];
    if (col == null || col >= row.length) return null;
    final cell = row[col];
    if (cell == null) return null;
    return cell.value;
  }

  /// 解析日期，支持 Excel 序列号 / 多种文本格式
  static DateTime? _parseDateTime(dynamic value) {
    if (value == null) return null;

    // Excel DateTimeCellValue
    if (value is DateTime) return value;

    final text = value.toString().trim();
    if (text.isEmpty) return null;

    // 尝试常见格式
    const formats = [
      'yyyy-MM-dd HH:mm',
      'yyyy/MM/dd HH:mm',
      'yyyy-MM-ddTHH:mm',
      'yyyy/MM/ddTHH:mm',
      'yyyy-M-d HH:mm',
      'yyyy/M/d HH:mm',
      'MM/dd/yyyy HH:mm',
      'yyyy-MM-dd',
      'yyyy/MM/dd',
    ];

    for (final fmt in formats) {
      try {
        return DateFormat(fmt).parseStrict(text);
      } catch (_) {}
    }

    // 兜底：宽松解析
    try {
      return DateFormat('yyyy-MM-dd HH:mm').parse(text);
    } catch (_) {
      return null;
    }
  }

  /// 解析金额，支持正负数、文本表述（赢/输/盈利/亏损）
  static double? _parseAmount(dynamic value) {
    if (value == null) return null;

    // 数字类型直接返回
    if (value is double) return value;
    if (value is int) return value.toDouble();

    final text = value.toString().trim();
    if (text.isEmpty) return null;

    // 去掉千位分隔符
    final clean = text.replaceAll(',', '').replaceAll('，', '').trim();

    // 尝试直接解析
    final direct = double.tryParse(clean);
    if (direct != null) return direct;

    // 含正负号的文本（"+1000" / " -500"）
    if (clean.startsWith('+') || clean.startsWith('-')) {
      final num = double.tryParse(clean.replaceAll(RegExp(r'[^\d.\-+]'), ''));
      if (num != null) return num;
    }

    // 文本表述：赢了/盈利 +1000、输了/亏损 -500
    final lower = clean.toLowerCase();
    final isLoss =
        ['输', '亏损', '亏', 'lose', 'loss'].any((w) => lower.contains(w));
    final isWin =
        ['赢', '盈利', '赚', 'win', 'profit'].any((w) => lower.contains(w));

    // 提取数字
    final numMatch = RegExp(r'[\d.]+').firstMatch(clean);
    if (numMatch == null) return null;
    final num = double.tryParse(numMatch.group(0)!);
    if (num == null) return null;

    if (isLoss) return -num.abs();
    if (isWin) return num.abs();
    // 纯数字未知状态，默认正数（盈利）
    return num.abs();
  }

  /// 解析 double
  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    final clean =
        value.toString().trim().replaceAll(',', '').replaceAll('，', '');
    return double.tryParse(clean);
  }

  /// 去重 key：时间(到分钟) + 地点 + 金额 + 盲注
  static String _dedupKey(PokerRecord r) {
    final t = r.recordTime;
    final timeStr =
        '${t.year}-${_pad(t.month)}-${_pad(t.day)} ${_pad(t.hour)}:${_pad(t.minute)}';
    return '$timeStr|${r.location}|${r.amount}|${r.blindLevel}';
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');

  // ========== 兑换记录 sheet 解析 ==========

  static const Map<String, List<String>> _exColumnKeywords = {
    'ex_time': ['操作时间', '时间', '日期', 'date', 'time'],
    'ex_direction': ['方向', 'direction'],
    'ex_hkd': ['港币', 'hkd', '取出', '取现', '金额'],
    'ex_cny': ['人民币', '到账', 'cny', 'rmb'],
    'ex_rate': ['汇率', 'rate'],
    'ex_fee': ['手续费', 'fee'],
    'ex_remark': ['备注', 'remark', 'note', 'comment', 'memo'],
  };

  /// 出错时把文件里的 sheet 名 + 行数带到提示里，方便用户截图定位
  static String _describeSheets(Excel excel) {
    return excel.sheets.entries
        .map((e) => '「${e.key}」${e.value.rows.length}行')
        .join('、');
  }

  // ========== 手牌牌谱 sheet（v10 结构化牌谱还原）==========

  static const Map<String, List<String>> _handColumnKeywords = {
    'h_key': ['场次键', 'matchkey'],
    'h_ms': ['时间戳', 'ms', 'millis'],
    'h_time': ['记录时间', '时间', 'date', 'time'],
    'h_seat': ['位置', 'seat', 'position'],
    'h_size': ['人数', 'size'],
    'h_blinds': ['盲注', 'blinds'],
    'h_ante': ['前注', 'ante'],
    'h_str': ['str'],
    'h_eff': ['有效筹码', 'eff'],
    'h_cards': ['手牌', 'cards'],
    'h_stacks': ['筹码json', 'stacks'],
    'h_events': ['事件', 'events'],
    'h_result': ['结果', 'result'],
    'h_winner': ['赢家', 'winner'],
    'h_villain': ['对手牌', 'villain'],
    'h_note': ['备注', 'note', 'remark'],
    'h_draft': ['草稿', 'draft'],
  };

  static MapEntry<String, Sheet>? _findHandSheet(Excel excel) {
    for (final e in excel.sheets.entries) {
      final n = e.key.toLowerCase();
      if (n.contains('手牌') || n.contains('hand')) return e;
    }
    return null;
  }

  static String? _emptyToNull(dynamic v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  /// sheet 排序：账单类表优先，兑换表最后（导出文件里兑换表也含「时间」等列，
  /// 若排在前面会被误当成账单表）
  static List<MapEntry<String, Sheet>> _orderedSheets(Excel excel) {
    final entries = excel.sheets.entries.toList();
    int rank(String name) {
      final n = name.toLowerCase();
      if (n.contains('兑换') || n.contains('exchange')) return 2;
      if (n.contains('poker') ||
          n.contains('record') ||
          n.contains('bill') ||
          name.contains('账单') ||
          name.contains('明细')) {
        return 0;
      }
      return 1;
    }

    entries.sort((a, b) => rank(a.key).compareTo(rank(b.key)));
    return entries;
  }

  /// 查找兑换记录 sheet：先按名字（含「兑换」/exchange），
  /// 再按表头内容兜底（同时出现「港币」和「人民币/汇率」的表）
  static MapEntry<String, Sheet>? _findExchangeSheet(Excel excel) {
    for (final entry in excel.sheets.entries) {
      final name = entry.key.toLowerCase();
      if (name.contains('兑换') || name.contains('exchange')) {
        return entry;
      }
    }
    for (final entry in excel.sheets.entries) {
      final rows = entry.value.rows;
      final limit = rows.length > 5 ? 5 : rows.length;
      for (int i = 0; i < limit; i++) {
        final text = rows[i]
            .map((c) => c?.value?.toString().toLowerCase() ?? '')
            .join('|');
        if (text.contains('港币') &&
            (text.contains('人民币') || text.contains('汇率'))) {
          return entry;
        }
      }
    }
    return null;
  }

  // ========== 行程开销 sheet 解析（v8）==========

  static const Map<String, List<String>> _expColumnKeywords = {
    'exp_date': ['日期', 'date'],
    'exp_category': ['类别', '分类', 'category', 'type'],
    'exp_amount': ['金额', 'amount', 'cost'],
    'exp_currency': ['币种', 'currency'],
    'exp_trip': ['行程', 'trip'],
    'exp_remark': ['备注', 'remark', 'note', 'memo'],
    // 必须放最后：'人民币金额' 也含「金额」，先匹配会被 exp_amount 抢走
    'exp_cny': ['人民币', 'cny'],
  };

  /// 查找行程开销 sheet（名字含「开销」/「expense」）
  static MapEntry<String, Sheet>? _findExpenseSheet(Excel excel) {
    for (final entry in excel.sheets.entries) {
      final name = entry.key.trim().toLowerCase();
      if (name.contains('开销') || name.contains('expense')) {
        return entry;
      }
    }
    return null;
  }

  /// 开销去重 key：日期(到分钟) + 类别 + 金额 + 币种 + 行程 + 备注
  static String _expDedupKey(TravelExpense e) {
    final t = e.spentAt;
    final timeStr =
        '${t.year}-${_pad(t.month)}-${_pad(t.day)} ${_pad(t.hour)}:${_pad(t.minute)}';
    return '$timeStr|${e.category}|${e.amount}|${e.currency}|${e.tripId}|${e.remark ?? ''}';
  }

  /// 查找资金 BR 基准 sheet（按名字含「资金」/「bankroll」/「br」）
  static MapEntry<String, Sheet>? _findBankrollSheet(Excel excel) {
    for (final entry in excel.sheets.entries) {
      final name = entry.key.trim().toLowerCase();
      if (name.contains('资金') || name.contains('bankroll') || name == 'br') {
        return entry;
      }
    }
    return null;
  }

  /// 读取单元格数值（兼容不同版本 excel 包的 CellValue 包装 / 裸值）
  static double? _cellNum(Data? cell) {
    final v = cell?.value;
    if (v == null) return null;
    try {
      // excel 4.x: Data.value 是 sealed CellValue 包装类，裸值在 .value 里
      final inner = (v as dynamic).value;
      if (inner is num) return inner.toDouble();
      if (inner is String) {
        return double.tryParse(
            inner.trim().replaceAll(',', '').replaceAll('，', ''));
      }
    } catch (_) {}
    return _parseDouble(v.toString());
  }

  /// 读取单元格日期（兼容 CellValue 包装 / 裸值）
  static DateTime? _cellDateTime(Data? cell) {
    final v = cell?.value;
    if (v == null) return null;
    try {
      final inner = (v as dynamic).value;
      if (inner is DateTime) return inner;
      if (inner is String) return _parseDateTime(inner);
    } catch (_) {}
    return _parseDateTime(v.toString());
  }

  /// 工作表首行内容（诊断用）
  static String _firstRowText(Sheet sheet) {
    if (sheet.rows.isEmpty) return '（空表）';
    return sheet.rows.first
        .map((c) => c?.value?.toString().trim() ?? '')
        .where((s) => s.isNotEmpty)
        .join(' | ');
  }

  /// 解析兑换单行；时间/港币金额缺失返回 null
  static ExchangeRecord? _parseExchangeRow(
      List<Data?> row, Map<String, int> colMap) {
    final timeVal = _getCellValue(row, colMap, 'ex_time');
    final createTime = _parseDateTime(timeVal);
    if (createTime == null) return null;

    final hkdVal = _getCellValue(row, colMap, 'ex_hkd');
    final hkdCash = _parseDouble(hkdVal);
    if (hkdCash == null) return null;

    final bankCny = _parseDouble(_getCellValue(row, colMap, 'ex_cny')) ?? 0;
    final rateVal = _parseDouble(_getCellValue(row, colMap, 'ex_rate'));
    final feeVal = _parseDouble(_getCellValue(row, colMap, 'ex_fee')) ?? 0;
    final remarkVal = _getCellValue(row, colMap, 'ex_remark');
    final remark = remarkVal?.toString().trim().isEmpty == true
        ? null
        : remarkVal?.toString().trim();
    // 老备份文件没有「方向」列 → 默认港币→人民币（老记录全是这个方向）
    final direction =
        parseExchangeDirection(_getCellValue(row, colMap, 'ex_direction'));

    if (rateVal != null && rateVal > 0) {
      return ExchangeRecord(
        direction: direction,
        createTime: createTime,
        hkdCash: hkdCash,
        bankCny: bankCny,
        actualRate: rateVal,
        fee: feeVal,
        remark: remark,
      );
    }
    return ExchangeRecord.fromAmounts(
      direction: direction,
      createTime: createTime,
      hkdCash: hkdCash,
      bankCny: bankCny,
      fee: feeVal,
      remark: remark,
    );
  }

  /// 兑换去重 key：时间(到分钟) + 方向 + 港币金额 + 人民币金额 + 汇率
  static String _exDedupKey(ExchangeRecord r) {
    final t = r.createTime;
    final timeStr =
        '${t.year}-${_pad(t.month)}-${_pad(t.day)} ${_pad(t.hour)}:${_pad(t.minute)}';
    return '$timeStr|${r.direction.id}|${r.hkdCash}|${r.bankCny}|${r.actualRate}';
  }
}
