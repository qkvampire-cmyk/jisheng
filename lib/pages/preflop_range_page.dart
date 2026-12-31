import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/i18n.dart';

import '../theme/app_colors.dart';
import '../utils/preflop_range.dart';
import '../utils/preflop_range_data.dart';
import '../widgets/app_appbar.dart';

/// 翻前范围计算器
///
/// 13×13 手牌矩阵 + 画笔权重（0/25/50/75/100）+ 位置开池预设 + 范围 A/B 权益对比。
/// 计算口径与数据见 `utils/preflop_range.dart`（数值由 `tool/verify_preflop_range.dart` 校验）。
class PreflopRangePage extends StatefulWidget {
  const PreflopRangePage({super.key});

  @override
  State<PreflopRangePage> createState() => _PreflopRangePageState();
}

class _PreflopRangePageState extends State<PreflopRangePage> {
  final _engine = PreflopRangeEngine.instance;

  final List<double> _w = List<double>.filled(kRangeClassCount, 0);
  final List<double> _slotA = List<double>.filled(kRangeClassCount, 0);
  final List<double> _slotB = List<double>.filled(kRangeClassCount, 0);
  final TextEditingController _ctrlA = TextEditingController();
  final TextEditingController _ctrlB = TextEditingController();

  double _brush = 1.0;
  double? _customBrush;
  bool _advancedOpen = false;
  String? _preset = 'BTN';
  List<int> _order = const [];
  String _cellInfo = tr('点格子涂权重（画笔 100 = 满格）');
  int? _lastPaint;

  static const _brushValues = [0, 25, 50, 75, 100];
  static const _quickValues = [10, 15, 20, 25, 30, 50, 100];

  @override
  void initState() {
    super.initState();
    _order = _buildOrder();
    _loadPreset('BTN');
  }

  @override
  void dispose() {
    _ctrlA.dispose();
    _ctrlB.dispose();
    super.dispose();
  }

  // ---------- 计算 ----------

  List<int> _buildOrder() {
    final eq = _engine.eqVsRandom;
    // 排序口径：对随机手牌权益（0.1pp 颗粒，跟界面显示一致）从高到低；
    // 同值按类索引升序（Dart 的 sort 不稳定，必须显式 tie-break，否则跟网页版选出的边界手牌不同）。
    final key = [for (final v in eq) (v * 1000).round()];
    final idx = List<int>.generate(kRangeClassCount, (i) => i);
    idx.sort((a, b) {
      final d = key[b].compareTo(key[a]);
      return d != 0 ? d : a.compareTo(b);
    });
    return idx;
  }

  double _combosOf(List<double> x) {
    var c = 0.0;
    for (var i = 0; i < kRangeClassCount; i++) {
      c += x[i] * rangeClassCombos(i);
    }
    return c;
  }

  double _presetPct(String seat) {
    final src = kPreflopOpenRanges[seat]!;
    var c = 0.0;
    for (var i = 0; i < kRangeClassCount; i++) {
      c += src[i] / 100 * rangeClassCombos(i);
    }
    return c / kRangeTotalCombos * 100;
  }

  void _loadPreset(String seat) {
    final src = kPreflopOpenRanges[seat]!;
    for (var i = 0; i < kRangeClassCount; i++) {
      _w[i] = src[i] / 100;
    }
    _preset = seat;
    if (mounted) setState(() {});
  }

  /// 滑块：按当前排序从高到低填 top X%（边界手牌给小数权重凑精确 %）。
  void _setFromSlider(double pct) {
    final target = kRangeTotalCombos * pct / 100;
    _w.fillRange(0, kRangeClassCount, 0);
    var used = 0.0;
    for (final k in _order) {
      final c = rangeClassCombos(k).toDouble();
      if (used + c <= target + 1e-9) {
        _w[k] = 1;
        used += c;
      } else {
        final rest = target - used;
        // 边界手牌权重取到 0.1pp（跟网页版同口径，避免浮点误差造成 57%/58% 分歧）
        if (rest > 0.0001) _w[k] = (rest / c * 1000).roundToDouble() / 1000;
        break;
      }
    }
    _preset = null;
    setState(() {});
  }

  static String _weightText(double v) {
    if (v <= 0) return '0%';
    final p = v * 100;
    return p < 0.5 ? '<1%' : '${p.round()}%';
  }

  String _cellInfoOf(int idx) {
    final eq = (_engine.eqVsRandom[idx] * 100).toStringAsFixed(1);
    return tr('{c}：权重 {w} · ', {
          'c': rangeClassLabel(idx),
          'w': _weightText(_w[idx]),
        }) +
        tr('对随机权益 {e}% · {n} 组合', {
          'e': eq,
          'n': rangeClassCombos(idx),
        });
  }

  void _paintCell(int idx) {
    _w[idx] = _brush;
    _preset = null;
    _cellInfo = _cellInfoOf(idx);
    setState(() {});
  }

  void _paintAt(Offset p, double cell) {
    final j = (p.dx / cell).floor().clamp(0, 12);
    final i = (p.dy / cell).floor().clamp(0, 12);
    final idx = (12 - i) * 13 + (12 - j);
    if (_lastPaint == idx) return;
    _lastPaint = idx;
    _paintCell(idx);
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    final combos = _combosOf(_w);
    final pct = combos / kRangeTotalCombos * 100;
    return Scaffold(
      appBar: AppAppBar(title: tr('翻前范围计算器')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 30),
        children: [
          _heroCard(combos, pct),
          const SizedBox(height: 10),
          _sliderCard(pct),
          const SizedBox(height: 10),
          _presetCard(),
          const SizedBox(height: 10),
          _gridCard(),
          const SizedBox(height: 10),
          _slotCard('A'),
          const SizedBox(height: 10),
          _slotCard('B'),
          const SizedBox(height: 10),
          _resultCard(),
          const SizedBox(height: 10),
          _helpCard(),
        ],
      ),
    );
  }

  Widget _heroCard(double combos, double pct) {
    var hands = 0;
    for (final v in _w) {
      if (v > 0) hands++;
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('当前范围'),
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  tr('{h} 手牌 · {c} 组合 / {tot}', {
                    'h': hands,
                    'c': combos.round(),
                    'tot': kRangeTotalCombos,
                  }),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    fontFeatures: AppColors.tabular,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '${pct.toStringAsFixed(1)}%',
            style: const TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: AppColors.mint,
              fontFeatures: AppColors.tabular,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sliderCard(double pct) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Slider(
                    value: pct.clamp(0, 100).toDouble(),
                    max: 100,
                    activeColor: AppColors.seed,
                    onChanged: _setFromSlider,
                  ),
                ),
                SizedBox(
                  width: 50,
                  child: Text(
                    '${pct.toStringAsFixed(1)}%',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.mint,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppColors.tabular,
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in _quickValues)
                    _chip('$t%', () => _setFromSlider(t.toDouble())),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: EdgeInsets.only(left: 4),
              child: Row(
                children: [
                  Text(
                    tr('顺序'),
                    style:
                        TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('手牌强度（对随机手牌权益）从高到低'),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _presetCard() {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('位置开池表 · 8人台 5% 抽水（GTOW 锚点 + 抽水校正）'),
              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final seat in kPreflopRangeSeats)
                  _chip(
                    '$seat ${_presetPct(seat).toStringAsFixed(1)}%',
                    () => _loadPreset(seat),
                    on: _preset == seat,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _gridCard() {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final cell = constraints.maxWidth / 13;
                return _grid(cell);
              },
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                _cellInfo,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                  fontFeatures: AppColors.tabular,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Text(
                    tr('画笔'),
                    style:
                        TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Row(
                      children: [
                        for (final b in _brushValues)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: _brushButton(b),
                            ),
                          ),
                        Expanded(child: _customBrushButton()),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (!_advancedOpen) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('格子底色按权重从底部填起，满格 100%；0 是橡皮。'),
                        style:
                            TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => setState(() => _advancedOpen = true),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 2),
                        child: Text(
                          tr('全选 / 反选 / 清空'),
                          style: TextStyle(
                              fontSize: 11, color: AppColors.textSecondary),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _btn(tr('清空'), () {
                      _w.fillRange(0, kRangeClassCount, 0);
                      _preset = null;
                      setState(() {});
                    }),
                    _btn(tr('全选'), () {
                      _w.fillRange(0, kRangeClassCount, 1);
                      _preset = null;
                      setState(() {});
                    }),
                    _btn(tr('反选'), () {
                      for (var i = 0; i < kRangeClassCount; i++) {
                        _w[i] = _w[i] > 0 ? 0 : 1;
                      }
                      _preset = null;
                      setState(() {});
                    }),
                    _btn(tr('收起'), () => setState(() => _advancedOpen = false)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _grid(double cell) {
    final rows = <Widget>[];
    for (var i = 0; i < 13; i++) {
      rows.add(
        Row(
          children: [
            for (var j = 0; j < 13; j++) _cell((12 - i) * 13 + (12 - j), cell),
          ],
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) {
        _lastPaint = null;
        _paintAt(d.localPosition, cell);
      },
      onPanStart: (d) {
        _lastPaint = null;
        _paintAt(d.localPosition, cell);
      },
      onPanUpdate: (d) => _paintAt(d.localPosition, cell),
      onPanEnd: (_) => _lastPaint = null,
      onPanCancel: () => _lastPaint = null,
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
  }

  Widget _cell(int idx, double cell) {
    final w = _w[idx];
    final on = w > 0;
    final inner = cell - 2;
    return SizedBox(
      width: cell,
      height: cell,
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: ColoredBox(
            color: AppColors.surfaceTint,
            child: Stack(
              children: [
                if (on)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: (inner * w).clamp(0.0, inner).toDouble(),
                    child: ColoredBox(
                      color: AppColors.seed.withValues(alpha: 0.26),
                    ),
                  ),
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          rangeClassLabel(idx),
                          style: TextStyle(
                            fontSize: 9,
                            height: 1.05,
                            fontWeight: FontWeight.w600,
                            color: on
                                ? AppColors.textPrimary
                                : AppColors.placeholder,
                          ),
                        ),
                        if (on)
                          Text(
                            _weightText(w),
                            style: const TextStyle(
                              fontSize: 7.5,
                              height: 1.05,
                              fontWeight: FontWeight.w600,
                              color: AppColors.mint,
                              fontFeatures: AppColors.tabular,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _setBrush(double v) {
    final pct = (v * 100).round();
    setState(() {
      _brush = v;
      _cellInfo = tr('画笔 {p}% · 点格子涂权重', {'p': pct});
    });
  }

  /// 自定义画笔：点一下打开输入框，填 0–100 的整数（如 10 = 10%）
  Future<void> _promptCustomBrush() async {
    final ctrl = TextEditingController(
        text: _customBrush == null
            ? ''
            : (_customBrush! * 100).round().toString());
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) {
        String? err;
        return StatefulBuilder(
          builder: (ctx, setSt) {
            void submit() {
              final n = int.tryParse(ctrl.text.trim());
              if (n == null || n < 0 || n > 100) {
                setSt(() => err = tr('请输入 0–100 的整数'));
                return;
              }
              Navigator.pop(ctx, n / 100.0);
            }

            return AlertDialog(
              title: Text(tr('自定义画笔')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('输入 0–100 的整数，例如 10 表示涂 10%'),
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                    decoration: InputDecoration(
                      hintText: '0–100',
                      suffixText: '%',
                      errorText: err,
                    ),
                    onSubmitted: (_) => submit(),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tr('取消')),
                ),
                TextButton(onPressed: submit, child: Text(tr('确定'))),
              ],
            );
          },
        );
      },
    );
    ctrl.dispose();
    if (v != null && mounted) {
      _customBrush = v;
      _setBrush(v);
    }
  }

  Widget _customBrushButton() {
    final cs = _customBrush;
    final on = cs != null && (_brush * 100).round() == (cs * 100).round();
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        if (cs != null && !on) {
          _setBrush(cs);
        } else {
          _promptCustomBrush();
        }
      },
      child: Container(
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? AppColors.seed : AppColors.surfaceTint,
          border: Border.all(color: on ? AppColors.seed : AppColors.hairline),
          borderRadius: BorderRadius.circular(8),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            cs == null ? tr('自定义') : '${(cs * 100).round()}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
              color: on ? Colors.white : AppColors.textSecondary,
              fontFeatures: AppColors.tabular,
            ),
          ),
        ),
      ),
    );
  }

  Widget _brushButton(int b) {
    final on = (_brush * 100).round() == b;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _setBrush(b / 100),
      child: Container(
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? AppColors.seed : AppColors.surfaceTint,
          border: Border.all(color: on ? AppColors.seed : AppColors.hairline),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          '$b',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: on ? FontWeight.w600 : FontWeight.w400,
            color: on ? Colors.white : AppColors.textSecondary,
            fontFeatures: AppColors.tabular,
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, VoidCallback onTap, {bool on = false}) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: on
              ? AppColors.seed.withValues(alpha: 0.12)
              : AppColors.surfaceTint,
          border: Border.all(color: on ? AppColors.seed : AppColors.hairline),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: on ? FontWeight.w600 : FontWeight.w400,
            color: on ? AppColors.mint : AppColors.textSecondary,
            fontFeatures: AppColors.tabular,
          ),
        ),
      ),
    );
  }

  Widget _btn(String label, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.surfaceTint,
          border: Border.all(color: AppColors.hairline),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style:
              const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
        ),
      ),
    );
  }

  String _slotText(String id) => id == 'A' ? _ctrlA.text : _ctrlB.text;

  void _copy(String t) {
    Clipboard.setData(ClipboardData(text: t));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr('已复制范围文本')),
        duration: Duration(milliseconds: 1200),
      ),
    );
  }

  Widget _slotCard(String id) {
    final List<double> slot = id == 'A' ? _slotA : _slotB;
    final ctrl = id == 'A' ? _ctrlA : _ctrlB;
    final st = _engine.stats(slot);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.seed,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    id,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    st.combos > 0
                        ? tr('{c} 组合 · {p}% · {h} 手', {
                            'c': st.combos.round(),
                            'p': st.pct.toStringAsFixed(1),
                            'h': st.hands,
                          })
                        : tr('空'),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      fontFeatures: AppColors.tabular,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _slotBtn(tr('用当前网格'), () {
                    if (id == 'A') {
                      _slotA.setAll(0, _w);
                    } else {
                      _slotB.setAll(0, _w);
                    }
                    ctrl.text = rangeToText(_w);
                    setState(() {});
                  }),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _slotBtn(tr('载入网格'), () {
                    _w.setAll(0, id == 'A' ? _slotA : _slotB);
                    _preset = null;
                    setState(() {});
                  }),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _slotBtn(tr('复制文本'), () => _copy(_slotText(id))),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: ctrl,
              minLines: 2,
              maxLines: 4,
              style: const TextStyle(fontSize: 12, height: 1.5),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: AppColors.surfaceTint,
                hintText: id == 'A'
                    ? tr('粘贴范围文本，如 22+,A2s+,KTs+,AJo+,KQo')
                    : tr('粘贴范围文本，如 TT+,AQ+'),
                hintStyle: const TextStyle(
                  fontSize: 12,
                  color: AppColors.placeholder,
                ),
                contentPadding: const EdgeInsets.all(8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.hairline),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.hairline),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.seed),
                ),
              ),
              onChanged: (t) {
                final parsed = parseRangeText(t);
                setState(() {
                  if (id == 'A') {
                    _slotA.setAll(0, parsed);
                  } else {
                    _slotB.setAll(0, parsed);
                  }
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _slotBtn(String label, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          color: AppColors.surfaceTint,
          border: Border.all(color: AppColors.hairline),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style:
              const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
        ),
      ),
    );
  }

  Widget _resultCard() {
    final sa = _engine.stats(_slotA);
    final sb = _engine.stats(_slotB);
    final ready = sa.combos > 0 && sb.combos > 0;
    final r = ready ? _engine.equityVsRange(_slotA, _slotB) : null;
    final cut = r != null && r.pairs < r.product * 0.95;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.seed.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.seed.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!ready)
            const Text(
              'A vs B',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          if (!ready) const SizedBox(height: 6),
          if (!ready)
            Text(
              '${sa.combos <= 0 ? 'A' : 'B'} ${tr('还空着：点那个槽的「用当前网格」，或者直接把范围文本贴进文本框。')}',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textMuted,
                height: 1.5,
              ),
            ),
          if (r != null) ...[
            Text(
              'A ${(r.eqA * 100).toStringAsFixed(2)}% ｜ B ${((1 - r.eqA) * 100).toStringAsFixed(2)}%',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.mint,
                fontFeatures: AppColors.tabular,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${tr('A {a} 组合 × B {b} 组合 = ', {
                    'a': sa.combos.round(),
                    'b': sb.combos.round()
                  })}'
              '${tr('{p} 对，有效 {q} 对', {
                    'p': r.product.round(),
                    'q': r.pairs.round()
                  })}'
              '${cut ? tr('（已剔除撞牌）') : ''}',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
                fontFeatures: AppColors.tabular,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _helpCard() {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.symmetric(horizontal: 4),
          childrenPadding: EdgeInsets.fromLTRB(4, 0, 4, 8),
          title: Text(
            tr('用法说明'),
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
          ),
          children: [
            _HelpText(tr(
                '涂范围：先选画笔（0/25/50/75/100，0 是橡皮；「自定义」可填任意 0–100 的整数，比如填 10 就涂 10%），点格子涂成那个权重，按住拖可连涂。格子底色从底部按权重比例填起，数字就是权重。清空 / 全选 / 反选 收在网格下方右侧「全选 / 反选 / 清空」里，点开才展开。')),
            _HelpText(tr(
                '滑块 / 百分比：一律按手牌强度（对随机手牌权益）从高到低填 top X%，所以 10%/15%/20% 就是标准的前 10/15/20% 强牌范围。位置开池表是独立载入的权重（8 人台 150bb、5% 抽水 5bb cap 估算表：GTOW cEV 锚点 + 抽水校正），点一下整格替换当前网格；SB 那档只含 raise（该表 SB 另有 4.9% 的 limp）。混合百分比现场按 ≥50% 当开、<50% 当弃。')),
            _HelpText(tr(
                '文本：A/B 槽里的文本框就是范围本身，改字立刻生效（支持 22+、A2s+、KTs+、T9s+、AA:50；不写 s/o 的 AK 算 AKs+AKo）。「复制文本」把范围拷出来，「载入网格」把槽里的范围放回网格继续改。')),
            _HelpText(tr(
                '权益：按 169×169 手牌对权益矩阵、逐个组合剔除撞牌后加权，等价于穷举全组合。组合数口径：对子 6 / 同花 4 / 非同花 12，全 1326。')),
          ],
        ),
      ),
    );
  }
}

class _HelpText extends StatelessWidget {
  final String text;
  const _HelpText(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11.5,
          color: AppColors.textMuted,
          height: 1.6,
        ),
      ),
    );
  }
}
