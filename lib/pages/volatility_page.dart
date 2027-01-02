import 'dart:math';
import 'package:flutter/foundation.dart';
import '../l10n/i18n.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/time_range.dart';
import '../providers/poker_provider.dart';
import '../providers/privacy_provider.dart';
import '../providers/volatility_provider.dart';
import '../theme/app_colors.dart';
import '../utils/volatility_calculator.dart';

/// 波动分析页 — 累计盈亏曲线（主角）+ EV理论线 + 峰值/回撤标注 + 下风期诊断
class VolatilityPage extends StatefulWidget {
  const VolatilityPage({super.key});

  @override
  State<VolatilityPage> createState() => _VolatilityPageState();
}

class _VolatilityPageState extends State<VolatilityPage> {
  final _handsController = TextEditingController();
  final _muController = TextEditingController();
  bool _manualMuMode = false;

  @override
  void initState() {
    super.initState();
    final vol = context.read<VolatilityProvider>();
    _handsController.text = vol.handsPerHour.toStringAsFixed(0);
    _muController.text = vol.manualMuValue.toStringAsFixed(0);
    _manualMuMode = vol.manualMu;
  }

  @override
  void dispose() {
    _handsController.dispose();
    _muController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PokerProvider>();
    final volProvider = context.watch<VolatilityProvider>();
    final hidden = context.watch<PrivacyProvider>().hidden;
    final records = provider.timeFilteredRecords;

    if (records.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.waves, size: 56, color: AppColors.emptyIcon),
            SizedBox(height: 16),
            Text(tr('暂无账目记录'),
                style: TextStyle(color: AppColors.textSecondary, fontSize: 16)),
            SizedBox(height: 8),
            Text(tr('记账后这里会显示你的累计盈亏曲线'),
                style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
          ],
        ),
      );
    }

    final result = computeVolatility(
      records: records,
      exchangeRate: provider.exchangeRate,
      handsPerHour: volProvider.handsPerHour,
      manualMu: volProvider.effectiveManualMu,
    );

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        // 波动图
        Card(
          elevation: 1,
          margin: EdgeInsets.zero,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    _LegendLine(tr('累计盈亏')),
                    _LegendDash(tr('EV理论线')),
                    _LegendItem(
                        AppColors.loss.withValues(alpha: 0.2), tr('当前回撤')),
                  ],
                ),
              ),
              SizedBox(
                height: 320,
                child: _VolatilityChart(result, hidden),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 三个数字卡
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                label: tr('累计盈亏'),
                value: hidden
                    ? kMaskedNumber
                    : '${result.totalHkd >= 0 ? '+' : '-'}'
                        '${result.totalHkd.abs().toStringAsFixed(0)}',
                subtitle: hidden
                    ? kMaskedNumber
                    : '${result.totalBb >= 0 ? '+' : '-'}'
                        '${result.totalBb.abs().toStringAsFixed(0)}bb',
                color: hidden
                    ? AppColors.textSecondary
                    : (result.totalHkd >= 0 ? AppColors.win : AppColors.loss),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MetricCard(
                label: tr('当前回撤'),
                value: result.drawdownHkd <= 0.5
                    ? '—'
                    : (hidden
                        ? kMaskedNumber
                        : '-${result.drawdownHkd.toStringAsFixed(0)}'),
                subtitle: result.currentDrawdown > 0.5
                    ? (hidden
                        ? kMaskedNumber
                        : '-${result.currentDrawdown.toStringAsFixed(0)}bb')
                    : null,
                color: result.drawdownHkd > 0.5 && !hidden
                    ? AppColors.loss
                    : AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MetricCard(
                label: tr('下风概率'),
                value: result.insufficient || result.currentDrawdown <= 0.5
                    ? '—'
                    : '${(result.drawdownProb * 100).toStringAsFixed(1)}%',
                color: result.drawdownProb <= 0.02 &&
                        result.currentDrawdown > 0.5 &&
                        !result.insufficient
                    ? AppColors.loss
                    : AppColors.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // 诊断卡
        Card(
          elevation: 1,
          margin: EdgeInsets.zero,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  result.insufficient
                      ? Icons.info_outline
                      : (result.currentDrawdown <= 0.5
                          ? Icons.trending_up
                          : (result.drawdownProb > 0.02
                              ? Icons.waves
                              : Icons.warning_amber_rounded)),
                  size: 20,
                  color: result.drawdownProb <= 0.02 &&
                          result.currentDrawdown > 0.5 &&
                          !result.insufficient
                      ? AppColors.loss
                      : AppColors.mint,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _diagnosis(result, hidden),
                    style: const TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: AppColors.textPrimary),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // 参数（点击展开调整）
        Card(
          elevation: 1,
          margin: EdgeInsets.zero,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            shape: const Border(),
            title: Row(
              children: [
                const Icon(Icons.tune,
                    size: 18, color: AppColors.textSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    result.muManual
                        ? tr('实际 {muAuto} bb/100 · 手动设定 {mu} · {h} 手/h', {
                            'muAuto': result.muAuto.toStringAsFixed(0),
                            'mu': result.mu.toStringAsFixed(0),
                            'h': volProvider.handsPerHour.toStringAsFixed(0),
                          })
                        : tr('实际赢率 {mu} bb/100 · {h} 手/h', {
                            'mu': result.muAuto.toStringAsFixed(0),
                            'h': volProvider.handsPerHour.toStringAsFixed(0),
                          }),
                    style: const TextStyle(
                        fontSize: 14, color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(tr('手数/小时（现场节奏）'),
                    style: TextStyle(
                        fontSize: 13, color: AppColors.textSecondary)),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _handsController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: tr('默认 25'),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(tr('手动设定赢率 (bb/100)'),
                    style: TextStyle(
                        fontSize: 13, color: AppColors.textSecondary)),
              ),
              SizedBox(height: 6),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(tr('自动估计'))),
                  ButtonSegment(value: true, label: Text(tr('手动填写'))),
                ],
                selected: {_manualMuMode},
                onSelectionChanged: (s) =>
                    setState(() => _manualMuMode = s.first),
                showSelectedIcon: false,
              ),
              if (_manualMuMode) ...[
                const SizedBox(height: 6),
                TextField(
                  controller: _muController,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true, signed: true),
                  decoration: InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: tr('例如 30（亏损期可填负数）'),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _saveParams,
                  child: Text(tr('保存')),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(tr('σ 自动从账目计算；μ 手动填保守值（如 30）更不容易误报。'),
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 参数脚注
        Text(
          _footnote(result, volProvider, provider),
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ],
    );
  }

  String _diagnosis(VolatilityResult r, bool hidden) {
    if (r.insufficient) {
      return tr('样本不足（有效 {n} 场），曲线仅供参考；记录越多越准。', {'n': r.sessionCount});
    }
    if (r.currentDrawdown <= 0.5) {
      return tr('当前处于累计盈亏历史高点，无回撤。继续按计划打即可。');
    }
    final pct = (r.drawdownProb * 100).toStringAsFixed(1);
    final ddHkd =
        hidden ? kMaskedNumber : '-${r.drawdownHkd.toStringAsFixed(0)} HKD';
    final ddBb =
        hidden ? kMaskedNumber : '-${r.currentDrawdown.toStringAsFixed(0)} bb';
    final ddTxt =
        hidden ? '$kMaskedNumber HKD（$kMaskedNumber bb）' : '${ddHkd}（$ddBb）';
    final muTxt = r.mu.toStringAsFixed(0);
    if (r.drawdownProb > 0.1) {
      return tr('当前回撤 {ddTxt}，按真实赢率 {muTxt} bb/100，出现概率约 {pct}%，属常见波动，无需调整。',
          {'ddTxt': ddTxt, 'muTxt': muTxt, 'pct': pct});
    }
    if (r.drawdownProb > 0.02) {
      return tr('当前回撤 {ddTxt}，出现概率约 {pct}%，偏深下风但仍在正常范围。',
          {'ddTxt': ddTxt, 'pct': pct});
    }
    return tr('当前回撤 {ddTxt}，出现概率仅 {pct}%，已超出正常波动范围，建议检查打法或换环境。',
        {'ddTxt': ddTxt, 'pct': pct});
  }

  String _footnote(VolatilityResult r, VolatilityProvider v, PokerProvider p) {
    final muSrc = r.muManual ? tr('手动') : tr('自动');
    final muTxt = r.mu.toStringAsFixed(0);
    final hands = r.totalHands.toStringAsFixed(0);
    final rangeTxt = _rangeLabel(p.timeRange.type);
    final skipTxt = r.skippedCount > 0
        ? tr(' · 另有 {n} 场无法计入已跳过（盲注无法解析或时长≤0）', {'n': r.skippedCount})
        : '';
    return tr(
        '范围：{range} · 基于 {n} 场 / {hands} 手{skip} · μ={mu}({src}) · σ={sigma} · 手数{h}手/h · 卡片HKD、图与概率bb口径 · 参数可展开上方卡片调整',
        {
          'range': rangeTxt,
          'n': r.sessionCount,
          'hands': hands,
          'skip': skipTxt,
          'mu': muTxt,
          'src': muSrc,
          'sigma': r.sigma.toStringAsFixed(0),
          'h': v.handsPerHour.toStringAsFixed(0),
        });
  }

  String _rangeLabel(TimeRangeType t) {
    switch (t) {
      case TimeRangeType.all:
        return tr('全部');
      case TimeRangeType.thisMonth:
        return tr('本月');
      case TimeRangeType.thisYear:
        return tr('今年');
      case TimeRangeType.last7Days:
        return tr('近7天');
      case TimeRangeType.last30Days:
        return tr('近30天');
      case TimeRangeType.custom:
        return tr('自定义');
      case TimeRangeType.trip:
        return tr('按行程');
    }
  }

  Future<void> _saveParams() async {
    final hands = double.tryParse(_handsController.text);
    final mu = double.tryParse(_muController.text);
    if (hands == null || hands <= 0 || hands > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('请输入有效的手数/小时（1-100）'))),
      );
      return;
    }
    if (_manualMuMode &&
        (mu == null || !mu.isFinite || mu < -300 || mu > 300)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('请输入有效的赢率（bb/100，可为负）'))),
      );
      return;
    }
    final vol = context.read<VolatilityProvider>();
    await vol.setHandsPerHour(hands);
    if (_manualMuMode) {
      await vol.setManualMu(true);
      await vol.setManualMuValue(mu!);
    } else {
      await vol.setManualMu(false);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('波动参数已保存'))),
      );
    }
  }
}

/// 数字指标卡
class _MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final String? subtitle;
  final Color color;

  const _MetricCard(
      {required this.label,
      required this.value,
      this.subtitle,
      required this.color});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(
          children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textSecondary)),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: AppColors.tabular,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 图例色块项
class _LegendItem extends StatelessWidget {
  final Color color;
  final String text;

  const _LegendItem(this.color, this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(text,
            style:
                const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
      ],
    );
  }
}

/// 图例曲线项
class _LegendLine extends StatelessWidget {
  final String text;

  const _LegendLine(this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 14, height: 2.5, color: AppColors.barText),
        const SizedBox(width: 4),
        Text(text,
            style:
                const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
      ],
    );
  }
}

/// 图例虚线项
class _LegendDash extends StatelessWidget {
  final String text;

  const _LegendDash(this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('┄┄┄',
            style: TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
                letterSpacing: -1)),
        const SizedBox(width: 4),
        Text(text,
            style:
                const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
      ],
    );
  }
}

/// 波动图 + 单指横向滑动读数
///
/// 竖线跟随手指，但读数吸附到最近的真实场次点（不插值——数据只有场次粒度，
/// 插值等于编造数字）。横向手势归图表，纵向留给外层 ListView 滚动。
class _VolatilityChart extends StatefulWidget {
  final VolatilityResult result;
  final bool hidden;

  const _VolatilityChart(this.result, this.hidden);

  @override
  State<_VolatilityChart> createState() => _VolatilityChartState();
}

class _VolatilityChartState extends State<_VolatilityChart> {
  final ValueNotifier<Offset?> _touch = ValueNotifier<Offset?>(null);

  @override
  void dispose() {
    _touch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (d) => _touch.value = d.localPosition,
        onHorizontalDragUpdate: (d) => _touch.value = d.localPosition,
        onHorizontalDragEnd: (_) => _touch.value = null,
        onHorizontalDragCancel: () => _touch.value = null,
        onTapDown: (d) => _touch.value = d.localPosition,
        onTapUp: (_) => _touch.value = null,
        onTapCancel: () => _touch.value = null,
        child: CustomPaint(
          painter:
              _VolatilityChartPainter(widget.result, _touch, widget.hidden),
          size: Size(constraints.maxWidth, constraints.maxHeight),
        ),
      ),
    );
  }
}

/// 波动图绘制：累计盈亏曲线（主角）+ EV 虚线 + 峰值/当前回撤标注
class _VolatilityChartPainter extends CustomPainter {
  final VolatilityResult r;

  /// 手指位置（null = 没在滑），走 repaint 通道：手指移动只重绘图表，不重建列表
  final ValueListenable<Offset?> touch;

  /// 金额隐私遮罩：隐藏图上刻度/峰值/读数气泡的数字
  final bool hidden;

  // 莫兰迪调
  static const _curve = AppColors.barText; // 暖深灰
  static const _evLine = AppColors.textSecondary; // 加深，与零线明确区分
  static const _zeroLine = Color(0xFF2A4A3C); // 深底实线（不再是虚线）
  static const _ddFill =
      Color(0x1ADC2626); // 当前回撤区间填充 10% 红（AppColors.loss 10%）
  static const _sessionDot = Color(0x406B7280); // 每场结束点 25% 灰

  _VolatilityChartPainter(this.r, this.touch, this.hidden)
      : super(repaint: touch);

  @override
  void paint(Canvas canvas, Size size) {
    if (r.totalHands <= 0 || r.cumBb.length < 2) return;

    const padL = 58.0, padR = 10.0, padT = 12.0, padB = 34.0;
    final w = size.width, h = size.height;
    final plotW = w - padL - padR, plotH = h - padT - padB;

    // EV 理论线采样点
    final ev =
        List<double>.generate(81, (i) => r.mu * (r.totalHands * i / 80) / 100);

    // 曲线是主角：Y 轴按累计曲线自适应；EV 端点只允许把跨度撑到曲线的 1.6 倍以内
    var minV = 0.0, maxV = 0.0;
    for (final v in r.cumBb) {
      minV = min(minV, v);
      maxV = max(maxV, v);
    }
    final curveSpan = max(1.0, maxV - minV);
    final evEnd = r.mu * r.blockCount; // EV 线终点（bb）
    var lo = min(minV, min(0.0, evEnd));
    var hi = max(maxV, max(0.0, evEnd));
    final limit = curveSpan * 1.6;
    if (hi - lo > limit) {
      final mid = (minV + maxV) / 2;
      lo = mid - limit / 2;
      hi = mid + limit / 2;
    }
    // 上下留白：顶部多留（给峰值标签腾位置），底部少留
    final padTop = (hi - lo) * 0.14;
    final padBot = (hi - lo) * 0.08;
    minV = lo - padBot;
    maxV = hi + padTop;

    double xOf(double hands) => padL + (hands / r.totalHands) * plotW;
    double yOf(double v) => padT + (maxV - v) / (maxV - minV) * plotH;

    // 历史峰值 / 当前回撤区间（峰值之后 → 现在）
    var peakIdx = 0;
    for (var i = 1; i < r.cumBb.length; i++) {
      if (r.cumBb[i] > r.cumBb[peakIdx]) peakIdx = i;
    }
    final peakVal = r.cumBb[peakIdx];
    // 当前不在峰值（有实质回撤）才画峰值标记/回撤填充，否则与终点圆点重合
    final hasDrawdown =
        r.cumBb.last < peakVal - 0.5 && peakIdx < r.cumBb.length - 1;
    // 当前就在历史高点：终点即峰值，图上仍标「新高 XXXX」让最高点数字始终可见
    final atNewHigh = peakIdx == r.cumBb.length - 1;

    // 绘图区裁剪：EV 线超出范围时不会画到坐标轴/图例区
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(padL, padT, plotW, plotH));

    // 当前回撤区间填充（峰值 → 现在的曲线下方），浅红
    if (hasDrawdown) {
      final dd = Path()..moveTo(xOf(r.cumHands[peakIdx]), yOf(peakVal));
      for (var i = peakIdx + 1; i < r.cumBb.length; i++) {
        dd.lineTo(xOf(r.cumHands[i]), yOf(r.cumBb[i]));
      }
      dd.lineTo(xOf(r.cumHands.last), yOf(peakVal));
      dd.close();
      canvas.drawPath(dd, Paint()..color = _ddFill);
    }

    // 零线（浅色实线，避免与 EV 虚线混淆）
    final zeroY = yOf(0);
    if (zeroY >= padT && zeroY <= h - padB) {
      canvas.drawLine(
          Offset(padL, zeroY),
          Offset(w - padR, zeroY),
          Paint()
            ..color = _zeroLine
            ..strokeWidth = 1);
    }

    // EV 虚线（加深加粗）
    final evPaint = Paint()
      ..color = _evLine
      ..strokeWidth = 1.6;
    for (var i = 0; i < 80; i++) {
      _dashLine(canvas, Offset(xOf(r.totalHands * i / 80), yOf(ev[i])),
          Offset(xOf(r.totalHands * (i + 1) / 80), yOf(ev[i + 1])), evPaint);
    }

    // 累计曲线（主角，加粗）
    final curvePaint = Paint()
      ..color = _curve
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final pathCurve = Path();
    for (var i = 0; i < r.cumBb.length; i++) {
      final p = Offset(xOf(r.cumHands[i]), yOf(r.cumBb[i]));
      if (i == 0) {
        pathCurve.moveTo(p.dx, p.dy);
      } else {
        pathCurve.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(pathCurve, curvePaint);

    // 每场结束点（淡灰小点，体现单场颗粒度；点太密时省略避免糊成一片）
    if (r.cumBb.length <= 90) {
      final dotPaint = Paint()..color = _sessionDot;
      for (var i = 1; i < r.cumBb.length; i++) {
        canvas.drawCircle(
            Offset(xOf(r.cumHands[i]), yOf(r.cumBb[i])), 1.7, dotPaint);
      }
    }

    // 终点圆点
    final end = Offset(xOf(r.cumHands.last), yOf(r.cumBb.last));
    canvas.drawCircle(end, 4, Paint()..color = AppColors.mint);
    canvas.drawCircle(
        end,
        4,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);

    // 峰值标记（墨绿小点 + 白边）
    final peakPt = Offset(xOf(r.cumHands[peakIdx]), yOf(peakVal));
    if (hasDrawdown) {
      canvas.drawCircle(peakPt, 3.4, Paint()..color = AppColors.mint);
      canvas.drawCircle(
          peakPt,
          3.4,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4);
    }

    canvas.restore(); // 结束绘图区裁剪

    // ---- 手指滑动读数（竖线跟手，读数吸附最近一场，不插值）----
    final pos = touch.value;
    if (pos != null && r.cumDates.length == r.cumBb.length) {
      final rawHands =
          ((pos.dx - padL) / plotW * r.totalHands).clamp(0.0, r.totalHands);
      var idx = 1;
      var best = double.infinity;
      for (var i = 1; i < r.cumHands.length; i++) {
        final diff = (r.cumHands[i] - rawHands).abs();
        if (diff < best) {
          best = diff;
          idx = i;
        }
      }
      final dotX = xOf(r.cumHands[idx]);
      final dotY = yOf(r.cumBb[idx]);

      // 竖向指示虚线（浅灰，不抢曲线）
      _dashLine(
          canvas,
          Offset(dotX, padT),
          Offset(dotX, h - padB),
          Paint()
            ..color = AppColors.textMuted.withValues(alpha: 0.7)
            ..strokeWidth = 1);

      // 吸附点：白心 + 墨绿描边空心圈，与曲线上的实心点区分
      canvas.drawCircle(Offset(dotX, dotY), 4.6, Paint()..color = Colors.white);
      canvas.drawCircle(
          Offset(dotX, dotY),
          4.6,
          Paint()
            ..color = AppColors.mint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8);

      // 气泡：日期 · 手数 / 累计盈亏 · 该场盈亏
      final date = r.cumDates[idx];
      final cum = r.cumBb[idx];
      final delta = cum - r.cumBb[idx - 1];
      final line1 = tr('{d} · {h} 手', {
        'd': '${date.month}/${date.day}',
        'h': r.cumHands[idx].toStringAsFixed(0),
      });
      final line2 = tr('累计 {a}bb · 本场 {b}bb', {
        'a': hidden
            ? kMaskedNumber
            : '${cum >= 0 ? '+' : ''}${cum.toStringAsFixed(0)}',
        'b': hidden
            ? kMaskedNumber
            : '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(0)}',
      });
      final tp1 = TextPainter(
        text: TextSpan(
            text: line1,
            style: const TextStyle(
                fontSize: 10.5, color: AppColors.textSecondary)),
        textDirection: TextDirection.ltr,
      )..layout();
      final tp2 = TextPainter(
        text: TextSpan(
            text: line2,
            style: const TextStyle(
                fontSize: 10.5,
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr,
      )..layout();

      const padH = 8.0, padV = 5.0;
      final bw = max(tp1.width, tp2.width) + padH * 2;
      final bh = tp1.height + 2 + tp2.height + padV * 2;
      var bx = dotX + 10;
      if (bx + bw > w - padR) bx = dotX - 10 - bw;
      bx = bx.clamp(padL, max(padL, w - padR - bw)).toDouble();
      var by = dotY - bh - 10;
      if (by < padT) by = dotY + 12;
      by = by.clamp(padT, max(padT, h - padB - bh)).toDouble();

      final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(bx, by, bw, bh), const Radius.circular(6));
      canvas.drawRRect(rect, Paint()..color = AppColors.cardBg);
      canvas.drawRRect(
          rect,
          Paint()
            ..color = AppColors.gold.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);
      tp1.paint(canvas, Offset(bx + padH, by + padV));
      tp2.paint(canvas, Offset(bx + padH, by + padV + tp1.height + 2));
    }

    // 轴刻度
    final labelStyle = TextStyle(
        fontSize: 10, color: AppColors.textMuted.withValues(alpha: 0.9));
    final tp = TextPainter(textDirection: TextDirection.ltr);
    void label(String txt, Offset pos, {bool right = false}) {
      tp.text = TextSpan(text: txt, style: labelStyle);
      tp.layout();
      tp.paint(canvas, right ? pos - Offset(tp.width, 0) : pos);
    }

    // Y：max / 0 / min（右对齐到绘图区左缘）
    void yTick(double v) {
      tp.text = TextSpan(
          text: hidden ? kMaskedNumber : v.toStringAsFixed(0),
          style: labelStyle);
      tp.layout();
      tp.paint(canvas, Offset(padL - 6 - tp.width, yOf(v) - 8));
    }

    // Y 刻度标数据真实边界（lo/hi），10% 留白只影响画布位置
    yTick(hi);
    if (lo < 0 && hi > 0) yTick(0);
    yTick(lo);
    // 跨度大时补一个中间刻度（与 0 刻度保持距离，避免文字重叠）
    final midTick = (hi + lo) / 2;
    if ((hi - lo) > 600 && midTick.abs() > (hi - lo) * 0.15) {
      yTick(midTick);
    }

    // 峰值标注（白描边浮在曲线上，任何背景都可读；顶部没空间则翻到点下方）
    if (hasDrawdown || atNewHigh) {
      final valTxt = hidden ? kMaskedNumber : peakVal.toStringAsFixed(0);
      final txt = hasDrawdown
          ? tr('峰值 {valTxt}', {'valTxt': valTxt})
          : tr('新高 {valTxt}', {'valTxt': valTxt});
      const txtStyle = TextStyle(
          fontSize: 10.5,
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w600);
      final haloStyle = TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.8
            ..color = AppColors.pageBg);
      tp.text = TextSpan(text: txt, style: txtStyle);
      tp.layout();
      var lx = peakPt.dx - tp.width / 2;
      lx = lx.clamp(padL, max(padL, w - padR - tp.width)).toDouble();
      var ly = peakPt.dy - 9 - tp.height;
      if (ly < padT) ly = peakPt.dy + 9;
      tp.text = TextSpan(text: txt, style: haloStyle);
      tp.layout();
      tp.paint(canvas, Offset(lx, ly));
      tp.text = TextSpan(text: txt, style: txtStyle);
      tp.layout();
      tp.paint(canvas, Offset(lx, ly));
    }
    // X 轴刻度线：每 1000 手一道（手数少时自动降档），只刻线不逐道标数字
    final tickStep = r.totalHands >= 4000
        ? 1000.0
        : r.totalHands >= 2000
            ? 500.0
            : r.totalHands >= 800
                ? 250.0
                : max(50.0, r.totalHands / 4);
    final tickPaint = Paint()
      ..color = AppColors.textMuted.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    final tickCount = (r.totalHands / tickStep).floor();
    for (var i = 0; i <= tickCount; i++) {
      final hh = i * tickStep;
      final x = xOf(hh);
      canvas.drawLine(Offset(x, h - padB), Offset(x, h - padB + 4), tickPaint);
      // 每两格标一个数字（0 / 2000 / 4000 / 6000 …）
      if (i % 2 == 0) {
        tp.text = TextSpan(text: hh.toStringAsFixed(0), style: labelStyle);
        tp.layout();
        final lx =
            (x - tp.width / 2).clamp(padL, w - padR - tp.width).toDouble();
        tp.paint(canvas, Offset(lx, h - padB + 6));
      }
    }
    // 末尾标总手数（与上一个已标数字距离太近则省略）
    final lastLabeled = (tickCount ~/ 2) * 2 * tickStep;
    if (r.totalHands - lastLabeled > tickStep * 0.6) {
      label(r.totalHands.toStringAsFixed(0), Offset(w - padR, h - padB + 6),
          right: true);
    }

    // Y 轴单位（垂直）
    final yUnitTp = TextPainter(
      text: TextSpan(
          text: tr('盈亏 (bb)'),
          style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.translate(10, padT + plotH / 2);
    canvas.rotate(-pi / 2);
    yUnitTp.paint(canvas, Offset(-yUnitTp.width / 2, 0));
    canvas.restore();

    // X 轴单位（底部居中）
    final xUnitTp = TextPainter(
      text: TextSpan(
          text: tr('手数（估）'),
          style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
      textDirection: TextDirection.ltr,
    )..layout();
    xUnitTp.paint(
        canvas, Offset(padL + plotW / 2 - xUnitTp.width / 2, h - padB + 20));
  }

  /// 沿线段画虚线
  void _dashLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 5.0, gap = 4.0;
    final dx = b.dx - a.dx, dy = b.dy - a.dy;
    final len = sqrt(dx * dx + dy * dy);
    if (len <= 0) return;
    final ux = dx / len, uy = dy / len;
    var d = 0.0;
    while (d < len) {
      final e = min(d + dash, len);
      canvas.drawLine(Offset(a.dx + ux * d, a.dy + uy * d),
          Offset(a.dx + ux * e, a.dy + uy * e), paint);
      d = e + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _VolatilityChartPainter oldDelegate) =>
      oldDelegate.r != r || oldDelegate.hidden != hidden;
}
