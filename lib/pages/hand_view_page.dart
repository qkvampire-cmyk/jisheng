import 'dart:io';
import 'dart:ui' as ui;
import '../l10n/i18n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/hand_history.dart';
import '../providers/hand_history_provider.dart';
import '../theme/app_colors.dart';
import '../utils/hand_engine.dart';
import '../widgets/app_appbar.dart';
import '../widgets/hand_share_card.dart';
import 'hand_recorder_page.dart';
import 'hand_setup_page.dart';

/// 牌谱卡查看页：显示分享卡（可滚动），右上角 编辑 / 分享图片
class HandViewPage extends StatefulWidget {
  final int handId;
  const HandViewPage({super.key, required this.handId});

  @override
  State<HandViewPage> createState() => _HandViewPageState();
}

class _HandViewPageState extends State<HandViewPage> {
  final GlobalKey _cardKey = GlobalKey();
  bool _sharing = false;

  Future<void> _share(HandHistory hand) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw Exception(tr('未找到牌谱画面'));
      final pixelRatio =
          (1080 / boundary.size.width).clamp(1.0, 4.0).toDouble();
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw Exception(tr('生成图片失败'));
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/jisheng_hand_${hand.id ?? DateTime.now().millisecondsSinceEpoch}.png';
      final file = File(path);
      await file.writeAsBytes(byteData.buffer.asUint8List());
      await Share.shareXFiles([XFile(path)], text: '积胜 · 牌谱');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('分享失败：{e}', {'e': e}))));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<HandHistoryProvider>();
    final hand = provider.byId(widget.handId);
    if (hand == null) {
      return Scaffold(
        appBar: AppAppBar(title: tr('牌谱')),
        body: Center(
          child: Text(tr('牌谱不存在或已删除'),
              style: TextStyle(color: AppColors.textSecondary)),
        ),
      );
    }
    final state = replayHand(hand.setup, hand.events);
    return Scaffold(
      appBar: AppAppBar(
        title: tr('牌谱'),
        actions: [
          IconButton(
            tooltip: tr('编辑牌谱'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => HandRecorderPage(hand: hand)),
              );
            },
          ),
          IconButton(
            tooltip: tr('分享图片'),
            icon: _sharing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.share_outlined),
            onPressed: _sharing ? null : () => _share(hand),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(8),
        child: RepaintBoundary(
          key: _cardKey,
          child: HandShareCard(hand: hand, state: state),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: SizedBox(
            height: 44,
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => HandSetupPage(
                      recordId: hand.recordId,
                      sessionKey:
                          hand.recordId == null ? hand.sessionKey : null,
                      initial: hand.setup,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('记下一手（沿用本场设置）'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ),
    );
  }
}
