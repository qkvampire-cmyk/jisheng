// 数值校验脚本（不进 APK）：dart run tool/verify_preflop_range.dart
// 对照 HTML 版（已用 eval7 40 万手 MC 验证过）的参考值。
import 'dart:convert';
import 'dart:io';

import 'package:poker_tracker/utils/preflop_range.dart';
import 'package:poker_tracker/utils/preflop_range_data.dart';

int _fail = 0;

void check(String name, num got, num want, {double tol = 0.005}) {
  final ok = (got - want).abs() <= tol;
  if (!ok) _fail++;
  stdout.writeln('${ok ? "OK  " : "FAIL"} $name: got $got want $want');
}

int idxOf(String label) {
  final t = label.trim();
  if (t.length == 2) {
    final r = kRangeRanks.indexOf(t[0]);
    return r * 13 + r;
  }
  final h = kRangeRanks.indexOf(t[0]);
  final l = kRangeRanks.indexOf(t[1]);
  return t[2] == 's'
      ? (h > l ? h * 13 + l : l * 13 + h)
      : (h > l ? l * 13 + h : h * 13 + l);
}

void main() {
  final e = PreflopRangeEngine.instance;

  // 1) 类对类（矩阵逐项）
  final pairs = {
    'AA|KK': [81.95, 36],
    'AA|AKs': [87.86, 12],
    'AA|AKo': [93.17, 36],
    'AA|22': [82.22, 36],
    'AKs|QQ': [46.05, 24],
    '72o|AA': [11.80, 72],
  };
  pairs.forEach((k, v) {
    final p = k.split('|');
    final res = e.equityVsRange(_single(p[0]), _single(p[1]));
    check('$k eq', res.eqA * 100, v[0], tol: 0.005);
    check('$k pairs', res.pairs, v[1], tol: 0.001);
  });

  // 2) 对随机手牌权益（真值来自 40 万手 MC：85.23/82.40/79.92/50.34/67.00/65.29/34.46）
  final vsRandom = {
    'AA': 85.2,
    'KK': 82.4,
    'QQ': 79.9,
    '22': 50.3,
    'AKs': 67.0,
    'AKo': 65.3,
    '72o': 34.6,
  };
  vsRandom.forEach((k, v) {
    check('$k vs random', e.eqVsRandom[idxOf(k)] * 100, v, tol: 0.05);
  });

  // 3) 解析（+ 语义 / 不带 s/o 算两种）
  final a = parseRangeText('22+,A2s+,KTs+,AJo+,KQo');
  final sa = e.stats(a);
  check('parse A hands', sa.hands, 32);
  check('parse A combos', sa.combos, 186);
  check('parse A pct', sa.pct, 14.03, tol: 0.05);
  final b = parseRangeText('TT+,AQ+');
  final sb = e.stats(b);
  check('parse B hands', sb.hands, 9);
  check('parse B combos', sb.combos, 62);

  // 4) 范围 vs 范围（HTML 版 38.12% / 有效 9710）
  final r = e.equityVsRange(a, b);
  check('A vs B eq', r.eqA * 100, 38.12, tol: 0.01);
  check('A vs B pairs', r.pairs, 9710, tol: 0.01);
  check('A vs B product', r.product, 11532, tol: 0.01);
  // 对称
  final r2 = e.equityVsRange(b, a);
  check('symmetry', (r.eqA + r2.eqA) * 100, 100, tol: 0.0001);

  // 5) 预设表
  check(
      'BTN combos',
      e.stats(kPreflopOpenRanges['BTN']!.map((v) => v / 100).toList()).combos,
      581,
      tol: 0.6);
  check(
      'BTN pct',
      e.stats(kPreflopOpenRanges['BTN']!.map((v) => v / 100).toList()).pct,
      43.79,
      tol: 0.02);
  check(
      'UTG pct',
      e.stats(kPreflopOpenRanges['UTG']!.map((v) => v / 100).toList()).pct,
      13.26,
      tol: 0.02);
  final btn = kPreflopOpenRanges['BTN']!.map((v) => v / 100).toList();
  check('BTN vs TT+,AQ+', e.equityVsRange(btn, b).eqA * 100, 31.14, tol: 0.05);

  // 6) 单类 vs 全范围 必须等于 eqVsRandom（同一口径自洽）
  var maxDiff = 0.0;
  for (var i = 0; i < kRangeClassCount; i++) {
    final single = List<double>.filled(kRangeClassCount, 0)..[i] = 1;
    final x = e.equityVsRange(single, allHandsRange()).eqA;
    final d = (x - e.eqVsRandom[i]).abs() * 100;
    if (d > maxDiff) maxDiff = d;
  }
  check('eqVsRandom self-consistency (max pp)', maxDiff, 0.0, tol: 0.001);

  // 7) 导出全部 169 个「对随机权益」，给 Python 侧逐项对照（本机开发目录存在时才写）
  if (Directory('E:/gto_validation').existsSync()) {
    final f = File('E:/gto_validation/dart_eq_vs_random.json');
    f.writeAsStringSync(jsonEncode(List<double>.generate(
        169, (i) => double.parse((e.eqVsRandom[i] * 100).toStringAsFixed(1)))));
  }

  stdout.writeln(_fail == 0 ? '\nALL PASS' : '\n$_fail FAILED');
  if (_fail != 0) exit(1);
}

List<double> _single(String label) {
  final out = List<double>.filled(kRangeClassCount, 0);
  out[idxOf(label)] = 1;
  return out;
}
