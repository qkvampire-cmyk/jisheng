import 'dart:convert';
import '../utils/hand_engine.dart';

/// 一手牌牌谱（结构化）：一场可多手，可挂场次（recordId / sessionKey）
class HandHistory {
  final int? id;

  /// 关联场次记录 id（收工保存场次后回填，或场次编辑页直接补录）
  final int? recordId;

  /// 打卡开始时间戳（现场记录时绑定，收工保存场次时据此回填 recordId）
  final int? sessionKey;

  final DateTime playedAt;
  final int tableSize;
  final String blinds;
  final double anteBb;
  final double strBb;
  final String heroSeat;
  final double effectiveBb;

  /// 每个座位的起步筹码（BB）；空 = 全部按 effectiveBb
  final Map<String, double> stacks;

  /// 我的手牌，如 'AsKd'
  final String heroCards;

  /// 事件流（动作/发牌/结算），重放得到底池、行动者、结果
  final List<HandEvent> events;

  /// 我的净输赢（BB），未结算为 0
  final double resultBb;
  final String? winnerSeat;

  /// 对手亮牌，如 'AhKd'（选填）
  final String? villainCards;
  final String? note;

  /// 草稿（还没录结果）= true
  final bool isDraft;
  final int? createdAt;
  final int? updatedAt;

  const HandHistory({
    this.id,
    this.recordId,
    this.sessionKey,
    required this.playedAt,
    this.tableSize = 8,
    this.blinds = '50/100',
    this.anteBb = 0,
    this.strBb = 0,
    required this.heroSeat,
    required this.effectiveBb,
    this.stacks = const {},
    required this.heroCards,
    this.events = const [],
    this.resultBb = 0,
    this.winnerSeat,
    this.villainCards,
    this.note,
    this.isDraft = true,
    this.createdAt,
    this.updatedAt,
  });

  HandSetup get setup => HandSetup(
        blinds: blinds,
        anteBb: anteBb,
        strBb: strBb,
        heroSeat: heroSeat,
        effectiveBb: effectiveBb,
        stacks: stacks,
        heroCards: heroCards,
        tableSize: tableSize,
      );

  List<String> get heroCardList => parseCards(heroCards);

  /// 已发公共牌（由 board 事件推导）
  List<String> get boardCards {
    final res = <String>[];
    for (final e in events) {
      if (e.kind == 'board') res.addAll(e.cards);
    }
    return res;
  }

  /// 是否已结算
  bool get hasResult => events.any((e) => e.kind == 'result');

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'record_id': recordId,
      'session_key': sessionKey,
      'played_at': playedAt.millisecondsSinceEpoch,
      'table_size': tableSize,
      'blinds': blinds,
      'ante_bb': anteBb,
      'str_bb': strBb,
      'hero_seat': heroSeat,
      'effective_bb': effectiveBb,
      'stacks_json': stacks.isEmpty ? null : jsonEncode(stacks),
      'hero_cards': heroCards,
      'events_json': jsonEncode(events.map((e) => e.toJson()).toList()),
      'result_bb': resultBb,
      'winner_seat': winnerSeat,
      'villain_cards': villainCards,
      'note': note,
      'is_draft': isDraft ? 1 : 0,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  factory HandHistory.fromMap(Map<String, dynamic> map) {
    double numOf(Object? v, [double fallback = 0]) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? fallback;
      return fallback;
    }

    var events = <HandEvent>[];
    final raw = map['events_json'];
    if (raw is String && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          events = list
              .whereType<Map>()
              .map((m) => HandEvent.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      } catch (_) {
        events = [];
      }
    }

    final vc = map['villain_cards'] as String?;
    final note = map['note'] as String?;
    final stacks = <String, double>{};
    final rawStacks = map['stacks_json'];
    if (rawStacks is String && rawStacks.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawStacks);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            final d = v is num ? v.toDouble() : double.tryParse('$v');
            if (d != null) stacks['$k'] = d;
          });
        }
      } catch (_) {
        // 旧数据/坏数据：按默认有效筹码处理
      }
    }

    return HandHistory(
      id: map['id'] as int?,
      recordId: map['record_id'] as int?,
      sessionKey: map['session_key'] as int?,
      playedAt: DateTime.fromMillisecondsSinceEpoch(
          (map['played_at'] as int?) ?? DateTime.now().millisecondsSinceEpoch),
      tableSize: (map['table_size'] as int?) ?? 8,
      blinds: (map['blinds'] as String?) ?? '50/100',
      anteBb: numOf(map['ante_bb']),
      strBb: numOf(map['str_bb']),
      heroSeat: (map['hero_seat'] as String?) ?? 'BTN',
      effectiveBb: numOf(map['effective_bb'], 100),
      stacks: stacks,
      heroCards: (map['hero_cards'] as String?) ?? '',
      events: events,
      resultBb: numOf(map['result_bb']),
      winnerSeat: map['winner_seat'] as String?,
      villainCards: (vc == null || vc.isEmpty) ? null : vc,
      note: (note == null || note.isEmpty) ? null : note,
      isDraft: ((map['is_draft'] as int?) ?? 1) != 0,
      createdAt: map['created_at'] as int?,
      updatedAt: map['updated_at'] as int?,
    );
  }

  HandHistory copyWith({
    int? id,
    int? recordId,
    int? sessionKey,
    DateTime? playedAt,
    int? tableSize,
    String? blinds,
    double? anteBb,
    double? strBb,
    String? heroSeat,
    double? effectiveBb,
    Map<String, double>? stacks,
    String? heroCards,
    List<HandEvent>? events,
    double? resultBb,
    String? winnerSeat,
    String? villainCards,
    String? note,
    bool? isDraft,
    int? createdAt,
    int? updatedAt,
  }) {
    return HandHistory(
      id: id ?? this.id,
      recordId: recordId ?? this.recordId,
      sessionKey: sessionKey ?? this.sessionKey,
      playedAt: playedAt ?? this.playedAt,
      tableSize: tableSize ?? this.tableSize,
      blinds: blinds ?? this.blinds,
      anteBb: anteBb ?? this.anteBb,
      strBb: strBb ?? this.strBb,
      heroSeat: heroSeat ?? this.heroSeat,
      effectiveBb: effectiveBb ?? this.effectiveBb,
      stacks: stacks ?? this.stacks,
      heroCards: heroCards ?? this.heroCards,
      events: events ?? this.events,
      resultBb: resultBb ?? this.resultBb,
      winnerSeat: winnerSeat ?? this.winnerSeat,
      villainCards: villainCards ?? this.villainCards,
      note: note ?? this.note,
      isDraft: isDraft ?? this.isDraft,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
