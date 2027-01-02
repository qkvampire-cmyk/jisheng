import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/poker_record.dart';
import '../models/exchange_record.dart';
import '../models/travel_expense.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._internal();
  static Database? _database;

  DatabaseHelper._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'poker_tracker.db');

    return await openDatabase(
      path,
      version: 10,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: _onOpen,
    );
  }

  /// 手牌牌谱表（v6）：一场可多手，动作以 JSON 事件流存（见 utils/hand_engine.dart）
  static const String _handHistoriesSql = '''
    CREATE TABLE IF NOT EXISTS hand_histories (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      record_id INTEGER,
      session_key INTEGER,
      played_at INTEGER NOT NULL,
      table_size INTEGER NOT NULL DEFAULT 8,
      blinds TEXT NOT NULL DEFAULT '50/100',
      ante_bb REAL NOT NULL DEFAULT 0,
      str_bb REAL NOT NULL DEFAULT 0,
      hero_seat TEXT NOT NULL DEFAULT 'BTN',
      effective_bb REAL NOT NULL DEFAULT 100,
      stacks_json TEXT,
      hero_cards TEXT NOT NULL DEFAULT '',
      events_json TEXT NOT NULL DEFAULT '[]',
      result_bb REAL NOT NULL DEFAULT 0,
      winner_seat TEXT,
      villain_cards TEXT,
      note TEXT,
      is_draft INTEGER NOT NULL DEFAULT 1,
      created_at INTEGER,
      updated_at INTEGER
    )
  ''';

  /// 行程开销表（v8）：机票/高铁/酒店等出行成本，trip_id 关联行程
  static const String _travelExpensesSql = '''
    CREATE TABLE IF NOT EXISTS travel_expenses (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      spent_at INTEGER NOT NULL,
      category TEXT NOT NULL,
      amount REAL NOT NULL,
      currency TEXT NOT NULL DEFAULT 'CNY',
      cny_amount REAL,
      trip_id INTEGER,
      remark TEXT
    )
  ''';

  /// 打开后自检表结构：把历史上漏建的列补齐。
  /// 旧库靠 onUpgrade 逐版升级，而全新安装只走 onCreate——曾因 onCreate 少了
  /// cny_amount 导致新机（朋友的安卓机）一保存就报 no column named cny_amount。
  Future<void> _onOpen(Database db) async {
    // 牌谱表自检（新装 / 老库都补齐，防表结构漂移）
    await db.execute(_handHistoriesSql);
    // 行程开销表（v8）
    await db.execute(_travelExpensesSql);
    await _ensureColumns(db, 'travel_expenses', const <String, String>{
      'spent_at': 'INTEGER NOT NULL DEFAULT 0',
      'category': "TEXT NOT NULL DEFAULT '其他'",
      'amount': 'REAL NOT NULL DEFAULT 0',
      'currency': "TEXT NOT NULL DEFAULT 'CNY'",
      'cny_amount': 'REAL',
      'trip_id': 'INTEGER',
      'remark': 'TEXT',
    });
    await _ensureColumns(db, 'poker_records', const <String, String>{
      'cny_amount': 'REAL',
      'table_type': 'TEXT',
      'hand_notes': 'TEXT',
      'trip_id': 'INTEGER',
      'mood': 'INTEGER',
      'mood_tags': 'TEXT',
    });
    // 兑换流水表同理：旧库若缺 fee_hkd/remark 等列，fromMap 会抛异常
    // → 整张表静默读成空、导出也是空表（2026-11 数据丢失事故）
    await _ensureColumns(db, 'exchange_records', const <String, String>{
      'create_time': 'INTEGER',
      'hkd_cash': 'REAL',
      'bank_cny': 'REAL',
      'actual_rate': 'REAL',
      'fee_hkd': 'REAL DEFAULT 0',
      'remark': 'TEXT',
      'direction': "TEXT NOT NULL DEFAULT 'hkd2cny'",
    });
    // 牌谱表同样纳入补列自愈（v7 起加 stacks_json）
    await _ensureColumns(db, 'hand_histories', const <String, String>{
      'record_id': 'INTEGER',
      'session_key': 'INTEGER',
      'played_at': 'INTEGER NOT NULL DEFAULT 0',
      'table_size': 'INTEGER NOT NULL DEFAULT 8',
      'blinds': "TEXT NOT NULL DEFAULT '50/100'",
      'ante_bb': 'REAL NOT NULL DEFAULT 0',
      'str_bb': 'REAL NOT NULL DEFAULT 0',
      'hero_seat': "TEXT NOT NULL DEFAULT 'BTN'",
      'effective_bb': 'REAL NOT NULL DEFAULT 100',
      'stacks_json': 'TEXT',
      'hero_cards': "TEXT NOT NULL DEFAULT ''",
      'events_json': "TEXT NOT NULL DEFAULT '[]'",
      'result_bb': 'REAL NOT NULL DEFAULT 0',
      'winner_seat': 'TEXT',
      'villain_cards': 'TEXT',
      'note': 'TEXT',
      'is_draft': 'INTEGER NOT NULL DEFAULT 1',
      'created_at': 'INTEGER',
      'updated_at': 'INTEGER',
    });
  }

  /// 按 PRAGMA 结果补齐缺失列（表不存在时直接跳过，由 onCreate/onUpgrade 负责）
  Future<void> _ensureColumns(
      Database db, String table, Map<String, String> required) async {
    final columns = <String>{};
    for (final row in await db.rawQuery('PRAGMA table_info($table)')) {
      columns.add(row['name'] as String);
    }
    if (columns.isEmpty) return;
    for (final entry in required.entries) {
      if (!columns.contains(entry.key)) {
        await db.execute(
            'ALTER TABLE $table ADD COLUMN ${entry.key} ${entry.value}');
      }
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE poker_records (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        record_time INTEGER NOT NULL,
        duration REAL NOT NULL DEFAULT 0,
        location TEXT NOT NULL,
        currency TEXT NOT NULL,
        amount REAL NOT NULL,
        cny_amount REAL,
        blind_level TEXT NOT NULL,
        remark TEXT,
        table_type TEXT,
        hand_notes TEXT,
        trip_id INTEGER,
        mood INTEGER,
        mood_tags TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE locations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE
      )
    ''');

    // 预设澳门主流赌场（保留四家常用）
    final presetLocations = [
      '威尼斯人 (Venetian)',
      '永利 (Wynn)',
      '美狮美高梅 (MGM)',
      '上葡京 (Lisboa Palace)',
    ];

    for (final loc in presetLocations) {
      await db.insert('locations', {'name': loc});
    }

    // 港币存取兑换流水表
    await db.execute('''
      CREATE TABLE exchange_records (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        create_time INTEGER NOT NULL,
        hkd_cash REAL NOT NULL,
        bank_cny REAL NOT NULL,
        actual_rate REAL NOT NULL,
        fee_hkd REAL NOT NULL DEFAULT 0,
        remark TEXT,
        direction TEXT NOT NULL DEFAULT 'hkd2cny'
      )
    ''');

    // 手牌牌谱表（v6）
    await db.execute(_handHistoriesSql);

    // 行程开销表（v8）
    await db.execute(_travelExpensesSql);
  }

  // ========== 账目记录操作 ==========

  Future<int> insertRecord(PokerRecord record) async {
    final db = await database;
    return await db.insert('poker_records', record.toMap()..remove('id'));
  }

  Future<int> updateRecord(PokerRecord record) async {
    final db = await database;
    return await db.update(
      'poker_records',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );
  }

  Future<int> deleteRecord(int id) async {
    final db = await database;
    // 删场次时把手牌牌谱的归属解除（保留牌谱，转入「全部牌谱」）
    await db.update(
      'hand_histories',
      {'record_id': null},
      where: 'record_id = ?',
      whereArgs: [id],
    );
    return await db.delete(
      'poker_records',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<PokerRecord>> getAllRecords() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'poker_records',
      orderBy: 'record_time DESC, id DESC',
    );
    return maps.map((map) => PokerRecord.fromMap(map)).toList();
  }

  Future<PokerRecord?> getRecordById(int id) async {
    final db = await database;
    final maps = await db.query(
      'poker_records',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return PokerRecord.fromMap(maps.first);
  }

  /// 按月份筛选记录
  Future<List<PokerRecord>> getRecordsByMonth(int year, int month) async {
    final db = await database;
    final startOfMonth = DateTime(year, month, 1).millisecondsSinceEpoch;
    final endOfMonth = DateTime(year, month + 1, 1).millisecondsSinceEpoch;

    final List<Map<String, dynamic>> maps = await db.query(
      'poker_records',
      where: 'record_time >= ? AND record_time < ?',
      whereArgs: [startOfMonth, endOfMonth],
      orderBy: 'record_time DESC',
    );
    return maps.map((map) => PokerRecord.fromMap(map)).toList();
  }

  Future<void> insertRecords(List<PokerRecord> records) async {
    final db = await database;
    final batch = db.batch();
    for (final r in records) {
      batch.insert('poker_records', r.toMap()..remove('id'));
    }
    await batch.commit(continueOnError: false);
  }

  // ========== 地点管理 ==========

  Future<List<String>> getAllLocations() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'locations',
      orderBy: 'name ASC',
    );
    return maps.map((map) => map['name'] as String).toList();
  }

  /// 数据库升级回调（预留，便于后续加字段/改表结构）
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE poker_records ADD COLUMN table_type TEXT');
      await db.execute('ALTER TABLE poker_records ADD COLUMN hand_notes TEXT');
    }
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE poker_records ADD COLUMN cny_amount REAL');
    }
    if (oldVersion < 4) {
      // 老库（v1/v2 直升）可能没有 exchange_records，先补建再迁移
      await db.execute('''
        CREATE TABLE IF NOT EXISTS exchange_records (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          create_time INTEGER NOT NULL,
          hkd_cash REAL NOT NULL,
          bank_cny REAL NOT NULL,
          actual_rate REAL NOT NULL,
          fee_hkd REAL NOT NULL DEFAULT 0,
          remark TEXT
        )
      ''');
      await db.execute('ALTER TABLE poker_records ADD COLUMN trip_id INTEGER');
    }
    if (oldVersion < 5) {
      // 兑换方向（v5）：老记录默认港币→人民币（历史数据只有这个方向）
      await _ensureColumns(db, 'exchange_records', const <String, String>{
        'direction': "TEXT NOT NULL DEFAULT 'hkd2cny'",
      });
    }
    if (oldVersion < 6) {
      await db.execute(_handHistoriesSql);
    }
    if (oldVersion < 7) {
      // 每座位筹码（v7）
      await _ensureColumns(db, 'hand_histories', const <String, String>{
        'stacks_json': 'TEXT',
      });
    }
    if (oldVersion < 8) {
      // 行程开销表（v8）
      await db.execute(_travelExpensesSql);
    }
    if (oldVersion < 9) {
      // 行程开销人民币快照（v9）：HKD 开销录入时锁定折人民币金额
      await _ensureColumns(db, 'travel_expenses', const <String, String>{
        'cny_amount': 'REAL',
      });
    }
    if (oldVersion < 10) {
      // 情绪/状态记录（v10）：5 档自评 + 事件标签（逗号分隔）
      await _ensureColumns(db, 'poker_records', const <String, String>{
        'mood': 'INTEGER',
        'mood_tags': 'TEXT',
      });
    }
  }

  Future<int> addLocation(String name) async {
    final db = await database;
    try {
      return await db.insert('locations', {'name': name});
    } catch (_) {
      return 0; // 已存在则忽略
    }
  }

  // ========== 港币存取兑换流水操作 ==========

  Future<int> insertExchangeRecord(ExchangeRecord record) async {
    final db = await database;
    return await db.insert('exchange_records', record.toMap()..remove('id'));
  }

  Future<int> updateExchangeRecord(ExchangeRecord record) async {
    final db = await database;
    return await db.update(
      'exchange_records',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );
  }

  Future<int> deleteExchangeRecord(int id) async {
    final db = await database;
    return await db.delete(
      'exchange_records',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<ExchangeRecord>> getAllExchangeRecords() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'exchange_records',
      orderBy: 'create_time DESC',
    );
    return maps.map((map) => ExchangeRecord.fromMap(map)).toList();
  }

  // ========== 行程分界操作 ==========

  /// 批量设置记录的行程归属（tripId 为 null 表示归入未分组）
  Future<void> assignTrip(List<int> ids, int? tripId) async {
    if (ids.isEmpty) return;
    final db = await database;
    final placeholders = List.filled(ids.length, '?').join(',');
    await db.update(
      'poker_records',
      {'trip_id': tripId},
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
  }

  /// 当前最大行程 id（无则 0）—— 记录表和开销表一起取 max，
  /// 防止开销还挂着的旧 trip_id 被重新分配给新行程
  Future<int> maxTripId() async {
    final db = await database;
    final rows = await db.rawQuery(
        'SELECT MAX(m) AS m FROM (SELECT MAX(trip_id) AS m FROM poker_records '
        'UNION ALL SELECT MAX(trip_id) AS m FROM travel_expenses)');
    return (rows.first['m'] as int?) ?? 0;
  }

  // ========== 行程开销（travel_expenses）==========

  Future<int> insertExpense(TravelExpense e) async {
    final db = await database;
    return await db.insert('travel_expenses', e.toMap()..remove('id'));
  }

  Future<void> insertExpenses(List<TravelExpense> list) async {
    if (list.isEmpty) return;
    final db = await database;
    final batch = db.batch();
    for (final e in list) {
      batch.insert('travel_expenses', e.toMap()..remove('id'));
    }
    await batch.commit(continueOnError: false);
  }

  Future<int> updateExpense(TravelExpense e) async {
    final db = await database;
    return await db.update('travel_expenses', e.toMap(),
        where: 'id = ?', whereArgs: [e.id]);
  }

  Future<int> deleteExpense(int id) async {
    final db = await database;
    return await db.delete('travel_expenses', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<TravelExpense>> getAllExpenses() async {
    final db = await database;
    final maps =
        await db.query('travel_expenses', orderBy: 'spent_at DESC, id DESC');
    return maps.map((m) => TravelExpense.fromMap(m)).toList();
  }

  /// 行程合并/切分时把开销一起改挂（from → to）
  Future<int> reassignTripExpenses(int fromTripId, int toTripId) async {
    final db = await database;
    return db.update('travel_expenses', {'trip_id': toTripId},
        where: 'trip_id = ?', whereArgs: [fromTripId]);
  }

  // ========== 手牌牌谱（hand_histories）==========

  Future<int> insertHand(Map<String, dynamic> map) async {
    final db = await database;
    return await db.insert('hand_histories', map..remove('id'));
  }

  Future<int> updateHand(Map<String, dynamic> map) async {
    final db = await database;
    return await db.update(
      'hand_histories',
      map,
      where: 'id = ?',
      whereArgs: [map['id']],
    );
  }

  Future<int> deleteHand(int id) async {
    final db = await database;
    return await db.delete(
      'hand_histories',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Map<String, dynamic>>> getAllHandRows() async {
    final db = await database;
    return db.query('hand_histories', orderBy: 'played_at DESC, id DESC');
  }

  /// 场次保存后：把打卡期间记录的牌谱挂到这条场次记录上
  Future<int> linkHandsToRecord(int sessionKey, int recordId) async {
    final db = await database;
    return db.update(
      'hand_histories',
      {'record_id': recordId},
      where: 'session_key = ? AND record_id IS NULL',
      whereArgs: [sessionKey],
    );
  }
}
