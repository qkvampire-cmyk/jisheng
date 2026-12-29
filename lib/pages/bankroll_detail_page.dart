import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../l10n/i18n.dart';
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
      appBar: AppAppBar(title: tr('资金 BR')),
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
            label: Text(tr('重设 BR')),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            tr('BR = 基准 + 之后场次盈亏 + 之后港币存取，删改记录自动重算'),
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ),
        if (snap.skippedSessionCount > 0 || snap.skippedExchangeCount > 0) ...[
          const SizedBox(height: 4),
          Center(
            child: Text(
              tr('基准之前还有 {n} 场 / {e} 笔兑换未计入（基准值本身已包含）', {
                'n': snap.skippedSessionCount,
                'e': snap.skippedExchangeCount
              }),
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
    final anchorStr = DateFormat('yyyy-MM-dd HH:mm').format(snap.anchorTime!);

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
                Text(
                  tr('资金 BR (HKD)'),
                  style:
                      TextStyle(fontSize: 12, color: AppColors.textSecondary),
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
                  tr('{v} 较基准', {'v': _signed(delta)}),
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
                  tr('基准 {a} 设定 · 之后 {n} 场 / {e} 笔存取', {
                    'a': anchorStr,
                    'n': snap.sessionCount,
                    'e': snap.exchangeCount
                  }),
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
            Text(
              tr('BR 构成'),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            _row(tr('基准 BR'), snap.anchorValue.toStringAsFixed(0)),
            const SizedBox(height: 8),
            _row(tr('场次盈亏（{n} 场）', {'n': snap.sessionCount}),
                _signed(snap.sessionNet),
                color: snap.sessionNet >= 0 ? AppColors.win : AppColors.loss),
            const SizedBox(height: 8),
            _row(tr('港币存取（{n} 笔）', {'n': snap.exchangeCount}),
                _signed(snap.exchangeNet),
                color: snap.exchangeNet >= 0 ? AppColors.win : AppColors.loss),
            const SizedBox(height: 10),
            Divider(height: 1, color: AppColors.hairline),
            const SizedBox(height: 10),
            _row(tr('当前 BR'), snap.current.toStringAsFixed(0), bold: true),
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
            Text(
              tr('变动明细'),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            if (snap.entries.isEmpty)
              Text(
                tr('基准之后还没有场次或存取记录'),
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              )
            else
              for (var i = 0; i < snap.entries.length; i++) ...[
                if (i > 0) Divider(height: 18, color: AppColors.hairline),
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
            Text(tr('还没有设置资金 BR'),
                style: TextStyle(color: AppColors.textSecondary, fontSize: 16)),
            const SizedBox(height: 8),
            Text(
              tr('输入你当前的港币 BR，之后每次记账、存取港币都会自动跟着变'),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 44,
              child: ElevatedButton(
                onPressed: () =>
                    _showAnchorDialog(context, BankrollSnapshot.empty),
                child: Text(tr('设置 BR')),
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
          content: Text(tr('资金 BR 已{r}为 {v} HKD', {
            'r': snap.isSet ? tr('重设') : tr('设置'),
            'v': value.toStringAsFixed(0),
          })),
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
      setState(() => _error = tr('请输入有效的数字'));
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isReset ? tr('重设资金 BR') : tr('设置资金 BR')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(
                decimal: true, signed: true),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: tr('输入当前港币资金'),
              suffixText: 'HKD',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            widget.isReset
                ? tr('重设后以新数值为基准、从现在起重新累计，之前的记录不再计入。')
                : tr('之后每次记账、删改场次、存取港币，BR 都会自动跟着变化。'),
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(tr('保存')),
        ),
      ],
    );
  }
}
