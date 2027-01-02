import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/i18n.dart';
import 'package:intl/intl.dart';
import '../models/poker_record.dart';
import '../providers/poker_provider.dart';
import '../providers/hand_history_provider.dart';
import '../theme/app_colors.dart';
import '../utils/venue_presets.dart';
import '../widgets/app_appbar.dart';
import '../widgets/app_chip.dart';
import 'hand_list_page.dart';

class RecordEditPage extends StatefulWidget {
  final PokerRecord? existingRecord;

  /// 新增模式下的预填时长（小时）——上桌计时下桌后自动带入（已扣除休息）
  final double? initialDuration;

  /// 上桌计时累计休息分钟数（>0 时进页提示「已扣除」，让数字可溯源）
  final int restMinutes;

  /// 打卡开始时间戳：保存新场次时把打卡期间记的牌谱挂到这条场次
  final int? sessionKey;

  const RecordEditPage({
    super.key,
    this.existingRecord,
    this.initialDuration,
    this.restMinutes = 0,
    this.sessionKey,
  });

  @override
  State<RecordEditPage> createState() => _RecordEditPageState();
}

class _RecordEditPageState extends State<RecordEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _durationController = TextEditingController();
  final _blindController = TextEditingController();
  final _remarkController = TextEditingController();
  final _locationTextController = TextEditingController();

  late DateTime _recordTime;
  String _selectedLocation = '';
  String _selectedCurrency = 'HKD';
  bool _isProfit = true;
  String _selectedBlind = '';
  bool _defaultsInitialized = false;
  bool _saving = false;
  String _selectedTableType = '';
  final _handNotesController = TextEditingController();
  int? _mood; // 0..4，null = 未评
  final Set<String> _moodTags = {};

  @override
  void initState() {
    super.initState();
    final record = widget.existingRecord;
    if (record != null) {
      _recordTime = record.recordTime;
      _selectedLocation = record.location;
      _selectedCurrency = record.currency;
      _isProfit = record.amount >= 0;
      _amountController.text = record.amount.abs().toStringAsFixed(0);
      _durationController.text = record.duration.toString();
      _selectedBlind = record.blindLevel;
      _blindController.text = record.blindLevel;
      _remarkController.text = record.remark ?? '';
      _selectedTableType = record.tableType ?? '';
      _handNotesController.text = record.handNotes ?? '';
      _mood = record.mood;
      _moodTags
        ..clear()
        ..addAll(record.moodTagList);
    } else {
      _recordTime = DateTime.now();
      _durationController.text = widget.initialDuration != null
          ? widget.initialDuration!.toStringAsFixed(1)
          : '3.0';
    }
    // 默认值初始化（等一帧确保 Provider 数据就绪）
    WidgetsBinding.instance.addPostFrameCallback((_) => _initDefaults());
    // 上桌计时带来的休息扣除提示（数字可溯源）
    if (record == null && widget.restMinutes > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text(tr('已扣除休息 {n} 分钟，时长按净工时预填', {'n': widget.restMinutes})),
          ),
        );
      });
    }
  }

  void _initDefaults() {
    if (!mounted || _defaultsInitialized) return;
    final provider = context.read<PokerProvider>();
    final locations = provider.locations;
    var changed = false;
    if (_selectedLocation.isEmpty && locations.isNotEmpty) {
      // 优先用上次选的地点，没有则默认威尼斯人
      final defaultLoc = provider.lastLocation.isNotEmpty
          ? provider.lastLocation
          : tr('威尼斯人 (Venetian)');
      _selectedLocation =
          locations.contains(defaultLoc) ? defaultLoc : locations.first;
      changed = true;
    }
    if (_selectedBlind.isEmpty) {
      // 优先记忆上次所用盲注（澳门常打 100/200 以上，固定回退 50/100 每次都要改）
      final remembered = provider.lastBlind;
      _selectedBlind =
          remembered.isNotEmpty ? remembered : PokerProvider.presetBlinds[0];
      changed = true;
    }
    if (_selectedTableType.isEmpty) {
      final remembered = provider.lastTableType;
      if (remembered.isNotEmpty &&
          PokerRecord.tableTypeOptions.contains(remembered)) {
        _selectedTableType = remembered;
      } else {
        _selectedTableType = PokerRecord.getDefaultTableType(_selectedLocation);
      }
      changed = true;
    }
    if (changed) {
      setState(() {});
    }
    _defaultsInitialized = true;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _durationController.dispose();
    _blindController.dispose();
    _remarkController.dispose();
    _handNotesController.dispose();
    _locationTextController.dispose();
    super.dispose();
  }

  Future<void> _selectDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _recordTime,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (date == null) return;

    if (!mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_recordTime),
    );

    // 取消时间选择：保留已选日期（用原时间），不丢日期
    final t = time ?? TimeOfDay.fromDateTime(_recordTime);
    setState(() {
      _recordTime = DateTime(
        date.year,
        date.month,
        date.day,
        t.hour,
        t.minute,
      );
    });
  }

  /// 选中候选/新增地点后的统一收尾：写库 + 选中 + 更新默认桌型
  Future<void> _applyNewLocation(String name) async {
    final provider = context.read<PokerProvider>();
    if (!provider.locations.contains(name)) {
      await provider.addLocation(name);
    }
    if (!mounted) return;
    setState(() {
      _selectedLocation = name;
      _selectedTableType = PokerRecord.getDefaultTableType(name);
    });
  }

  void _showAddLocationDialog() {
    _locationTextController.clear();
    final existing = context.read<PokerProvider>().locations.toSet();
    final suggestions =
        kMacauVenues.where((v) => !existing.contains(v)).toList();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('新增地点')),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (suggestions.isNotEmpty) ...[
                  Text(
                    tr('常用赌场'),
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final v in suggestions)
                        AppChip(v, onTap: () async {
                          await _applyNewLocation(v);
                          if (ctx.mounted) Navigator.pop(ctx);
                        }),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                Text(
                  tr('手动输入'),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _locationTextController,
                  decoration: InputDecoration(hintText: tr('输入赌场名称')),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () async {
              final name = _locationTextController.text.trim();
              if (name.isNotEmpty) {
                await _applyNewLocation(name);
              }
              _locationTextController.clear();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(tr('添加')),
          ),
        ],
      ),
    );
  }

  Future<void> _saveRecord() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selectedLocation.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('请选择场次地点'))),
      );
      return;
    }
    if (_selectedBlind.isEmpty && _blindController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('请选择或输入盲注级别'))),
      );
      return;
    }

    setState(() => _saving = true);
    final amount = double.tryParse(_amountController.text) ?? 0;
    final signedAmount = _isProfit ? amount : -amount;
    final duration = double.tryParse(_durationController.text) ?? 0;
    final blind = _blindController.text.trim().isEmpty
        ? _selectedBlind
        : _blindController.text.trim();

    final provider = context.read<PokerProvider>();
    final hhProvider = context.read<HandHistoryProvider>();
    final existing = widget.existingRecord;

    // 人民币金额快照：CNY 记录就是原值；HKD 记录按保存这一刻的汇率锁定，
    // 以后改汇率不动历史记录（行程结算的人民币口径也靠它）
    final double entryCnyAmount = _selectedCurrency == 'CNY'
        ? signedAmount
        : double.parse(
            (signedAmount * provider.exchangeRate).toStringAsFixed(2));

    final record = PokerRecord(
      id: existing?.id,
      recordTime: _recordTime,
      duration: duration,
      location: _selectedLocation,
      currency: _selectedCurrency,
      amount: signedAmount,
      cnyAmount: entryCnyAmount,
      blindLevel: blind,
      remark: _remarkController.text.trim().isEmpty
          ? null
          : _remarkController.text.trim(),
      tableType: _selectedTableType.isNotEmpty ? _selectedTableType : null,
      handNotes: _handNotesController.text.trim().isEmpty
          ? null
          : _handNotesController.text.trim(),
      // 编辑时必须保留原行程归属：漏传会让 trip_id 被写成 null，记录被踢出行程
      tripId: existing?.tripId,
      mood: _mood,
      moodTags: _moodTags.isEmpty ? null : _moodTags.join(','),
    );

    try {
      if (existing == null) {
        final newId = await provider.addRecord(record);
        // 以下副作用失败不回滚已保存的记录（避免「提示失败但其实已入库」）
        try {
          if (widget.sessionKey != null) {
            await hhProvider.linkSession(widget.sessionKey!, newId);
            await provider.loadRecords();
          }
        } catch (_) {}
        try {
          // 记住本次选的地点，下次新增默认用这个
          await provider.setLastLocation(record.location);
          await provider.setLastBlind(record.blindLevel);
          if (_selectedTableType.isNotEmpty) {
            await provider.setLastTableType(_selectedTableType);
          }
        } catch (_) {}
      } else {
        await provider.updateRecord(record);
      }
    } catch (e) {
      // 保存失败必须让用户看到，不能静默失败
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('保存失败：{e}', {'e': e}))),
        );
      }
      return;
    }

    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PokerProvider>();
    final locations = [...provider.locations];
    if (_selectedLocation.isNotEmpty &&
        !locations.contains(_selectedLocation)) {
      locations.add(_selectedLocation);
    }
    final blindItems = [...PokerProvider.presetBlinds];
    if (_selectedBlind.isNotEmpty && !blindItems.contains(_selectedBlind)) {
      blindItems.add(_selectedBlind);
    }

    return Scaffold(
      appBar: AppAppBar(
        title: widget.existingRecord == null ? tr('新增记账') : tr('编辑记录'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 记账时间
            _buildSectionTitle(tr('记账时间')),
            InkWell(
              onTap: _selectDateTime,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: BoxDecoration(
                  color: AppColors.cardBg,
                  border:
                      Border.all(color: Theme.of(context).colorScheme.outline),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      DateFormat('yyyy-MM-dd HH:mm').format(_recordTime),
                      style: const TextStyle(fontSize: 16),
                    ),
                    const Icon(Icons.edit_calendar_outlined, size: 20),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 对局时长
            _buildSectionTitle(tr('对局时长（小时）')),
            TextFormField(
              controller: _durationController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                hintText: tr('例如 3.5'),
                border: OutlineInputBorder(),
                suffixText: tr('小时'),
              ),
              validator: (v) {
                if (v == null || v.isEmpty) return tr('请输入时长');
                final d = double.tryParse(v);
                if (d == null || !d.isFinite) return tr('请输入有效数字');
                if (d <= 0) return tr('时长必须大于 0');
                if (d > 24) return tr('时长不能超过 24 小时');
                return null;
              },
            ),
            const SizedBox(height: 16),

            // 场次地点
            _buildSectionTitle(tr('场次地点')),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedLocation.isEmpty ? null : _selectedLocation,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                    ),
                    items: locations.map((loc) {
                      return DropdownMenuItem(value: loc, child: Text(loc));
                    }).toList(),
                    onChanged: (v) {
                      setState(() {
                        _selectedLocation = v ?? '';
                        // 切换地点时自动更新默认桌型
                        if (_selectedLocation.isNotEmpty) {
                          _selectedTableType = PokerRecord.getDefaultTableType(
                              _selectedLocation);
                        }
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: _showAddLocationDialog,
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: tr('新增地点'),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 币种选择
            _buildSectionTitle(tr('币种')),
            _buildPillSegment(
              leftLabel: tr('港币 HKD'),
              rightLabel: tr('人民币 CNY'),
              leftSelected: _selectedCurrency == 'HKD',
              rightSelected: _selectedCurrency == 'CNY',
              onLeft: () => setState(() => _selectedCurrency = 'HKD'),
              onRight: () => setState(() => _selectedCurrency = 'CNY'),
              fillColor: AppColors.seed,
            ),
            const SizedBox(height: 8),

            // 输赢状态
            _buildSectionTitle(tr('输赢状态')),
            _buildPillSegment(
              leftLabel: tr('盈利'),
              rightLabel: tr('亏损'),
              leftSelected: _isProfit,
              rightSelected: !_isProfit,
              onLeft: () => setState(() => _isProfit = true),
              onRight: () => setState(() => _isProfit = false),
              fillColor: AppColors.win,
              rightFillColor: AppColors.loss,
            ),
            const SizedBox(height: 8),

            // 盈亏金额
            _buildSectionTitle(tr('盈亏金额')),
            TextFormField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              style: TextStyle(
                color: _isProfit ? AppColors.win : AppColors.loss,
                fontWeight: FontWeight.w600,
                fontSize: 18,
              ),
              decoration: InputDecoration(
                hintText: tr('输入金额'),
                border: const OutlineInputBorder(),
                prefixText: _isProfit ? '+ ' : '- ',
                prefixStyle: TextStyle(
                  color: _isProfit ? AppColors.win : AppColors.loss,
                  fontWeight: FontWeight.w600,
                ),
                suffixText: _selectedCurrency == 'HKD' ? 'HKD' : 'CNY',
              ),
              onChanged: (_) => setState(() {}),
              validator: (v) {
                if (v == null || v.isEmpty) return tr('请输入金额');
                final a = double.tryParse(v.trim());
                if (a == null || !a.isFinite) return tr('请输入有效数字');
                if (a <= 0) return tr('金额必须大于 0（输赢用上面的按钮切换）');
                return null;
              },
            ),
            const SizedBox(height: 8),
            // 换算显示
            _buildConvertedAmount(provider.exchangeRate),
            const SizedBox(height: 16),

            // 盲注级别
            _buildSectionTitle(tr('盲注级别（必填）')),
            DropdownButtonFormField<String>(
              value:
                  blindItems.contains(_selectedBlind) ? _selectedBlind : null,
              isExpanded: true,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              ),
              items: blindItems.map((b) {
                return DropdownMenuItem(value: b, child: Text(b));
              }).toList(),
              onChanged: (v) {
                setState(() {
                  _selectedBlind = v ?? '';
                  _blindController.text = v ?? '';
                });
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _blindController,
              decoration: InputDecoration(
                hintText: tr('或手动输入自定义盲注，如 25/50'),
                isDense: true,
                filled: true,
                fillColor: AppColors.surfaceTint,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.hairline),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.hairline),
                ),
              ),
              onChanged: (v) => setState(() => _selectedBlind = v.trim()),
            ),
            const SizedBox(height: 16),

            // 备注
            _buildSectionTitle(tr('备注（选填）')),
            TextFormField(
              controller: _remarkController,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: tr('记录额外信息...'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),

            // 这场状态（选填）：5 档自评 + 事件标签（点档位才展开标签，不点=跳过）
            _buildSectionTitle(tr('这场状态（选填）')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < PokerRecord.moodLabels.length; i++)
                  AppChip(
                    tr(PokerRecord.moodLabels[i]),
                    selected: _mood == i,
                    danger: i >= 3,
                    onTap: () => setState(() => _mood = _mood == i ? null : i),
                  ),
              ],
            ),
            if (_mood != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in PokerRecord.moodTagOptions)
                    AppChip(
                      tr(tag),
                      selected: _moodTags.contains(tag),
                      onTap: () => setState(() {
                        if (!_moodTags.remove(tag)) _moodTags.add(tag);
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),

            // 牌局详情（折叠面板）
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: AppColors.barLine),
              ),
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                tilePadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                title: Text(
                  tr('牌局详情（选填）'),
                  style:
                      TextStyle(fontSize: 14, color: AppColors.textSecondary),
                ),
                leading: const Icon(Icons.sports_esports_outlined,
                    size: 20, color: AppColors.textMuted),
                children: [
                  // 桌型
                  _buildSectionTitle(tr('桌型')),
                  DropdownButtonFormField<String>(
                    value:
                        _selectedTableType.isEmpty ? null : _selectedTableType,
                    isDense: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    items: PokerRecord.tableTypeOptions.map((t) {
                      return DropdownMenuItem(value: t, child: Text(tr(t)));
                    }).toList(),
                    onChanged: (v) =>
                        setState(() => _selectedTableType = v ?? ''),
                  ),
                  const SizedBox(height: 12),
                  // 牌谱备注
                  _buildSectionTitle(tr('本局关键手牌 / 牌谱')),
                  TextFormField(
                    controller: _handNotesController,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: tr('记录本局关键手牌、操作思路...'),
                      helperText: tr('本场记了手牌牌谱时，这里会自动生成文字牌谱（每次牌谱变动会重写）'),
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.all(12),
                      hintStyle:
                          TextStyle(fontSize: 13, color: AppColors.placeholder),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildHandHistoryRow(),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // 保存按钮
            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: _saving ? null : _saveRecord,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.seed,
                  foregroundColor: Colors.white,
                ),
                child: Text(
                  _saving
                      ? tr('保存中…')
                      : (widget.existingRecord == null
                          ? tr('保存记录')
                          : tr('更新记录')),
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ),

            // 删除按钮（编辑模式）
            if (widget.existingRecord != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: () async {
                    final rec = widget.existingRecord!;
                    final linkedHands = context
                        .read<HandHistoryProvider>()
                        .forRecord(rec.id!)
                        .length;
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(tr('确认删除')),
                        content: Text(linkedHands > 0
                            ? tr(
                                '删除后无法恢复，确定要删除这条记录吗？\n该场的 {linkedHands} 手牌谱会保留，转入「全部牌谱」。',
                                {'linkedHands': linkedHands})
                            : tr('删除后无法恢复，确定要删除这条记录吗？')),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(tr('取消')),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(tr('删除'),
                                style: TextStyle(color: AppColors.loss)),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true && rec.id != null) {
                      if (!mounted) return;
                      await context.read<PokerProvider>().deleteRecord(rec.id!);
                      if (mounted) Navigator.pop(context);
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.loss,
                    side: const BorderSide(color: AppColors.loss),
                  ),
                  child: Text(tr('删除记录')),
                ),
              ),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  /// 牌谱入口（已保存的场次才能挂牌谱）：查看本场牌谱 / 补录一手
  Widget _buildHandHistoryRow() {
    final rec = widget.existingRecord;
    if (rec?.id == null) return const SizedBox.shrink();
    final hands = context.watch<HandHistoryProvider>();
    final list = hands.forRecord(rec!.id!);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: AppColors.barLine),
      ),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        leading:
            const Icon(Icons.style_outlined, size: 20, color: AppColors.mint),
        title: Text(tr('手牌牌谱（图）'), style: TextStyle(fontSize: 13)),
        subtitle: Text(
          list.isEmpty
              ? tr('点这里补录本场的手牌牌谱')
              : tr('已记 {n} 手 · 点击查看 / 补录', {'n': list.length}),
          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
        ),
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  HandListPage(recordId: rec.id!, title: tr('本场牌谱')),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  /// 药丸形分段选择器（选中态语义色填充）
  Widget _buildPillSegment({
    required String leftLabel,
    required String rightLabel,
    required bool leftSelected,
    required bool rightSelected,
    required VoidCallback onLeft,
    required VoidCallback onRight,
    required Color fillColor,
    Color? rightFillColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceTint,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildPill(leftLabel, leftSelected, fillColor, onLeft),
          ),
          Expanded(
            child: _buildPill(rightLabel, rightSelected,
                rightFillColor ?? fillColor, onRight),
          ),
        ],
      ),
    );
  }

  Widget _buildPill(
      String label, bool selected, Color fill, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? fill : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected
                ? (fill.computeLuminance() > 0.30
                    ? const Color(0xFF04150E)
                    : Colors.white)
                : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildConvertedAmount(double rate) {
    final amount = double.tryParse(_amountController.text) ?? 0;
    final signedAmount = _isProfit ? amount : -amount;
    String convertedText;

    if (_selectedCurrency == 'HKD') {
      final cny = PokerRecord.convertAmount(signedAmount, 'HKD', 'CNY', rate);
      convertedText = '≈ ${cny.toStringAsFixed(2)} CNY';
    } else {
      final hkd = PokerRecord.convertAmount(signedAmount, 'CNY', 'HKD', rate);
      convertedText = '≈ ${hkd.toStringAsFixed(2)} HKD';
    }

    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        convertedText,
        style: TextStyle(
          fontSize: 13,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}
