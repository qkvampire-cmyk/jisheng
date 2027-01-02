import 'dart:convert';
import 'dart:io';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/exchange_record.dart';
import '../models/hand_history.dart';
import '../models/poker_record.dart';
import '../models/travel_expense.dart';

class ExcelExporter {
  static Future<String> exportRecords(
    List<PokerRecord> records,
    double exchangeRate, {
    List<ExchangeRecord> exchangeRecords = const [],
    double? bankrollAnchorValue,
    DateTime? bankrollAnchorTime,
    List<TravelExpense> travelExpenses = const [],
    List<HandHistory> handHistories = const [],
  }) async {
    final excel = Excel.createExcel();
    final sheet = excel['PokerRecords'];

    // 行程编号映射（与账单页一致：非未分组段按最早记录时间升序编号）
    final tripNos = _buildTripNumbers(records);

    // 表头
    final headers = [
      '行程',
      '记账时间',
      '对局时长(小时)',
      '场次地点',
      '盲注级别',
      '原始币种',
      '原始金额',
      '港币金额',
      '人民币金额',
      '备注',
      '桌型',
      '牌谱备注',
      '状态评分',
      '状态标签',
    ];
    sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());

    // 数据行
    for (final r in records) {
      final hkd = r.getAmountIn('HKD', exchangeRate);
      final cny = r.displayCny(exchangeRate);
      final tripNo = r.tripId == null ? null : tripNos[r.tripId];
      sheet.appendRow([
        TextCellValue(tripNo != null ? '行程$tripNo' : '未分组'),
        TextCellValue(DateFormat('yyyy-MM-dd HH:mm').format(r.recordTime)),
        DoubleCellValue(r.duration),
        TextCellValue(r.location),
        TextCellValue(r.blindLevel),
        TextCellValue(r.currency),
        DoubleCellValue(r.amount),
        DoubleCellValue(double.parse(hkd.toStringAsFixed(2))),
        DoubleCellValue(double.parse(cny.toStringAsFixed(2))),
        TextCellValue(r.remark ?? ''),
        TextCellValue(r.tableType ?? ''),
        TextCellValue(r.handNotes ?? ''),
        TextCellValue(
            r.mood == null ? '' : PokerRecord.moodLabels[r.mood!.clamp(0, 4)]),
        TextCellValue(r.moodTags ?? ''),
      ]);
    }

    // 汇总行
    sheet.appendRow([]);
    sheet.appendRow([TextCellValue('汇总统计')]);
    final totalSessions = records.length;
    final totalHours = records.fold<double>(0, (s, r) => s + r.duration);
    final totalHKD = records.fold<double>(
        0, (s, r) => s + r.getAmountIn('HKD', exchangeRate));
    final totalCNY =
        records.fold<double>(0, (s, r) => s + r.displayCny(exchangeRate));

    sheet.appendRow([TextCellValue('总场次'), IntCellValue(totalSessions)]);
    sheet.appendRow([TextCellValue('总时长(小时)'), DoubleCellValue(totalHours)]);
    sheet.appendRow([
      TextCellValue('累计净盈亏(HKD)'),
      DoubleCellValue(double.parse(totalHKD.toStringAsFixed(2)))
    ]);
    sheet.appendRow([
      TextCellValue('累计净盈亏(CNY)'),
      DoubleCellValue(double.parse(totalCNY.toStringAsFixed(2)))
    ]);
    sheet.appendRow(
        [TextCellValue('汇率(1HKD=?CNY)'), DoubleCellValue(exchangeRate)]);

    // 港币兑换记录 sheet
    final exSheet = excel['兑换记录'];
    const exHeaders = ['操作时间', '方向', '港币金额', '人民币金额', '实际汇率', '手续费', '备注'];
    exSheet.appendRow(exHeaders.map((h) => TextCellValue(h)).toList());
    for (final r in exchangeRecords) {
      exSheet.appendRow([
        TextCellValue(DateFormat('yyyy-MM-dd HH:mm').format(r.createTime)),
        TextCellValue(r.direction.label),
        DoubleCellValue(r.hkdCash),
        DoubleCellValue(r.bankCny),
        DoubleCellValue(double.parse(r.actualRate.toStringAsFixed(4))),
        DoubleCellValue(r.fee),
        TextCellValue(r.remark ?? ''),
      ]);
    }

    // 资金 BR 基准 sheet（换机还原用）：键值对表，刻意不出现「港币/人民币/汇率」
    // 字样，避免被导入时误识别为兑换表
    final brSheet = excel['资金BR'];
    brSheet.appendRow([TextCellValue('项目'), TextCellValue('值')]);
    if (bankrollAnchorValue != null && bankrollAnchorTime != null) {
      brSheet.appendRow([
        // 币种写死在行名里（BR 只有港币口径）；只用缩写 HKD，避免被当成兑换表
        TextCellValue('基准金额 (HKD)'),
        DoubleCellValue(bankrollAnchorValue),
      ]);
      brSheet.appendRow([
        TextCellValue('基准时间'),
        TextCellValue(
            DateFormat('yyyy-MM-dd HH:mm').format(bankrollAnchorTime)),
      ]);
    }

    // 行程开销 sheet（v8）：独立模块（机票/高铁/酒店/餐饮…）
    // 行程列沿用账单表的编号规则：'行程N' / '未分组'（当前行程）/ ''（不关联）
    final expSheet = excel['行程开销'];
    expSheet.appendRow([
      TextCellValue('日期'),
      TextCellValue('类别'),
      TextCellValue('金额'),
      TextCellValue('币种'),
      TextCellValue('人民币金额'),
      TextCellValue('行程'),
      TextCellValue('备注'),
    ]);
    for (final e in travelExpenses) {
      String tripLabel = '';
      if (e.tripId == 0) {
        tripLabel = '未分组';
      } else if (e.tripId != null) {
        final no = tripNos[e.tripId];
        tripLabel = no != null ? '行程$no' : '';
      }
      final expCny = e.cnyValue(exchangeRate);
      expSheet.appendRow([
        TextCellValue(DateFormat('yyyy-MM-dd HH:mm').format(e.spentAt)),
        TextCellValue(e.category),
        DoubleCellValue(e.amount),
        TextCellValue(e.currency),
        DoubleCellValue(double.parse(expCny.toStringAsFixed(2))),
        TextCellValue(tripLabel),
        TextCellValue(e.remark ?? ''),
      ]);
    }

    // 手牌牌谱 sheet（v10）：结构化牌谱（events_json 可重放）不进主表，
    // 主表第 12 列只有「牌谱备注」文字版；本 sheet 负责换机后还原可编辑/可分享的牌谱
    final handSheet = excel['手牌牌谱'];
    handSheet.appendRow([
      TextCellValue('场次键'),
      TextCellValue('记录时间'),
      TextCellValue('时间戳'),
      TextCellValue('位置'),
      TextCellValue('人数'),
      TextCellValue('盲注'),
      TextCellValue('前注(BB)'),
      TextCellValue('STR(BB)'),
      TextCellValue('有效筹码(BB)'),
      TextCellValue('手牌'),
      TextCellValue('每座位筹码JSON'),
      TextCellValue('事件JSON'),
      TextCellValue('结果(BB)'),
      TextCellValue('赢家'),
      TextCellValue('对手牌'),
      TextCellValue('备注'),
      TextCellValue('是否草稿'),
    ]);
    final recordById = {
      for (final r in records)
        if (r.id != null) r.id!: r
    };
    for (final h in handHistories) {
      final rec = h.recordId == null ? null : recordById[h.recordId!];
      handSheet.appendRow([
        TextCellValue(rec?.matchKey ?? ''),
        TextCellValue(DateFormat('yyyy-MM-dd HH:mm').format(h.playedAt)),
        IntCellValue(h.playedAt.millisecondsSinceEpoch),
        TextCellValue(h.heroSeat),
        IntCellValue(h.tableSize),
        TextCellValue(h.blinds),
        DoubleCellValue(h.anteBb),
        DoubleCellValue(h.strBb),
        DoubleCellValue(h.effectiveBb),
        TextCellValue(h.heroCards),
        TextCellValue(h.stacks.isEmpty ? '' : jsonEncode(h.stacks)),
        TextCellValue(jsonEncode(h.events.map((e) => e.toJson()).toList())),
        DoubleCellValue(h.resultBb),
        TextCellValue(h.winnerSeat ?? ''),
        TextCellValue(h.villainCards ?? ''),
        TextCellValue(h.note ?? ''),
        IntCellValue(h.isDraft ? 1 : 0),
      ]);
    }

    // 删掉 createExcel() 自带的空默认表（Sheet1），否则导入时可能读到空表
    if (excel.sheets.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }

    // 保存到临时目录后调用系统分享
    final directory = await getTemporaryDirectory();
    final fileName =
        'poker_records_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.xlsx';
    final filePath = '${directory.path}/$fileName';

    final fileBytes = excel.save();
    final file = File(filePath);
    await file.writeAsBytes(fileBytes!);

    // 调用系统分享
    await Share.shareXFiles(
      [XFile(filePath)],
      text: '德州扑克记账数据导出',
    );

    return filePath;
  }

  /// 构建 tripId → 行程编号 映射（非未分组段按段内最早记录时间升序编号）
  static Map<int, int> _buildTripNumbers(List<PokerRecord> records) {
    final tripNos = <int, int>{};
    // 按 tripId 连续分组（records 为时间降序）
    final segs = <List<PokerRecord>>[];
    for (final r in records) {
      if (segs.isEmpty || segs.last.first.tripId != r.tripId) {
        segs.add([r]);
      } else {
        segs.last.add(r);
      }
    }
    final ordered = [...segs]
      ..sort((a, b) => a.last.recordTime.compareTo(b.last.recordTime));
    var no = 0;
    for (final s in ordered) {
      final tid = s.first.tripId;
      if (tid != null) tripNos[tid] = ++no;
    }
    return tripNos;
  }
}
