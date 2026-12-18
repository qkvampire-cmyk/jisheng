import 'package:flutter/material.dart';
import '../utils/hand_engine.dart';
import '../theme/app_colors.dart';

/// 自绘大数字盘（不弹系统键盘）：0-9 . ⌫ 确定
Future<double?> showNumberPad(
  BuildContext context, {
  String title = '',
  double? initial,
  String suffix = '',
  bool allowDecimal = true,
}) {
  return showModalBottomSheet<double>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) => _NumberPadSheet(
      title: title,
      initial: initial,
      suffix: suffix,
      allowDecimal: allowDecimal,
    ),
  );
}

class _NumberPadSheet extends StatefulWidget {
  final String title;
  final double? initial;
  final String suffix;
  final bool allowDecimal;

  const _NumberPadSheet({
    required this.title,
    this.initial,
    required this.suffix,
    required this.allowDecimal,
  });

  @override
  State<_NumberPadSheet> createState() => _NumberPadSheetState();
}

class _NumberPadSheetState extends State<_NumberPadSheet> {
  String _text = '';

  @override
  void initState() {
    super.initState();
    final v = widget.initial;
    if (v != null && v != 0) {
      _text = fmtBb(v);
    }
  }

  void _press(String ch) {
    setState(() {
      if (ch == 'del') {
        if (_text.isNotEmpty) _text = _text.substring(0, _text.length - 1);
        return;
      }
      if (ch == '.') {
        if (!widget.allowDecimal || _text.contains('.')) return;
        _text = _text.isEmpty ? '0.' : '$_text.';
        return;
      }
      if (_text.length >= 8) return;
      if (_text == '0') {
        _text = ch;
      } else {
        _text = '$_text$ch';
      }
    });
  }

  void _submit() {
    final v = double.tryParse(_text);
    if (v == null || !v.isFinite) return;
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    final keys = widget.allowDecimal
        ? [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
            ['.', '0', 'del'],
          ]
        : [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
            ['', '0', 'del'],
          ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.title.isNotEmpty)
              Text(widget.title,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Container(
              height: 46,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: AppColors.surfaceTint,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    _text.isEmpty ? '0' : _text,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      fontFeatures: AppColors.tabular,
                    ),
                  ),
                  if (widget.suffix.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(widget.suffix,
                          style: const TextStyle(
                              fontSize: 13, color: AppColors.textSecondary)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (final row in keys)
              Row(
                children: [
                  for (final k in row)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: SizedBox(
                          height: 52,
                          child: OutlinedButton(
                            onPressed:
                                k.isEmpty ? null : () => _press(k),
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.zero,
                              foregroundColor: AppColors.textPrimary,
                              side: BorderSide(color: Colors.grey.shade300),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            child: k == 'del'
                                ? const Icon(Icons.backspace_outlined,
                                    size: 20)
                                : Text(k,
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w600,
                                      color: k == ''
                                          ? Colors.transparent
                                          : AppColors.textPrimary,
                                    )),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                onPressed: _text.isEmpty ? null : _submit,
                child: const Text('确定', style: TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
