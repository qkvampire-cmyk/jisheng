import 'package:flutter/material.dart';

/// 积胜 · 语义色系统
///
/// 品牌主色：赌桌墨绿。文本三层：主 / 次 / 弱。
/// 盈亏双色全局统一，日后调色只改这一个文件。
class AppColors {
  AppColors._();

  /// 品牌种子色：赌桌呢绒墨绿（Material green-900）
  static const seed = Color(0xFF1B5E20);

  /// 页面底色（暖白）
  static const pageBg = Color(0xFFFAF9F7);

  /// 浅灰 tint：筛选栏 / 弱化底色（莫兰迪灰调，绿降级为点缀）
  static const surfaceTint = Color(0xFFF5F5F4);

  /// 分割线 / 卡片描边（极浅暖灰）
  static const hairline = Color(0xFFEDE9E4);

  /// 输入框占位符
  static const placeholder = Color(0xFFA8A29E);

  /// 深底亮色：墨绿底上的盈亏（对比度达标）
  static const winOnDark = Color(0xFF4ADE80);
  static const lossOnDark = Color(0xFFF87171);

  /// 空状态图标色（暖灰，四页空状态统一）
  static const emptyIcon = Color(0xFFB5B0A9);

  /// 筹码图标暖灰外圈
  static const chipOuter = Color(0xFFECE8E2);

  /// 待处理 / 提示徽章（待结汇、草稿）
  static const warn = Color(0xFF925C0B);
  static const warnBg = Color(0xFFFDF3DD);
  static const warnBorder = Color(0xFFEBD9AE);

  // ===== 莫兰迪奶奶灰（2026-08 用户拍板：顶栏+Hero卡灰调）=====

  /// 顶栏底色（奶奶灰暖调）
  static const barTop = Color(0xFFEDEAE6);

  /// 顶栏文字色（暖深灰）
  static const barText = Color(0xFF3F3A36);

  /// 顶栏底线（极浅暖灰）
  static const barLine = Color(0xFFD8D2CB);

  /// Hero 卡奶奶灰渐变（累计净盈亏）
  static const heroLight = Color(0xFFEDEAE6);
  static const heroDark = Color(0xFFDFD9D1);
  static const heroGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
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

  /// 盈利色（现代克制绿，压深保证白底对比度）
  static const win = Color(0xFF15803D);

  /// 亏损色
  static const loss = Color(0xFFDC2626);

  /// 主文本：金额、标题、关键数字
  static const textPrimary = Colors.black87;

  /// 次级文本：日期、场地、字段标签
  static const textSecondary = Color(0xFF6B7280);

  /// 弱化文本：换算金额、提示、说明（压深，白底对比度 ≥4.5）
  static const textMuted = Color(0xFF6F6A64);

  /// 等宽数字：让一列金额逐位对齐
  static const tabular = <FontFeature>[FontFeature.tabularFigures()];
}
