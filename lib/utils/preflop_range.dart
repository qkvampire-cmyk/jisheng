/// 翻前范围计算（纯 Dart，无 Flutter 依赖，可单测）。
///
/// 口径与网页版 `翻前范围计算器.html` 完全一致：
///  - 169 类手牌索引：`idx = hi * 13 + lo`，hi/lo 为 0..12（2..A）；
///    对子 = hi==lo；同花 = hi>lo（idx = hi*13+lo）；非同花 = hi<lo（idx = lo*13+hi）。
///  - 组合数：对子 6 / 同花 4 / 非同花 12，全 1326。
///  - 范围 vs 范围权益 = Σ wA·wB·V[i][j]·H2H[i][j] / Σ wA·wB·V[i][j]，
///    `V[i][j]` 是两类手牌之间**不撞牌的组合对数**（逐组合剔除共享一张牌的对）。
///  - 「对随机手牌权益」用同一套口径（单类 vs 全部类）算出，不是 naive 的按组合数加权。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'preflop_range_data.dart';

const String kRangeRanks = '23456789TJQKA';
const int kRangeClassCount = 169;
const int kRangeTotalCombos = 1326;

/// 第 idx 类手牌的可用组合数（对子 6 / 同花 4 / 非同花 12）。
int rangeClassCombos(int idx) {
  final h = idx ~/ 13, l = idx % 13;
  if (h == l) return 6;
  return h > l ? 4 : 12;
}

/// 第 idx 类手牌的显示名（AA / AKs / AKo）。
String rangeClassLabel(int idx) {
  final h = idx ~/ 13, l = idx % 13;
  if (h == l) return '${kRangeRanks[h]}${kRangeRanks[l]}';
  return h > l
      ? '${kRangeRanks[h]}${kRangeRanks[l]}s'
      : '${kRangeRanks[l]}${kRangeRanks[h]}o';
}

/// 由高牌/低牌（0..12）+ 是否同花得到索引。
int rangeClassIndexOf(int hiRank, int loRank, bool suited) {
  if (hiRank == loRank) return hiRank * 13 + hiRank;
  final a = hiRank > loRank ? hiRank : loRank;
  final b = hiRank > loRank ? loRank : hiRank;
  return suited ? a * 13 + b : b * 13 + a;
}

/// 范围 vs 范围权益结果。
class RangeEquityResult {
  /// A 对 B 的权益（0..1，已含平局半分）。
  final double eqA;

  /// 有效对手组合对数（已剔除撞牌）。
  final double pairs;

  /// 组合乘积（未剔除撞牌）。
  final double product;

  const RangeEquityResult({
    required this.eqA,
    required this.pairs,
    required this.product,
  });
}

/// 范围统计。
class RangeStats {
  final int hands;
  final double combos;
  double get pct => combos / kRangeTotalCombos * 100;
  const RangeStats({required this.hands, required this.combos});
}

/// 169 类手牌权益引擎（懒加载一次，之后复用）。
class PreflopRangeEngine {
  PreflopRangeEngine._();

  static final PreflopRangeEngine instance = PreflopRangeEngine._();

  static final PreflopRangeEngine _instance = instance;

  /// 供测试/页面取用（同 [instance]）。
  static PreflopRangeEngine get I => _instance;

  late final Uint16List _h2h = _decodeH2H();
  late final Uint16List _valid = _buildValidCounts();
  late final List<double> _eqVsRandom = _buildEqVsRandom();

  Uint16List _decodeH2H() {
    final bytes = base64Decode(kPreflopEq169Base64);
    final out = Uint16List(kRangeClassCount * kRangeClassCount);
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i < out.length; i++) {
      out[i] = data.getUint16(i * 2, Endian.little);
    }
    return out;
  }

  static List<List<int>> _combosOf(int idx) {
    final h = idx ~/ 13, l = idx % 13;
    final out = <List<int>>[];
    if (h == l) {
      for (var a = 0; a < 4; a++) {
        for (var b = a + 1; b < 4; b++) {
          out.add([h * 4 + a, h * 4 + b]);
        }
      }
    } else if (h > l) {
      for (var s = 0; s < 4; s++) {
        out.add([h * 4 + s, l * 4 + s]);
      }
    } else {
      for (var a = 0; a < 4; a++) {
        for (var b = 0; b < 4; b++) {
          if (a != b) out.add([l * 4 + a, h * 4 + b]);
        }
      }
    }
    return out;
  }

  Uint16List _buildValidCounts() {
    final all = List<List<List<int>>>.generate(kRangeClassCount, _combosOf);
    final out = Uint16List(kRangeClassCount * kRangeClassCount);
    for (var i = 0; i < kRangeClassCount; i++) {
      final ci = all[i];
      for (var j = 0; j < kRangeClassCount; j++) {
        final cj = all[j];
        var n = 0;
        for (final x in ci) {
          final c1 = x[0], c2 = x[1];
          for (final y in cj) {
            final d1 = y[0], d2 = y[1];
            if (c1 != d1 && c1 != d2 && c2 != d1 && c2 != d2) n++;
          }
        }
        out[i * kRangeClassCount + j] = n;
      }
    }
    return out;
  }

  List<double> _buildEqVsRandom() {
    final res = List<double>.filled(kRangeClassCount, 0);
    for (var i = 0; i < kRangeClassCount; i++) {
      var num = 0.0, den = 0.0;
      final row = i * kRangeClassCount;
      for (var j = 0; j < kRangeClassCount; j++) {
        final v = _valid[row + j];
        if (v == 0) continue;
        num += v * _h2h[row + j];
        den += v;
      }
      res[i] = den > 0 ? num / den / 10000 : 0;
    }
    return res;
  }

  /// 第 i 类手牌对全部类（随机手牌）的权益：0..1。
  List<double> get eqVsRandom => _eqVsRandom;

  /// 第 i 类对第 j 类的权益（0..1，已按有效组合对平均）。
  double classVsClass(int i, int j) => _h2h[i * kRangeClassCount + j] / 10000;

  /// 范围 vs 范围权益。权重用 0..1（0/0.25/0.5/0.75/1 或解析出来的值）。
  RangeEquityResult equityVsRange(List<double> a, List<double> b) {
    var num = 0.0, den = 0.0, product = 0.0;
    for (var i = 0; i < kRangeClassCount; i++) {
      final ai = a[i];
      if (ai <= 0) continue;
      final row = i * kRangeClassCount;
      final ci = rangeClassCombos(i);
      for (var j = 0; j < kRangeClassCount; j++) {
        final bj = b[j];
        if (bj <= 0) continue;
        product += ai * bj * ci * rangeClassCombos(j);
        final v = _valid[row + j];
        if (v == 0) continue;
        final w = ai * bj * v;
        num += w * _h2h[row + j];
        den += w;
      }
    }
    return RangeEquityResult(
      eqA: den > 0 ? num / den / 10000 : double.nan,
      pairs: den,
      product: product,
    );
  }

  /// 范围统计（权重 > 0.004 计为「有」）。
  RangeStats stats(List<double> w) {
    var hands = 0;
    var combos = 0.0;
    for (var i = 0; i < kRangeClassCount; i++) {
      if (w[i] > 0.004) hands++;
      combos += w[i] * rangeClassCombos(i);
    }
    return RangeStats(hands: hands, combos: combos);
  }
}

/// 解析范围文本（同一套写法：`22+`、`A2s+`、`KTs+`、`T9s+`、`AK`、`AA:50`，逗号分隔）。
List<double> parseRangeText(String text) {
  final out = List<double>.filled(kRangeClassCount, 0);
  final clean = text.replaceAll(RegExp(r'\s+'), '');
  for (final tok in clean.split(',')) {
    if (tok.isEmpty) continue;
    _parseToken(tok, 1.0, out);
  }
  return out;
}

void _parseToken(String tok, double val, List<double> out) {
  var weight = 1.0;
  var name = tok;
  final m = RegExp(r'^([^:]+)(?::(\d+))?$').firstMatch(tok);
  if (m != null) {
    name = m.group(1)!;
    final w = m.group(2);
    if (w != null) {
      final n = int.parse(w);
      weight = (n > 100 ? 100 : n) / 100;
    }
  }
  weight *= val;
  name = name.trim().toUpperCase();
  var plus = false;
  if (name.endsWith('+')) {
    plus = true;
    name = name.substring(0, name.length - 1);
  }
  _parseCore(name, plus, weight, out);
}

final RegExp _pairRe = RegExp(r'^[2-9TJQKA]{2}$');
final RegExp _suitedRe = RegExp(r'^[2-9TJQKA]{2}[SO]$');

void _parseCore(String name, bool plus, double weight, List<double> out) {
  if (_pairRe.hasMatch(name)) {
    if (name[0] == name[1]) {
      final r = kRangeRanks.indexOf(name[0]);
      _bump(out, r * 13 + r, weight);
      if (plus) {
        for (var x = r + 1; x < 13; x++) {
          _bump(out, x * 13 + x, weight);
        }
      }
    } else {
      // 不带 s/o 的 AK = AKs + AKo 都算
      _parseCore('${name}S', plus, weight, out);
      _parseCore('${name}O', plus, weight, out);
    }
    return;
  }
  if (_suitedRe.hasMatch(name)) {
    final suited = name[2] == 'S';
    final hiC = name[0], loC = name[1];
    _bump(out, _handIdx(hiC, loC, suited), weight);
    if (plus) {
      final hi = kRangeRanks.indexOf(hiC);
      final lo = kRangeRanks.indexOf(loC);
      void add(int a, int b) {
        _bump(out, _handIdx(kRangeRanks[a], kRangeRanks[b], suited), weight);
      }

      if (hi == 12) {
        for (var x = lo + 1; x < 12; x++) {
          add(hi, x);
        }
      } else if (hi - lo == 1) {
        var a = hi, b = lo;
        while (true) {
          a++;
          b++;
          if (a > 12) break;
          add(a, b);
        }
      } else {
        for (var x = lo + 1; x < hi; x++) {
          add(hi, x);
        }
      }
    }
  }
}

void _bump(List<double> out, int idx, double weight) {
  if (weight > out[idx]) out[idx] = weight;
}

int _handIdx(String hiC, String loC, bool suited) {
  final h = kRangeRanks.indexOf(hiC);
  final l = kRangeRanks.indexOf(loC);
  final a = h > l ? h : l;
  final b = h > l ? l : h;
  if (a == b) return a * 13 + a;
  return suited ? a * 13 + b : b * 13 + a;
}

/// 范围 → 文本（满权写 `AKs`，部分权重写 `AKs:75`）。
String rangeToText(List<double> w) {
  final parts = <String>[];
  for (var i = 0; i < kRangeClassCount; i++) {
    if (w[i] > 0.004) {
      final p = (w[i] * 100).round();
      parts.add(p >= 100 ? rangeClassLabel(i) : '${rangeClassLabel(i)}:$p');
    }
  }
  return parts.join(',');
}

/// 全部 169 类权重都是 1 的范围（「随机手牌」）。
List<double> allHandsRange() => List<double>.filled(kRangeClassCount, 1);
