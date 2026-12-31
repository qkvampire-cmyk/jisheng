import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/i18n.dart';
import '../models/travel_expense.dart';
import '../providers/poker_provider.dart';
import '../providers/travel_expense_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/app_appbar.dart';
import '../widgets/number_pad_sheet.dart';

/// 记/改一笔行程开销
class TravelExpenseEditPage extends StatefulWidget {
  final TravelExpense? existing;

  const TravelExpenseEditPage({super.key, this.existing});

  @override
  State<TravelExpenseEditPage> createState() => _TravelExpenseEditPageState();
}

class _TravelExpenseEditPageState extends State<TravelExpenseEditPage> {
  late DateTime _date;
  late String _category;
  double? _amount;
  late String _currency;
  late int _tripSel; // 0 = 当前行程，>0 = 行程 id，kExpenseUnlinked = 不关联
  late TextEditingController _remarkCtl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _date = e?.spentAt ?? DateTime.now();
    _category = e?.category ?? TravelExpense.categories.first;
    _amount = e?.amount;
    _currency = e?.currency ?? 'CNY';
    _remarkCtl = TextEditingController(text: e?.remark ?? '');
    if (e != null) {
      _tripSel = e.tripId ?? kExpenseUnlinked;
    } else {
      final segs = context.read<PokerProvider>().allSegments;
      if (segs.any((s) => s.tripId == null)) {
        _tripSel = 0;
      } else if (segs.isNotEmpty && segs.first.tripId != null) {
        _tripSel = segs.first.tripId!;
      } else {
        _tripSel = 0;
      }
    }
  }

  @override
  void dispose() {
    _remarkCtl.dispose();
    super.dispose();
  }

  String _range(DateTime a, DateTime b) =>
      '${a.month}/${a.day}\u2013${b.month}/${b.day}';

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _pickAmount() async {
    final v = await showNumberPad(
      context,
      title: tr('金额'),
      initial: _amount,
      suffix: _currency,
    );
    if (v != null && mounted) setState(() => _amount = v);
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = _amount;
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('请填写金额'))),
      );
      return;
    }
    setState(() => _saving = true);
    final provider = context.read<TravelExpenseProvider>();
    // 人民币快照：CNY 本身就是人民币；HKD 按保存这一刻的汇率锁定，
    // 以后改汇率不动历史行程的结算
    final rate = context.read<PokerProvider>().exchangeRate;
    final cny = _currency == 'CNY'
        ? amount
        : double.parse((amount * rate).toStringAsFixed(2));
    final e = TravelExpense(
      id: widget.existing?.id,
      spentAt: _date,
      category: _category,
      amount: amount,
      currency: _currency,
      cnyAmount: cny,
      tripId: _tripSel == kExpenseUnlinked ? null : _tripSel,
      remark: _remarkCtl.text.trim().isEmpty ? null : _remarkCtl.text.trim(),
    );
    try {
      if (widget.existing == null) {
        await provider.add(e);
      } else {
        await provider.update(e);
      }
      if (mounted) Navigator.pop(context);
    } catch (err) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('保存失败：{e}', {'e': err}))),
        );
      }
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('删除这笔开销？')),
        content: Text(tr('删除后无法恢复')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.loss),
            child: Text(tr('删除')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<TravelExpenseProvider>().remove(widget.existing!.id!);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final segs = context.watch<PokerProvider>().allSegments;
    final round = DateFormatHelper.monthDay(_date);

    // 行程选项：当前行程（有未分组段时）+ 各行程 + 不关联
    final options = <MapEntry<int, String>>[
      if (segs.any((s) => s.tripId == null))
        MapEntry(0,
            '${tr('当前行程')} · ${_range(segs.firstWhere((s) => s.tripId == null).start, segs.firstWhere((s) => s.tripId == null).end)}'),
      for (final s in segs)
        if (s.tripId != null)
          MapEntry(s.tripId!,
              '${tr('行程 {n}', {'n': s.tripNo})} · ${_range(s.start, s.end)}'),
      MapEntry(kExpenseUnlinked, tr('不关联')),
    ];
    // 选中的行程已不存在（被合并/删除）→ 退回不关联，避免下拉报错
    if (!options.any((o) => o.key == _tripSel)) {
      _tripSel = kExpenseUnlinked;
    }

    return Scaffold(
      appBar: AppAppBar(
        title: widget.existing == null ? tr('记一笔开销') : tr('编辑开销'),
        actions: [
          if (widget.existing != null)
            IconButton(
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline, color: AppColors.loss),
              tooltip: tr('删除'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 金额 + 币种
          Card(
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('金额'),
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary)),
                  const SizedBox(height: 4),
                  InkWell(
                    onTap: _pickAmount,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Text(
                            _amount == null
                                ? '0'
                                : _amount!.toStringAsFixed(
                                    _amount == _amount!.roundToDouble()
                                        ? 0
                                        : 2),
                            style: const TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              fontFeatures: AppColors.tabular,
                              height: 1.15,
                            ),
                          ),
                        ),
                        Text(_currency,
                            style: const TextStyle(
                                fontSize: 14, color: AppColors.textSecondary)),
                        const SizedBox(width: 6),
                        const Icon(Icons.edit_outlined,
                            size: 16, color: AppColors.textMuted),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: ['CNY', 'HKD'].map((c) {
                      final sel = _currency == c;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(c),
                          selected: sel,
                          onSelected: (_) => setState(() => _currency = c),
                          selectedColor: AppColors.seed,
                          labelStyle: TextStyle(
                            fontSize: 13,
                            color: sel ? Colors.white : AppColors.textPrimary,
                          ),
                          showCheckmark: false,
                          side: BorderSide(
                              color: sel ? AppColors.seed : AppColors.barLine),
                          backgroundColor: AppColors.cardBg,
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 类别
          Card(
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('类别'),
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: TravelExpense.categories.map((c) {
                      final sel = _category == c;
                      return ChoiceChip(
                        label: Text(tr(c)),
                        selected: sel,
                        onSelected: (_) => setState(() => _category = c),
                        selectedColor: AppColors.seed,
                        labelStyle: TextStyle(
                          fontSize: 13,
                          color: sel ? Colors.white : AppColors.textPrimary,
                        ),
                        showCheckmark: false,
                        side: BorderSide(
                            color: sel ? AppColors.seed : AppColors.barLine),
                        backgroundColor: AppColors.cardBg,
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 日期 + 行程
          Card(
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Column(
                children: [
                  InkWell(
                    onTap: _pickDate,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_today_outlined,
                              size: 16, color: AppColors.textSecondary),
                          const SizedBox(width: 10),
                          Text(tr('日期'), style: const TextStyle(fontSize: 14)),
                          const Spacer(),
                          Text(round,
                              style: const TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textSecondary)),
                          const Icon(Icons.chevron_right,
                              size: 18, color: AppColors.textMuted),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.hairline),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.luggage_outlined,
                            size: 16, color: AppColors.textSecondary),
                        const SizedBox(width: 10),
                        Text(tr('所属行程'), style: const TextStyle(fontSize: 14)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButton<int>(
                            value: _tripSel,
                            isExpanded: true,
                            underline: const SizedBox.shrink(),
                            alignment: Alignment.centerRight,
                            style: const TextStyle(
                                fontSize: 13, color: AppColors.textPrimary),
                            items: options
                                .map((o) => DropdownMenuItem<int>(
                                      value: o.key,
                                      child: Text(o.value,
                                          textAlign: TextAlign.right,
                                          overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _tripSel = v);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 备注
          TextField(
            controller: _remarkCtl,
            maxLength: 60,
            decoration: InputDecoration(
              labelText: tr('备注（可选）'),
              hintText: tr('如 浦东机场往返 / 永利 3 晚'),
              counterText: '',
            ),
          ),
          const SizedBox(height: 20),

          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: _saving ? null : _save,
              child: Text(tr('保存'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
    );
  }
}

/// 日期显示小工具
class DateFormatHelper {
  static String monthDay(DateTime d) => '${d.month}/${d.day}';
}
