// v10 自检：牌谱 sheet 往返 + 情绪列往返 + 波动 μ 自动/手动双显示
// 跑法：cd E:/poker_tracker && D:/flutter/bin/dart run tool/verify_v10.dart
import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:poker_tracker/models/hand_history.dart';
import 'package:poker_tracker/models/poker_record.dart';
import 'package:poker_tracker/utils/excel_importer.dart';
import 'package:poker_tracker/utils/hand_engine.dart';
import 'package:poker_tracker/utils/volatility_calculator.dart';

int fails = 0;
void check(String name, bool ok, [String extra = '']) {
  if (!ok) fails++;
  print('${ok ? 'PASS' : 'FAIL'}  $name${extra.isEmpty ? '' : '  -> $extra'}');
}

List<int> buildXlsx() {
  final excel = Excel.createExcel();
  final s = excel['PokerRecords'];
  s.appendRow([
    '行程', '记账时间', '对局时长(小时)', '场次地点', '盲注级别', '原始币种', '原始金额',
    '港币金额', '人民币金额', '备注', '桌型', '牌谱备注', '状态评分', '状态标签',
  ].map((e) => TextCellValue(e)).toList());
  s.appendRow([
    TextCellValue('未分组'),
    TextCellValue('2026-12-30 22:10'),
    DoubleCellValue(3.0),
    TextCellValue('威尼斯人 (Venetian)'),
    TextCellValue('100/200'),
    TextCellValue('HKD'),
    DoubleCellValue(5000),
    DoubleCellValue(5000),
    DoubleCellValue(4300),
    TextCellValue('备注x'),
    TextCellValue('9人桌'),
    TextCellValue(''),
    TextCellValue('上头'),
    TextCellValue('追损,睡眠不足'),
  ]);

  final h = excel['手牌牌谱'];
  h.appendRow([
    '场次键', '记录时间', '时间戳', '位置', '人数', '盲注', '前注(BB)', 'STR(BB)',
    '有效筹码(BB)', '手牌', '每座位筹码JSON', '事件JSON', '结果(BB)', '赢家', '对手牌',
    '备注', '是否草稿',
  ].map((e) => TextCellValue(e)).toList());
  final playedAt = DateTime(2026, 12, 30, 22, 15);
  final key = PokerRecord.matchKeyOf(DateTime(2026, 12, 30, 22, 10), '威尼斯人 (Venetian)', 5000);
  final events = [
    HandEvent.foldAll(['UTG', 'UTG1']),
    HandEvent.action('HJ', 'raise', 3),
    HandEvent.action('BTN', 'call', 3),
    HandEvent.board(['As', 'Kd', '7c']),
    HandEvent.checkAll(['HJ', 'BTN']),
    HandEvent.result(resultBb: 52, winnerSeat: 'BTN', villainCards: ['Qh', 'Qs']),
  ];
  h.appendRow([
    TextCellValue(key),
    TextCellValue('2026-12-30 22:15'),
    IntCellValue(playedAt.millisecondsSinceEpoch),
    TextCellValue('BTN'),
    IntCellValue(8),
    TextCellValue('50/100'),
    DoubleCellValue(0),
    DoubleCellValue(0),
    DoubleCellValue(100),
    TextCellValue('AsKd'),
    TextCellValue(jsonEncode({'BTN': 100.0, 'HJ': 65.0})),
    TextCellValue(jsonEncode(events.map((e) => e.toJson()).toList())),
    DoubleCellValue(52),
    TextCellValue('BTN'),
    TextCellValue('QhQs'),
    TextCellValue('备注'),
    IntCellValue(0),
  ]);
  // 第二手：草稿、未挂场次
  h.appendRow([
    TextCellValue(''),
    TextCellValue('2026-12-31 01:00'),
    IntCellValue(DateTime(2026, 12, 31, 1).millisecondsSinceEpoch),
    TextCellValue('CO'),
    IntCellValue(8),
    TextCellValue('50/100'),
    DoubleCellValue(0),
    DoubleCellValue(0),
    DoubleCellValue(100),
    TextCellValue('7h7s'),
    TextCellValue(''),
    TextCellValue(jsonEncode([HandEvent.foldAll(['BTN'])])),
    DoubleCellValue(0),
    TextCellValue(''),
    TextCellValue(''),
    TextCellValue(''),
    IntCellValue(1),
  ]);
  return excel.save()!;
}

Future<void> main() async {
  final bytes = buildXlsx();

  final r1 = await ExcelImporter.importFromBytes(bytes, const []);
  check('账单 1 条', r1.newRecords.length == 1, '${r1.newRecords.length}');
  final rec = r1.newRecords.isEmpty ? null : r1.newRecords.first;
  check('状态评分还原 0..4', rec?.mood == 4, '${rec?.mood}');
  check('状态标签还原', rec?.moodTags == '追损,睡眠不足', '${rec?.moodTags}');
  check('牌谱 2 手', r1.newHands.length == 2, '${r1.newHands.length}');
  check('场次键导出', r1.newHandKeys.isNotEmpty && r1.newHandKeys.first.isNotEmpty,
      r1.newHandKeys.isEmpty ? '' : r1.newHandKeys.first);
  final h0 = r1.newHands.isEmpty ? null : r1.newHands.first;
  check('手牌还原', h0?.heroCards == 'AsKd', '${h0?.heroCards}');
  check('事件 6 条', h0?.events.length == 6, '${h0?.events.length}');
  check('事件类型保真', h0?.events.last.kind == 'result', '${h0?.events.last.kind}');
  check('结果 BB=52', h0?.resultBb == 52, '${h0?.resultBb}');
  check('每座位筹码', h0?.stacks['HJ'] == 65.0, '${h0?.stacks}');
  check('playedAt 用时间戳', h0?.playedAt.millisecondsSinceEpoch ==
      DateTime(2026, 12, 30, 22, 15).millisecondsSinceEpoch, '${h0?.playedAt}');
  check('草稿标记', r1.newHands.length == 2 && r1.newHands[1].isDraft == true, '');
  check('第二手无场次键', r1.newHandKeys.length == 2 && r1.newHandKeys[1] == '', '');

  // 重复导入：同一文件再来一次，新增应为 0、重复 2
  final withId = rec == null ? rec : rec.copyWith(id: 1);
  final r2 = await ExcelImporter.importFromBytes(
    bytes,
    [if (withId != null) withId],
    existingHands: const [],
  );
  check('重复账单跳过', r2.newRecords.isEmpty, '${r2.newRecords.length}');
  // 手牌重复：账单已存在但牌谱未挂 → 场次键命中已存在 record，但 existingHands 空 → 仍会新增
  check('首次牌谱仍可还原(无牌谱库)', r2.newHands.length == 2, '${r2.newHands.length}');

  // 已挂场次的牌谱再次导入 → 应全部跳过
  final linked = r1.newHands
      .map((h) => h.recordId == null && r1.newHandKeys[r1.newHands.indexOf(h)].isNotEmpty
          ? h.copyWith(recordId: 1)
          : h)
      .toList();
  final r3 = await ExcelImporter.importFromBytes(bytes, [if (withId != null) withId],
      existingHands: linked);
  check('已挂牌谱去重', r3.newHands.isEmpty && r3.handDuplicateCount == 2,
      'new=${r3.newHands.length} dup=${r3.handDuplicateCount}');

  // 波动 μ：手动模式 muAuto 仍 = 真实赢率
  final recs = [
    PokerRecord(
        recordTime: DateTime(2026, 12, 1),
        duration: 4,
        location: 'A',
        currency: 'HKD',
        amount: 8000,
        blindLevel: '100/200'),
    PokerRecord(
        recordTime: DateTime(2026, 12, 2),
        duration: 4,
        location: 'A',
        currency: 'HKD',
        amount: -2000,
        blindLevel: '100/200'),
  ];
  final vAuto = computeVolatility(
      records: recs, exchangeRate: 0.86, handsPerHour: 25);
  final vManual = computeVolatility(
      records: recs, exchangeRate: 0.86, handsPerHour: 25, manualMu: 30);
  check('自动 μ = muAuto', (vAuto.mu - vAuto.muAuto).abs() < 1e-9,
      'mu=${vAuto.mu} auto=${vAuto.muAuto}');
  check('手动 μ 用设定值', vManual.mu == 30, '${vManual.mu}');
  check('手动时 muAuto 仍是真实赢率',
      (vManual.muAuto - vAuto.muAuto).abs() < 1e-9,
      'auto=${vManual.muAuto} vs ${vAuto.muAuto}');

  print(fails == 0 ? '\nALL PASS' : '\n$fails FAILED');
}
