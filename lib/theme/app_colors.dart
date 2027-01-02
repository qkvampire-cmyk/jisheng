import 'package:flutter/material.dart';

/// 积胜 · 语义色系统（2026-12 赌桌沉浸深色版）
///
/// 视觉语言：深墨绿绒面底 + 深绿卡片细描边 + 香槟金强调/选中 + 薄荷绿盈利 / 珊瑚红亏损。
/// 所有页面共用这一份令牌，日后调色只改这一个文件。
class AppColors {
  AppColors._();

  // ===== 品牌与强调色 =====

  /// 品牌种子色：赌桌呢绒墨绿（深色主题下作为 ColorScheme 种子）
  static const seed = Color(0xFF1F7A4D);

  /// 强调金：描边 / 选中态 / 箭头 / 分界线
  static const gold = Color(0xFFD9C48F);

  /// 薄荷绿：盈利 / 主操作 / 正数金额
  static const mint = Color(0xFF5FE3A1);

  /// 珊瑚红：亏损 / 负数金额
  static const coral = Color(0xFFF0796B);

  // ===== 底色与承载 =====

  /// 页面底色（深墨绿绒面）
  static const pageBg = Color(0xFF06140F);

  /// 卡片底色（深绿）
  static const cardBg = Color(0xFF0F2A20);

  /// 卡片描边（金 14%）
  static const cardBorder = Color(0x24D9C48F);

  /// 筛选栏 / 弱化容器底色
  static const surfaceTint = Color(0xFF0B1F18);

  /// 分割线 / 描边
  static const hairline = Color(0xFF1E3A2E);

  /// 输入框占位符
  static const placeholder = Color(0xFF6B8378);

  // ===== 文本三层 =====

  /// 主文本：金额、标题、关键数字
  static const textPrimary = Color(0xFFEAF3ED);

  /// 次级文本：日期、场地、字段标签
  static const textSecondary = Color(0xFFB3C6BB);

  /// 弱化文本：换算金额、提示、说明（深底上仍保持可读）
  static const textMuted = Color(0xFF93A89C);

  // ===== 盈亏双色 =====

  /// 盈利色（薄荷绿）
  static const win = Color(0xFF5FE3A1);

  /// 亏损色（珊瑚红）
  static const loss = Color(0xFFF0796B);

  /// 深底亮色：墨绿底上的盈亏（对比度达标）
  static const winOnDark = Color(0xFF6EE7B7);
  static const lossOnDark = Color(0xFFFCA5A5);

  // ===== 状态五档（自评：巅峰/顺手/平稳/别扭/上头）=====
  // 顺序与 PokerRecord.moodLabels 一致；账单页状态小胶囊与统计页共用。
  static const moodColors = <Color>[
    Color(0xFFF0DDAA), // 巅峰（香槟金，呼应 gold）
    Color(0xFF62E4AC), // 顺手（薄荷绿）
    Color(0xFF9DBDB0), // 平稳（中性灰绿）
    Color(0xFFE0A45C), // 别扭（琥珀）
    Color(0xFFFF8577), // 上头（珊瑚红）
  ];

  // ===== 空状态 / 芯片 =====

  /// 空状态图标色
  static const emptyIcon = Color(0xFF5D7A6C);

  /// 筹码图标外圈
  static const chipOuter = Color(0xFF17362A);

  // ===== 待处理 / 提示徽章（待结汇、草稿） =====

  static const warn = Color(0xFFE7BC6A);
  static const warnBg = Color(0x33C79A45);
  static const warnBorder = Color(0x66C79A45);

  // ===== 顶栏 =====

  /// 顶栏底色
  static const barTop = Color(0xFF0A1D16);

  /// 顶栏文字色
  static const barText = Color(0xFFEAF3ED);

  /// 顶栏底线
  static const barLine = Color(0xFF1D3529);

  // ===== Hero 卡渐变 =====

  static const heroLight = Color(0xFF15382B);
  static const heroDark = Color(0xFF0B241B);
  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [heroLight, heroDark],
  );

  // ===== 牌桌深色底（手牌准备页 / 记录页共用）=====

  static const feltBoardTop = Color(0xFF16261F);
  static const feltBoardBottom = Color(0xFF0A1510);
  static const feltSeat = Color(0xFF16382B);
  static const feltSeatActive = Color(0xFF1F7A4D);
  static const feltSeatBorder = Color(0xFF3E6452);
  static const feltSeatText = Color(0xFFE8F2EC);

  // ===== 分享图深色盘（仅 HandShareCard 使用）=====

  static const shareBg = Color(0xFF0D141A);
  static const sharePanel = Color(0xFF17222E);
  static const sharePanel2 = Color(0xFF22344A);
  static const shareGold = Color(0xFFE7C36A);
  static const shareSub = Color(0xFF93A4B8);
  static const shareText = Color(0xFFEAF1F8);

  /// 等宽数字：让一列金额逐位对齐
  static const tabular = <FontFeature>[FontFeature.tabularFigures()];
}
