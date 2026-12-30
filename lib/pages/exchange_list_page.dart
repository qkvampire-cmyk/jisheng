import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/i18n.dart';
import 'package:intl/intl.dart';
import '../models/exchange_record.dart';
import '../providers/exchange_provider.dart';
import '../providers/poker_provider.dart';
import '../models/time_range.dart';
import '../theme/app_colors.dart';
import '../widgets/app_appbar.dart';

class ExchangeListPage extends StatefulWidget {
  const ExchangeListPage({super.key});

  @override
  State<ExchangeListPage> createState() => _ExchangeListPageState();
}

class _ExchangeListPageState extends State<ExchangeListPage> {
  TimeRangeSelection _timeRange = const TimeRangeSelection();

  List<ExchangeRecord> get _filteredRecords {
    final provider = context.read<ExchangeProvider>();
    final now = DateTime.now();
    switch (_timeRange.type) {
      case TimeRangeType.all:
        return provider.records;
      case TimeRangeType.thisMonth:
        return provider.records
            .where((r) =>
                r.createTime.year == now.year &&
                r.createTime.month == now.month)
            .toList();
      case TimeRangeType.thisYear:
        return provider.records
            .where((r) => r.createTime.year == now.year)
            .toList();
      case TimeRangeType.last7Days:
        {
          final cutoff = now.subtract(const Duration(days: 7));
          return provider.records
              .where((r) => r.createTime.isAfter(cutoff))
              .toList();
        }
      case TimeRangeType.last30Days:
        {
          final cutoff = now.subtract(const Duration(days: 30));
          return provider.records
              .where((r) => r.createTime.isAfter(cutoff))
              .toList();
        }
      case TimeRangeType.custom:
        {
          if (_timeRange.customStart == null || _timeRange.customEnd == null) {
            return provider.records;
          }
          return provider.records
              .where((r) =>
                  !r.createTime.isBefore(_timeRange.customStart!) &&
                  r.createTime.isBefore(
                      _timeRange.customEnd!.add(const Duration(days: 1))))
              .toList();
        }
      case TimeRangeType.trip:
        return provider.records; // 兑换流水无行程概念，不过滤
    }
  }

  Future<void> _showEditDialog({ExchangeRecord? existing}) async {
    final result = await showDialog<ExchangeRecord>(
      context: context,
      builder: (ctx) => _ExchangeRecordDialog(existing: existing),
    );
    if (result == null || !mounted) return;
    final provider = context.read<ExchangeProvider>();
    if (existing == null) {
      await provider.addRecord(result);
    } else {
      await provider.updateRecord(result);
    }
  }

  Future<void> _confirmDelete(ExchangeRecord record) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('确认删除')),
        content: Text(tr('删除后无法恢复，确定要删除这条兑换记录吗？')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('删除'), style: TextStyle(color: AppColors.loss)),
          ),
        ],
      ),
    );
    if (confirm == true && record.id != null && mounted) {
      await context.read<ExchangeProvider>().deleteRecord(record.id!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ExchangeProvider>();
    final records = _filteredRecords;

    return Scaffold(
      appBar: AppAppBar(title: tr('港币存取兑换记录')),
      body: Column(
        children: [
          _buildFilterBar(),
          Expanded(
            child: provider.isLoading
                ? const Center(child: CircularProgressIndicator())
                : records.isEmpty
                    ? _buildEmptyState()
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                        itemCount: records.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          return _ExchangeCard(
                            record: records[index],
                            onTap: () =>
                                _showEditDialog(existing: records[index]),
                            onLongPress: () => _confirmDelete(records[index]),
                          );
                        },
                      ),
          ),
          if (records.isNotEmpty) _buildBottomSummary(provider, records),
        ],
      ),
      floatingActionButton: SizedBox(
        width: 46,
        height: 46,
        child: FloatingActionButton(
          onPressed: () => _showEditDialog(),
          child: const Icon(Icons.add, size: 22),
        ),
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(color: AppColors.surfaceTint),
      child: Row(
        children: [
          Text(tr('筛选：'), style: TextStyle(fontSize: 13)),
          SizedBox(width: 6),
          Expanded(
            child: DropdownButtonFormField<String>(
              value: _timeRange.type.name,
              isDense: true,
              decoration: const InputDecoration(
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                DropdownMenuItem(value: 'all', child: Text(tr('全部数据'))),
                DropdownMenuItem(value: 'thisMonth', child: Text(tr('本月'))),
                DropdownMenuItem(value: 'last7Days', child: Text(tr('近7天'))),
                DropdownMenuItem(value: 'last30Days', child: Text(tr('近30天'))),
                DropdownMenuItem(value: 'custom', child: Text(tr('自定义'))),
              ],
              onChanged: (v) async {
                if (v == 'custom') {
                  final picked = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now().add(const Duration(days: 1)),
                    initialDateRange:
                        (_timeRange.type == TimeRangeType.custom &&
                                _timeRange.customStart != null &&
                                _timeRange.customEnd != null)
                            ? DateTimeRange(
                                start: _timeRange.customStart!,
                                end: _timeRange.customEnd!)
                            : null,
                  );
                  if (picked != null) {
                    setState(() {
                      _timeRange = TimeRangeSelection(
                        type: TimeRangeType.custom,
                        customStart: picked.start,
                        customEnd: picked.end,
                      );
                    });
                  }
                  return;
                }
                final type =
                    TimeRangeType.values.firstWhere((t) => t.name == v!);
                setState(() => _timeRange = TimeRangeSelection(type: type));
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.swap_horiz, size: 64, color: AppColors.emptyIcon),
          const SizedBox(height: 16),
          Text(tr('暂无兑换记录'),
              style: TextStyle(color: AppColors.textSecondary, fontSize: 16)),
          const SizedBox(height: 8),
          Text(tr('点击右下角 + 号添加记录'),
              style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _buildBottomSummary(
      ExchangeProvider provider, List<ExchangeRecord> records) {
    final outRecords = records
        .where((r) => r.direction == ExchangeDirection.hkdToCny)
        .toList();
    final inRecords = records
        .where((r) => r.direction == ExchangeDirection.cnyToHkd)
        .toList();

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: const BoxDecoration(
        color: AppColors.surfaceTint,
        border: Border(top: BorderSide(color: AppColors.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (outRecords.isNotEmpty)
            _buildSummaryBlock(provider, outRecords, true),
          if (outRecords.isNotEmpty && inRecords.isNotEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Divider(height: 1, color: AppColors.barLine),
            ),
          if (inRecords.isNotEmpty)
            _buildSummaryBlock(provider, inRecords, false),
        ],
      ),
    );
  }

  /// 单一方向的汇总块（两个方向分开统计，平均汇率不能混算）
  Widget _buildSummaryBlock(
      ExchangeProvider provider, List<ExchangeRecord> list, bool hkdToCny) {
    final totalHkd = provider.totalHkd(list);
    final totalCny = provider.totalCny(list);
    final totalFee = provider.totalFee(list);
    final avgRate = provider.averageRate(list);
    final pending = hkdToCny ? provider.pendingCount(list) : 0;

    final head = hkdToCny
        ? tr('港币→人民币  {n} 笔    取现 {v} HKD',
            {'n': list.length, 'v': _fmt(totalHkd)})
        : tr('人民币→港币  {n} 笔    付出 {v} CNY',
            {'n': list.length, 'v': _fmt(totalCny, decimals: 2)});
    final feeTxt = totalFee > 0
        ? tr('    手续费 {v} {c}', {
            'v': _fmt(totalFee),
            'c': hkdToCny ? 'HKD' : 'CNY',
          })
        : '';
    final amountLine = hkdToCny
        ? tr('到账 {v} CNY', {'v': _fmt(totalCny, decimals: 2)})
        : tr('收到 {v} HKD', {'v': _fmt(totalHkd)});
    // 汇率好坏随方向翻转，以设置里的基准汇率为参照：
    // 港币→人民币 换到的 CNY ≥ 基准算换得好；人民币→港币 付出的 CNY ≤ 基准算换得省
    final baseRate = context.read<PokerProvider>().exchangeRate;
    final rateGood = hkdToCny ? avgRate >= baseRate : avgRate <= baseRate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$head$feeTxt',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 12,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(amountLine,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textPrimary)),
            if (avgRate > 0)
              Text(
                tr('平均汇率  {v}', {'v': avgRate.toStringAsFixed(4)}),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: rateGood ? AppColors.win : AppColors.loss,
                ),
              ),
            if (pending > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.warnBg,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: AppColors.warnBorder),
                ),
                child: Text(
                  tr('{n} 笔待结汇', {'n': pending}),
                  style: const TextStyle(fontSize: 11, color: AppColors.warn),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// 千分位格式化
String _fmt(double value, {int decimals = 0}) {
  final fmt = NumberFormat(decimals == 0 ? '#,##0' : '#,##0.${'0' * decimals}');
  return fmt.format(value);
}

// ========== 单条记录卡片 ==========

class _ExchangeCard extends StatelessWidget {
  final ExchangeRecord record;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ExchangeCard({
    required this.record,
    required this.onTap,
    required this.onLongPress,
  });

  /// 方向小标签（浅灰，不抢金额）
  Widget _directionTag(ExchangeDirection d) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: AppColors.surfaceTint,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        d.label,
        style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPending =
        record.direction == ExchangeDirection.hkdToCny && record.bankCny == 0;
    // 汇率好坏随方向翻转，以设置里的基准汇率为参照
    final baseRate = context.read<PokerProvider>().exchangeRate;
    final rateGood = record.direction == ExchangeDirection.cnyToHkd
        ? record.actualRate <= baseRate
        : record.actualRate >= baseRate;

    return Card(
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 左侧：时间 + 备注 + 汇率/待结汇
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat('yyyy-MM-dd HH:mm').format(record.createTime),
                      style: TextStyle(
                          fontSize: 13, color: AppColors.textSecondary),
                    ),
                    if (record.remark != null && record.remark!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          record.remark!,
                          style: TextStyle(
                              fontSize: 12, color: AppColors.textMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _directionTag(record.direction),
                        if (isPending)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.warnBg,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: AppColors.warnBorder),
                            ),
                            child: Text(
                              tr('待结汇'),
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.warn,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          )
                        else ...[
                          Text(tr('汇率 '),
                              style: TextStyle(
                                  fontSize: 11, color: AppColors.textMuted)),
                          Text(
                            record.actualRate.toStringAsFixed(4),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: rateGood ? AppColors.win : AppColors.loss,
                            ),
                          ),
                          if (record.fee > 0)
                            Text(
                              tr('手续费 {v} {c}', {
                                'v': _fmt(record.fee),
                                'c': record.feeCurrency,
                              }),
                              style: TextStyle(
                                  fontSize: 11, color: AppColors.textMuted),
                            ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // 右侧：金额
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${_fmt(record.hkdCash)} HKD',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      fontFeatures: AppColors.tabular,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (!isPending)
                    Text(
                      record.direction == ExchangeDirection.cnyToHkd
                          ? tr('付 {v} CNY',
                              {'v': _fmt(record.bankCny, decimals: 2)})
                          : '${_fmt(record.bankCny, decimals: 2)} CNY',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: record.direction == ExchangeDirection.cnyToHkd
                            ? AppColors.textSecondary
                            : AppColors.win,
                        fontFeatures: AppColors.tabular,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ========== 新增/编辑弹窗 ==========

class _ExchangeRecordDialog extends StatefulWidget {
  final ExchangeRecord? existing;
  const _ExchangeRecordDialog({this.existing});

  @override
  State<_ExchangeRecordDialog> createState() => _ExchangeRecordDialogState();
}

class _ExchangeRecordDialogState extends State<_ExchangeRecordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _hkdController = TextEditingController();
  final _cnyController = TextEditingController();
  final _rateController = TextEditingController();
  final _feeController = TextEditingController();
  final _remarkController = TextEditingController();

  late DateTime _operationTime;
  bool _manualRate = false;
  bool _isEditing = false;
  ExchangeDirection _direction = ExchangeDirection.hkdToCny;

  bool get _isCnyToHkd => _direction == ExchangeDirection.cnyToHkd;

  @override
  void initState() {
    super.initState();
    final r = widget.existing;
    if (r != null) {
      _isEditing = true;
      _direction = r.direction;
      _operationTime = r.createTime;
      _hkdController.text = r.hkdCash.toStringAsFixed(0);
      _cnyController.text = r.bankCny > 0 ? r.bankCny.toStringAsFixed(2) : '';
      _rateController.text =
          r.actualRate > 0 ? r.actualRate.toStringAsFixed(4) : '';
      _feeController.text = r.fee > 0 ? r.fee.toStringAsFixed(0) : '';
      _remarkController.text = r.remark ?? '';
      // 待结汇记录（汇率 = 0）保持自动模式：补填到账金额后汇率自动重算
      _manualRate = r.actualRate > 0;
    } else {
      _operationTime = DateTime.now();
      _feeController.text = '';
    }
  }

  @override
  void dispose() {
    _hkdController.dispose();
    _cnyController.dispose();
    _rateController.dispose();
    _feeController.dispose();
    _remarkController.dispose();
    super.dispose();
  }

  void _autoCalcRate() {
    if (_manualRate) return;
    final hkd = double.tryParse(_hkdController.text) ?? 0;
    final cny = double.tryParse(_cnyController.text) ?? 0;
    if (hkd > 0 && cny > 0) {
      _rateController.text = (cny / hkd).toStringAsFixed(4);
    } else {
      _rateController.text = '';
    }
  }

  Future<void> _selectDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _operationTime,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_operationTime),
    );
    // 取消时间选择：保留已选日期（沿用原时间）
    final t = time ?? TimeOfDay.fromDateTime(_operationTime);
    setState(() {
      _operationTime =
          DateTime(date.year, date.month, date.day, t.hour, t.minute);
    });
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;

    final hkd = double.tryParse(_hkdController.text) ?? 0;
    final cny = double.tryParse(_cnyController.text) ?? 0;
    final rate = double.tryParse(_rateController.text) ?? 0;
    final fee = double.tryParse(_feeController.text) ?? 0;

    if (cny > 0 && rate <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('到账金额 > 0 时汇率必须大于 0'))),
      );
      return;
    }

    final record = ExchangeRecord(
      id: widget.existing?.id,
      direction: _direction,
      createTime: _operationTime,
      hkdCash: hkd,
      bankCny: cny,
      actualRate: rate,
      fee: fee,
      remark: _remarkController.text.trim().isEmpty
          ? null
          : _remarkController.text.trim(),
    );

    Navigator.pop(context, record);
  }

  @override
  Widget build(BuildContext context) {
    final isNew = !_isEditing;
    return AlertDialog(
      title: Text(isNew ? tr('新增兑换记录') : tr('编辑兑换记录')),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 兑换方向
              _fieldLabel(tr('兑换方向')),
              _buildPillSegment(
                leftLabel: tr('港币→人民币'),
                rightLabel: tr('人民币→港币'),
                leftSelected: !_isCnyToHkd,
                rightSelected: _isCnyToHkd,
                onLeft: () => _switchDirection(ExchangeDirection.hkdToCny),
                onRight: () => _switchDirection(ExchangeDirection.cnyToHkd),
              ),
              const SizedBox(height: 14),

              // 操作时间
              _fieldLabel(tr('操作时间')),
              InkWell(
                onTap: _selectDateTime,
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                  decoration: BoxDecoration(
                    color: AppColors.cardBg,
                    border: Border.all(
                        color: Theme.of(context).colorScheme.outline),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        DateFormat('yyyy-MM-dd HH:mm').format(_operationTime),
                        style: const TextStyle(fontSize: 14),
                      ),
                      const Icon(Icons.edit_calendar_outlined, size: 18),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // 港币金额（方向决定是换出还是收到）
              _fieldLabel(_isCnyToHkd ? tr('收到港币（必填）') : tr('换出港币（必填）')),
              TextFormField(
                controller: _hkdController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  hintText: tr('输入港币金额'),
                  suffixText: 'HKD',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => _autoCalcRate(),
                validator: (v) {
                  if (v == null || v.isEmpty) return tr('请输入金额');
                  final n = double.tryParse(v);
                  if (n == null || n <= 0) return tr('请输入正数');
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // 人民币金额（港币→人民币时选填，留空为待结汇；反向必填）
              _fieldLabel(_isCnyToHkd ? tr('付出人民币（必填）') : tr('银行卡到账人民币（选填）')),
              TextFormField(
                controller: _cnyController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: _isCnyToHkd ? tr('输入人民币金额') : tr('留空为待结汇'),
                  suffixText: 'CNY',
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => _autoCalcRate(),
                validator: (v) {
                  if (!_isCnyToHkd) return null; // 结汇方向可留空（待结汇）
                  if (v == null || v.isEmpty) return tr('请输入金额');
                  final n = double.tryParse(v);
                  if (n == null || n <= 0) return tr('请输入正数');
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // 实际汇率
              _fieldLabel(tr('本次实际汇率')),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _rateController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        hintText: tr('自动计算'),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      readOnly: !_manualRate,
                      style: TextStyle(
                        color: _manualRate
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      setState(() => _manualRate = !_manualRate);
                      if (!_manualRate) _autoCalcRate();
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                    ),
                    child: Text(
                      _manualRate ? tr('自动') : tr('手动'),
                      style: TextStyle(fontSize: 12, color: AppColors.mint),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 手续费
              _fieldLabel(_isCnyToHkd ? tr('手续费（默认0）') : tr('取现手续费（默认0）')),
              TextFormField(
                controller: _feeController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  hintText: '0',
                  suffixText: _isCnyToHkd ? 'CNY' : 'HKD',
                  border: const OutlineInputBorder(),
                ),
                validator: (v) {
                  if (v != null && v.isNotEmpty) {
                    final n = double.tryParse(v);
                    if (n == null || n < 0) return tr('请输入有效数字');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // 备注
              _fieldLabel(tr('备注（选填）')),
              TextFormField(
                controller: _remarkController,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: _isCnyToHkd ? tr('例：找换店人民币换港币') : tr('例：威尼斯人ATM取现'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        ElevatedButton(
          onPressed: _save,
          child: Text(isNew ? tr('保存') : tr('更新')),
        ),
      ],
    );
  }

  /// 切换方向：标签/校验跟着变；汇率自动模式下按新方向重算
  void _switchDirection(ExchangeDirection d) {
    if (_direction == d) return;
    setState(() {
      _direction = d;
      if (!_manualRate) _autoCalcRate();
    });
  }

  /// 药丸形分段选择器（与记账页币种/输赢选择器同款）
  Widget _buildPillSegment({
    required String leftLabel,
    required String rightLabel,
    required bool leftSelected,
    required bool rightSelected,
    required VoidCallback onLeft,
    required VoidCallback onRight,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceTint,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(child: _buildPill(leftLabel, leftSelected, onLeft)),
          Expanded(child: _buildPill(rightLabel, rightSelected, onRight)),
        ],
      ),
    );
  }

  Widget _buildPill(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.seed : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? Colors.white : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary),
      ),
    );
  }
}
