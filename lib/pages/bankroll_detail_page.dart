import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/bankroll_provider.dart';
import '../providers/exchange_provider.dart';
import '../providers/poker_provider.dart';
import '../theme/app_colors.dart';
import '../utils/bankroll_calculator.dart';
import '../widgets/app_appbar.dart';

/// 资金 BR 明细页：当前 BR + 构成 + 变动流水 + 重设
class BankrollDetailPage extends StatelessWidget {
  const BankrollDetailPage({super.key});

  @override
  Widget build(BuildContext context) {
    final br = context.watch<BankrollProvider>();
    final poker = context.watch<PokerProvider>();
    final ex = context.watch<ExchangeProvider>();
    final snap = computeBankroll(
      anchorValue: br.anchorValue,
      anchorTime: br.anchorTime,
      records: poker.records,
      exchanges: ex.records,
      exchangeRate: poker.exchangeRate,
    );

    return Scaffold(
      appBar: const AppAppBar(title: '资金 BR'),
      body: !br.isLoaded
          ? const Center(child: CircularProgressIndicator())
          : snap.isSet
              ? _buildContent(context, snap)
              : _buildNotSet(context),
    );
  }

  String _signed(double v) =>
      '${v >= 0 ? '+' : '-'}${v.abs().toStringAsFixed(0)}';

  Widget _buildContent(BuildContext context, BankrollSnapshot snap) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildHeroCard(snap),
        const SizedBox(height: 12),
        _buildBreakdownCard(snap),
        const SizedBox(height: 12),
        _buildEntriesCard(snap),
        const SizedBox(height: 16),
        SizedBox(
          height: 44,
          child: OutlinedButton.icon(
            onPressed: () => _showAnchorDialog(context, snap),
            icon: const Icon(Icons.tune, size: 18),
            label: const Text('重设 BR'),
          ),
        ),
        const SizedBox(height: 8),
        const Center(
          child: Text(
            'BR = 基准 + 之后场次盈亏 + 之后港币存取，删改记录自动重算',
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ),
        if (snap.skippedSessionCount > 0 || snap.skippedExchangeCount > 0) ...[
          const SizedBox(height: 4),
          Center(
            child: Text(
              '基准之前还有 ${snap.skippedSessionCount} 场 / ${snap.skippedExchangeCount} 笔兑换未计入（基准值本身已包含）',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildHeroCard(BankrollSnapshot snap) {
    final delta = snap.current - snap.anchorValue;
    final deltaColor = delta >= 0 ? AppColors.win : AppColors.loss;
    final anchorStr =
        DateFormat('yyyy-MM-dd HH:mm').format(snap.anchorTime!);

    return Card(
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: AppColors.heroGradient),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '资金 BR (HKD)',
                  style: TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 6),
                Text(
                  snap.current.toStringAsFixed(0),
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontFeatures: AppColors.tabular,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '${_signed(delta)} 较基准',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: deltaColor,
                    fontFeatures: AppColors.tabular,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  height: 1,
                  color: Colors.black.withValues(alpha: 0.1),
                ),
                const SizedBox(height: 10),
                Text(
                  '基准 $anchorStr 设定 · 之后 ${snap.sessionCount} 场 / ${snap.exchangeCount} 笔存取',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownCard(BankrollSnapshot snap) {
    return Card(
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'BR 构成',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            _row('基准 BR', snap.anchorValue.toStringAsFixed(0)),
            const SizedBox(height: 8),
            _row('场次盈亏（${snap.sessionCount} 场）',
                _signed(snap.sessionNet),
                color: snap.sessionNet >= 0 ? AppColors.win : AppColors.loss),
            const SizedBox(height: 8),
            _row('港币存取（${snap.exchangeCount} 笔）',
                _signed(snap.exchangeNet),
                color: snap.exchangeNet >= 0 ? AppColors.win : AppColors.loss),
            const SizedBox(height: 10),
            Divider(height: 1, color: AppColors.hairline),
            const SizedBox(height: 10),
            _row('当前 BR', snap.current.toStringAsFixed(0), bold: true),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value, {Color? color, bool bold = false}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: bold ? AppColors.textPrimary : AppColors.textSecondary,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
            color: color ?? AppColors.textPrimary,
            fontFeatures: AppColors.tabular,
          ),
        ),
      ],
    );
  }

  Widget _buildEntriesCard(BankrollSnapshot snap) {
    return Card(
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '变动明细',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            if (snap.entries.isEmpty)
              Text(
                '基准之后还没有场次或存取记录',
                style:
                    TextStyle(fontSize: 13, color: AppColors.textMuted),
              )
            else
              for (var i = 0; i < snap.entries.length; i++) ...[
                if (i > 0)
                  Divider(height: 18, color: AppColors.hairline),
                _entryRow(snap.entries[i]),
              ],
          ],
        ),
      ),
    );
  }

  Widget _entryRow(BankrollEntry e) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                DateFormat('M/d HH:mm').format(e.time),
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 2),
              Text(
                e.title,
                style: const TextStyle(fontSize: 13),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          _signed(e.delta),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: e.delta >= 0 ? AppColors.win : AppColors.loss,
            fontFeatures: AppColors.tabular,
          ),
        ),
      ],
    );
  }

  Widget _buildNotSet(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.account_balance_wallet_outlined,
                size: 64, color: AppColors.emptyIcon),
            const SizedBox(height: 16),
            const Text('还没有设置资金 BR',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 16)),
            const SizedBox(height: 8),
            const Text(
              '输入你当前的港币 BR，之后每次记账、存取港币都会自动跟着变',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 44,
              child: ElevatedButton(
                onPressed: () =>
                    _showAnchorDialog(context, BankrollSnapshot.empty),
                child: const Text('设置 BR'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAnchorDialog(
      BuildContext context, BankrollSnapshot snap) async {
    final provider = context.read<BankrollProvider>();
    final value = await showDialog<double>(
      context: context,
      builder: (_) => _AnchorDialog(
        isReset: snap.isSet,
        initialValue: snap.isSet ? snap.current : null,
      ),
    );
    if (value == null) return;
    await provider.setAnchor(value: value);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '资金 BR 已${snap.isSet ? '重设' : '设置'}为 ${value.toStringAsFixed(0)} HKD'),
        ),
      );
    }
  }
}

/// 设置 / 重设 BR 的输入弹窗
class _AnchorDialog extends StatefulWidget {
  final bool isReset;
  final double? initialValue;

  const _AnchorDialog({required this.isReset, this.initialValue});

  @override
  State<_AnchorDialog> createState() => _AnchorDialogState();
}

class _AnchorDialogState extends State<_AnchorDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialValue == null
          ? ''
          : widget.initialValue!.toStringAsFixed(0),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _controller.text.trim().replaceAll(',', '');
    final v = double.tryParse(raw);
    if (v == null || !v.isFinite) {
      setState(() => _error = '请输入有效的数字');
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isReset ? '重设资金 BR' : '设置资金 BR'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true, signed: true),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: '输入当前港币资金',
              suffixText: 'HKD',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            widget.isReset
                ? '重设后以新数值为基准、从现在起重新累计，之前的记录不再计入。'
                : '之后每次记账、删改场次、存取港币，BR 都会自动跟着变化。',
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
