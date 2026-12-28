import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import '../providers/poker_provider.dart';
import '../providers/exchange_provider.dart';
import '../providers/bankroll_provider.dart';
import '../utils/excel_exporter.dart';
import '../utils/excel_importer.dart';
import '../theme/app_colors.dart';
import 'bankroll_detail_page.dart';
import 'exchange_list_page.dart';
import 'hand_list_page.dart';
import 'preflop_range_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _rateController = TextEditingController();
  bool _exporting = false;
  bool _importing = false;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    final provider = context.read<PokerProvider>();
    _rateController.text = provider.exchangeRate.toStringAsFixed(4);
  }

  @override
  void dispose() {
    _rateController.dispose();
    super.dispose();
  }

  Future<void> _saveRate() async {
    final rate = double.tryParse(_rateController.text);
    if (rate == null || rate < 0.3 || rate > 2.0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('汇率应在 0.3 ~ 2.0 之间（1 HKD 兑多少 CNY）')),
      );
      return;
    }
    await context.read<PokerProvider>().setExchangeRate(rate);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('汇率已更新')),
      );
    }
  }

  Future<void> _refreshRate() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);

    // 四个源并行请求，取第一个成功的（断网时最多等一个超时，不再串行 40s）
    final futures = <Future<String?>>[
      _fetchRate(
        'https://api.vatcomply.com/rates?base=HKD',
        (data) => (data['rates']['CNY'] as num).toString(),
      ),
      _fetchRate(
        'https://open.er-api.com/v6/latest/HKD',
        (data) => (data['rates']['CNY'] as num).toString(),
      ),
      _fetchRate(
        'https://api.exchangerate-api.com/v4/latest/HKD',
        (data) => (data['rates']['CNY'] as num).toString(),
      ),
      _fetchRate(
        'https://latest.currency-api.pages.dev/v1/currencies/hkd.json',
        (data) => (data['hkd']['cny'] as num).toString(),
      ),
    ];
    String? rateStr;
    for (final f in futures) {
      final r =
          await f.timeout(const Duration(seconds: 8), onTimeout: () => null);
      if (r != null) {
        rateStr = r;
        break;
      }
    }

    if (rateStr != null) {
      final rate = double.parse(rateStr);
      if (rate >= 0.3 && rate <= 2.0) {
        final displayRate = double.parse(rate.toStringAsFixed(4));
        _rateController.text = displayRate.toStringAsFixed(4);
        // 自动获取 → 自动保存到本地，无需手动点保存
        await context.read<PokerProvider>().setExchangeRate(displayRate);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('实时汇率已更新：1 HKD = $displayRate CNY')),
          );
        }
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('无法获取实时汇率，请手动填写')),
        );
      }
    }

    if (mounted) setState(() => _isRefreshing = false);
  }

  Future<String?> _fetchRate(
    String url,
    String Function(Map<String, dynamic>) extractRate,
  ) async {
    try {
      final response =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return extractRate(data);
    } catch (e) {
      return null;
    }
  }

  Future<void> _exportExcel() async {
    setState(() => _exporting = true);
    try {
      final provider = context.read<PokerProvider>();
      final exProvider = context.read<ExchangeProvider>();
      final brProvider = context.read<BankrollProvider>();
      // 兜底：兑换流水若还没读出来（异步竞态/旧库读取失败），先强制重读一次，
      // 否则会静默导出一张空兑换表（2026-11 用户真实数据因此丢失过一次）
      if (exProvider.records.isEmpty) {
        await exProvider.loadRecords();
      }
      final recordCount = provider.records.length;
      final exchangeCount = exProvider.records.length;
      await ExcelExporter.exportRecords(
        provider.records,
        provider.exchangeRate,
        exchangeRecords: exProvider.records,
        bankrollAnchorValue: brProvider.anchorValue,
        bankrollAnchorTime: brProvider.anchorTime,
      );
      if (mounted) {
        final warn = exchangeCount == 0
            ? '\n⚠ 兑换记录 0 条，导出表里是空的'
                '${exProvider.loadError != null ? '（读取失败：${exProvider.loadError}）' : ''}'
            : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 5),
            content: Text('已导出：账单 $recordCount 条、兑换 $exchangeCount 条$warn'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导出失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _importExcel() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      // 安卓（SAF）默认只给 path 不给 bytes，必须显式要求把内容读进内存，
      // 否则 file.bytes 恒为 null → 一直提示「无法读取文件」
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.single;
    // 非 xlsx 弹窗提示
    if (!file.name.toLowerCase().endsWith('.xlsx')) {
      _showSnackBar('仅支持 Excel 表格 (.xlsx) 导入');
      return;
    }

    var bytes = file.bytes;
    // 兜底：某些机型/来源（微信、网盘）withData 也可能拿不到，退回读 path
    if (bytes == null && file.path != null) {
      try {
        bytes = await File(file.path!).readAsBytes();
      } catch (_) {}
    }
    if (bytes == null || bytes.isEmpty) {
      _showSnackBar('无法读取文件：没拿到文件内容\n请把文件先保存到手机「下载」目录再选它');
      return;
    }

    setState(() => _importing = true);
    try {
      final provider = context.read<PokerProvider>();
      final exProvider = context.read<ExchangeProvider>();
      final brProvider = context.read<BankrollProvider>();
      final importResult = await ExcelImporter.importFromBytes(
        bytes,
        provider.records,
        existingExchangeRecords: exProvider.records,
      );

      if (!mounted) return;

      if (importResult.errorMessage != null) {
        _showErrorDialog(importResult.errorMessage!);
        return;
      }

      // 批量写入
      if (importResult.newRecords.isNotEmpty) {
        await provider.addRecords(importResult.newRecords);
      }
      if (importResult.newExchangeRecords.isNotEmpty) {
        await exProvider.addRecords(importResult.newExchangeRecords);
      }
      if (importResult.bankrollAnchorValue != null &&
          importResult.bankrollAnchorTime != null) {
        await brProvider.setAnchor(
          value: importResult.bankrollAnchorValue!,
          time: importResult.bankrollAnchorTime!,
        );
      }

      // 显示结果
      _showImportResult(importResult);
    } catch (e) {
      if (mounted) _showErrorDialog('导入异常：$e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _showImportResult(ImportResult result) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入完成'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _resultLine(Icons.check_circle, AppColors.win, '成功',
                '${result.newRecords.length} 条'),
            if (result.duplicateCount > 0)
              _resultLine(Icons.skip_next, AppColors.warn, '跳过重复',
                  '${result.duplicateCount} 条'),
            if (result.newExchangeRecords.isNotEmpty)
              _resultLine(Icons.check_circle, AppColors.win, '兑换记录',
                  '${result.newExchangeRecords.length} 条'),
            if (result.exchangeDuplicateCount > 0)
              _resultLine(Icons.skip_next, AppColors.warn, '兑换记录跳过重复',
                  '${result.exchangeDuplicateCount} 条'),
            if (result.bankrollAnchorValue != null)
              _resultLine(Icons.check_circle, AppColors.win, '资金 BR 基准',
                  '${result.bankrollAnchorValue!.toStringAsFixed(0)} HKD'),
            if (result.failedCount > 0)
              _resultLine(Icons.error_outline, AppColors.loss, '解析失败',
                  '${result.failedCount} 条'),
            // 兑换表处理情况（诊断依据：找不到表 / 未识别表头 / 识别列 / 成功条数）
            if (result.exchangeInfo != null) ...[
              const SizedBox(height: 10),
              Text(
                result.exchangeInfo!,
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textMuted, height: 1.4),
              ),
            ],
            if (result.failedCount > 0) ...[
              const SizedBox(height: 12),
              const Text('失败详情：',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
              const SizedBox(height: 4),
              Container(
                constraints: const BoxConstraints(maxHeight: 150),
                decoration: BoxDecoration(
                  color: AppColors.surfaceTint,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: result.failedDetails
                      .map((d) => Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: 2, horizontal: 8),
                            child: Text(d,
                                style: TextStyle(
                                    fontSize: 12, color: AppColors.loss)),
                          ))
                      .toList(),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Widget _resultLine(IconData icon, Color color, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(fontSize: 14)),
          const Spacer(),
          Text(value,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入失败'),
        content: Text(message, style: const TextStyle(fontSize: 14)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  void _showSnackBar(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// 资金 BR 入口的副标题：不显示当前 BR（点进去才看到）
  String _brSubtitle(BuildContext context) {
    final br = context.watch<BankrollProvider>();
    if (!br.isSet) return '未设置，点击输入当前港币资金';
    return '点击查看明细';
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 汇率设置
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '汇率设置',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  '1 港币 = ? 人民币',
                  style:
                      TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _rateController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          hintText: '输入汇率',
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: IconButton(
                        onPressed: _isRefreshing ? null : _refreshRate,
                        icon: _isRefreshing
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.refresh_outlined),
                        tooltip: '获取实时汇率',
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _saveRate,
                        child: const Text('保存'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '修改汇率会重新换算港币账目的人民币展示结果；港币原始账目不变，人民币记账记录保持原金额。',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 资金 BR（入口放设置页，不在账单页显眼位置）
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined,
                color: AppColors.seed),
            title: const Text('资金 BR'),
            subtitle: Text(
              _brSubtitle(context),
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const BankrollDetailPage(),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),

        // 数据导出
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: const Text('导出全部账目为 Excel'),
            subtitle: Text(
              '分享导出文件',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            trailing: _exporting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.chevron_right),
            onTap: _exporting ? null : _exportExcel,
          ),
        ),
        const SizedBox(height: 16),

        // 数据导入
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.file_upload_outlined),
            title: const Text('导入 Excel 账目'),
            subtitle: Text(
              '仅支持 .xlsx 格式',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            trailing: _importing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.chevron_right),
            onTap: _importing ? null : _importExcel,
          ),
        ),
        const SizedBox(height: 16),

        // 港币存取兑换记录
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.swap_horiz, color: AppColors.seed),
            title: const Text('港币存取兑换记录'),
            subtitle: const Text(
              '记录取现结汇流水，单独核算汇兑成本',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ExchangeListPage(),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),

        // 牌谱记录（手牌图，入口放设置页保持低调）
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.style_outlined, color: AppColors.seed),
            title: const Text('牌谱记录'),
            subtitle: const Text(
              '一手一手记关键牌 · 可生成牌谱图分享',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const HandListPage(title: '牌谱记录'),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),

        // 翻前范围计算器（工具类入口，放设置页）
        Card(
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.grid_on_outlined, color: AppColors.seed),
            title: const Text('翻前范围计算器'),
            subtitle: const Text(
              '13×13 手牌矩阵 · 位置开池表 · A/B 权益',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const PreflopRangePage(),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 24),

        // 关于
        const Center(
          child: Text(
            '积胜 · Elite · by VICQ',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }
}
