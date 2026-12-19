import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

// ═══════════════════ DATABASE ═══════════════════
class AppDatabase {
  static Database? _db;
  static Future<Database> get instance async {
    if (_db != null) return _db!;
    final path = p.join(await getDatabasesPath(), 'empires.db');
    _db = await openDatabase(path, version: 1,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: _create);
    return _db!;
  }
  static Future<void> _create(Database db, int v) async {
    final b = db.batch();
    b.execute('''CREATE TABLE empires(id TEXT PRIMARY KEY, name TEXT NOT NULL,
      logo_path TEXT, description TEXT, emperor_id TEXT,
      is_human_empire INTEGER DEFAULT 0, activity_level INTEGER DEFAULT 3,
      recruiting_open INTEGER DEFAULT 1, created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE regions(id TEXT PRIMARY KEY, empire_id TEXT NOT NULL,
      name TEXT NOT NULL, description TEXT, head_id TEXT, vice_id TEXT,
      is_frozen INTEGER DEFAULT 0, recruiting_open INTEGER DEFAULT 1,
      created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE teams(id TEXT PRIMARY KEY, region_id TEXT NOT NULL,
      name TEXT NOT NULL, logo_path TEXT, head_id TEXT, vice_id TEXT,
      is_frozen INTEGER DEFAULT 0, recruiting_open INTEGER DEFAULT 1,
      created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE ranks(id TEXT PRIMARY KEY, name TEXT NOT NULL,
      level INTEGER NOT NULL, min_stars INTEGER DEFAULT 0,
      unique_scope TEXT, unique_slot TEXT, sort_order INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE characters(id TEXT PRIMARY KEY, name TEXT NOT NULL,
      avatar_path TEXT, personality TEXT, style TEXT DEFAULT 'casual',
      is_human INTEGER DEFAULT 0, empire_id TEXT, region_id TEXT,
      team_id TEXT, rank_id TEXT, stars INTEGER DEFAULT 0,
      status TEXT DEFAULT 'active', last_active_at INTEGER,
      created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE rooms(id TEXT PRIMARY KEY, name TEXT NOT NULL,
      type TEXT NOT NULL, empire_id TEXT, region_id TEXT, team_id TEXT,
      is_secret INTEGER DEFAULT 0, created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE room_members(room_id TEXT NOT NULL,
      character_id TEXT NOT NULL, joined_at INTEGER NOT NULL,
      PRIMARY KEY(room_id, character_id))''');
    b.execute('''CREATE TABLE messages(id TEXT PRIMARY KEY, room_id TEXT NOT NULL,
      character_id TEXT NOT NULL, content TEXT NOT NULL,
      reply_to_id TEXT, created_at INTEGER NOT NULL)''');
    b.execute('CREATE INDEX idx_msg ON messages(room_id, created_at DESC)');
    b.execute('''CREATE TABLE reactions(id TEXT PRIMARY KEY,
      message_id TEXT NOT NULL, character_id TEXT NOT NULL,
      emoji TEXT NOT NULL, created_at INTEGER NOT NULL,
      UNIQUE(message_id, character_id, emoji))''');
    b.execute('''CREATE TABLE tasks(id TEXT PRIMARY KEY, title TEXT NOT NULL,
      description TEXT, required_rank_level INTEGER DEFAULT 0,
      team_id TEXT, region_id TEXT, assigned_character_id TEXT,
      status TEXT DEFAULT 'pending', result TEXT,
      created_at INTEGER NOT NULL, started_at INTEGER,
      completed_at INTEGER)''');
    b.execute('''CREATE TABLE quizzes(id TEXT PRIMARY KEY,
      question TEXT NOT NULL, answer TEXT NOT NULL, category TEXT,
      difficulty INTEGER DEFAULT 1, created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE competitions(id TEXT PRIMARY KEY,
      team_a_id TEXT NOT NULL, team_b_id TEXT NOT NULL,
      duration_minutes INTEGER DEFAULT 15, status TEXT DEFAULT 'pending',
      score_a INTEGER DEFAULT 0, score_b INTEGER DEFAULT 0,
      started_at INTEGER, ended_at INTEGER, created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE decrees(id TEXT PRIMARY KEY, title TEXT NOT NULL,
      content TEXT NOT NULL, status TEXT DEFAULT 'new', target_scope TEXT,
      issued_by TEXT NOT NULL, created_at INTEGER NOT NULL,
      completed_at INTEGER)''');
    b.execute('''CREATE TABLE laws(id TEXT PRIMARY KEY, title TEXT NOT NULL,
      content TEXT NOT NULL, status TEXT DEFAULT 'active',
      effective_from INTEGER NOT NULL, effective_to INTEGER,
      applies_to TEXT, version INTEGER DEFAULT 1,
      created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE violations(id TEXT PRIMARY KEY,
      character_id TEXT NOT NULL, law_id TEXT, description TEXT NOT NULL,
      severity TEXT DEFAULT 'minor', reporter_id TEXT, action_taken TEXT,
      created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE notifications(id TEXT PRIMARY KEY,
      type TEXT NOT NULL, title TEXT NOT NULL, body TEXT, related_id TEXT,
      is_read INTEGER DEFAULT 0, created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE audit_log(id TEXT PRIMARY KEY, actor_id TEXT,
      action TEXT NOT NULL, target_type TEXT, target_id TEXT,
      details TEXT, created_at INTEGER NOT NULL)''');
    b.execute('''CREATE TABLE world_state(id INTEGER PRIMARY KEY CHECK(id=1),
      is_running INTEGER DEFAULT 0, speed_level INTEGER DEFAULT 3,
      last_saved_at INTEGER)''');
    b.execute('INSERT INTO world_state(id) VALUES(1)');
    await b.commit(noResult: true);
  }
  static Future<void> reset() async {
    final path = p.join(await getDatabasesPath(), 'empires.db');
    await _db?.close(); _db = null;
    await deleteDatabase(path);
  }
}

// ═══════════════════ AI ENGINE ═══════════════════
class AiRequest {
  final Map<String, dynamic> character, room;
  final List<Map<String, dynamic>> messages;
  final String? instruction;
  AiRequest({required this.character, required this.room,
    required this.messages, this.instruction});
}
class AiResponse {
  final String text;
  final List<String> reactions;
  AiResponse({required this.text, this.reactions = const []});
}
abstract class AiEngine {
  Future<AiResponse> generate(AiRequest r);
}
class TemplateAiEngine implements AiEngine {
  final _rng = Random();
  Future<AiResponse> generate(AiRequest req) async {
    await Future.delayed(Duration(milliseconds: 300 + _rng.nextInt(600)));
    final style = req.character['style'] as String? ?? 'casual';
    final name = req.character['name'] as String? ?? 'عضو';
    if (req.messages.isEmpty) return AiResponse(text: _greet(style, name));
    final last = req.messages.last;
    if (last['character_id'] == req.character['id']) return AiResponse(text: '');
    final text = last['content'] as String? ?? '';
    if (text.contains('؟') || text.contains('?'))
      return AiResponse(text: _ans(style), reactions: _pick(1));
    return AiResponse(text: _rep(style), reactions: _pick(2));
  }
  String _greet(String s, String n) {
    final m = {
      'formal': ['السلام عليكم، $n في الخدمة.', 'تحية طيبة، جاهز للتوجيهات.'],
      'casual': ['أهلاً! $n هنا 👋', 'هلا والله'],
      'aggressive': ['وصلت. خلونا نبدأ.', '$n موجود.'],
      'helpful': ['السلام عليكم، $n جاهز للمساعدة.', 'تحت أمركم.'],
    };
    return m[s]![_rng.nextInt(m[s]!.length)];
  }
  String _ans(String s) {
    final m = {
      'formal': ['سؤال مهم.', 'الإجابة تستند للقوانين.'],
      'casual': ['همم 🤔', 'بصراحة؟ يحتاج نقاش.'],
      'aggressive': ['الجواب واضح.', 'القرار محسوم.'],
      'helpful': ['سؤال ممتاز.', 'دعني أوضح.'],
    };
    return m[s]![_rng.nextInt(m[s]!.length)];
  }
  String _rep(String s) {
    final m = {
      'formal': ['كلامك في محله.', 'أقترح رفعه للإدارة.'],
      'casual': ['اتفق معك 💯', 'كلامك صح.', 'خلينا نشوف.'],
      'aggressive': ['هذا مو كافي.', 'خلونا نحسم.'],
      'helpful': ['أقدر أساعد.', 'فكرة جيدة.'],
    };
    return m[s]![_rng.nextInt(m[s]!.length)];
  }
  List<String> _pick(int n) {
    const p = ['👍','❤️','🔥','😮','😂','👏','💯','🙏'];
    final o = <String>{};
    while (o.length < n) o.add(p[_rng.nextInt(p.length)]);
    return o.toList();
  }
}

class AiQueue {
  final AiEngine _engine;
  final _q = <_Task>[];
  bool _busy = false;
  AiQueue(this._engine);
  bool get isBusy => _busy;
  Future<AiResponse> enqueue({required String characterId,
      required String roomId, int priority = 5}) {
    final t = _Task(characterId, roomId, priority, Completer<AiResponse>());
    _q.add(t); _q.sort((a,b) => b.priority.compareTo(a.priority));
    _drain(); return t.completer.future;
  }
  void _drain() async {
    if (_busy) return; _busy = true;
    while (_q.isNotEmpty) {
      final t = _q.removeAt(0);
      try {
        final db = await AppDatabase.instance;
        final ch = await db.query('characters', where: 'id = ?',
          whereArgs: [t.characterId], limit: 1);
        final rm = await db.query('rooms', where: 'id = ?',
          whereArgs: [t.roomId], limit: 1);
        if (ch.isEmpty || rm.isEmpty) { t.completer.complete(AiResponse(text: '')); continue; }
        final msgs = await db.query('messages', where: 'room_id = ?',
          whereArgs: [t.roomId], orderBy: 'created_at DESC', limit: 15);
        t.completer.complete(await _engine.generate(AiRequest(
          character: ch.first, room: rm.first,
          messages: msgs.reversed.toList())));
      } catch (_) { t.completer.complete(AiResponse(text: '')); }
    }
    _busy = false;
  }
}
class _Task {
  final String characterId, roomId;
  final int priority;
  final Completer<AiResponse> completer;
  _Task(this.characterId, this.roomId, this.priority, this.completer);
}

// ═══════════════════ SERVICES ═══════════════════
class NotifSvc {
  static Future<void> push({required String type, required String title,
      String? body, String? relatedId}) async {
    final db = await AppDatabase.instance;
    await db.insert('notifications', {
      'id': const Uuid().v4(), 'type': type, 'title': title,
      'body': body, 'related_id': relatedId,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }
}

class PromotionSvc {
  static Future<void> evalAll() async {
    final db = await AppDatabase.instance;
    final cs = await db.query('characters', where: 'is_human = 0');
    for (final c in cs) await _try(c);
  }
  static Future<void> _try(Map<String, dynamic> c) async {
    final db = await AppDatabase.instance;
    final stars = c['stars'] as int;
    final curId = c['rank_id'] as String?;
    if (curId == null) return;
    final cur = await db.query('ranks', where: 'id = ?',
      whereArgs: [curId], limit: 1);
    if (cur.isEmpty) return;
    final lvl = cur.first['level'] as int;
    final next = await db.query('ranks', where: 'level > ?',
      whereArgs: [lvl], orderBy: 'level ASC', limit: 1);
    if (next.isEmpty) return;
    final n = next.first;
    if (stars < (n['min_stars'] as int)) return;
    final scope = n['unique_scope'] as String?;
    if (scope == 'team' && n['unique_slot'] != null) {
      final tid = c['team_id']; if (tid == null) return;
      if ((await db.query('characters', where: 'team_id = ? AND rank_id = ?',
        whereArgs: [tid, n['id']])).isNotEmpty) return;
    }
    if (scope == 'empire' && n['unique_slot'] != null) {
      final eid = c['empire_id']; if (eid == null) return;
      if ((await db.query('characters', where: 'empire_id = ? AND rank_id = ?',
        whereArgs: [eid, n['id']])).isNotEmpty) return;
    }
    await db.update('characters', {'rank_id': n['id']},
      where: 'id = ?', whereArgs: [c['id']]);
    await NotifSvc.push(type: 'promotion', title: 'ترقية',
      body: '${c['name']} → ${n['name']}', relatedId: c['id'] as String);
    await db.insert('audit_log', {'id': const Uuid().v4(),
      'actor_id': 'system', 'action': 'promote', 'target_type': 'character',
      'target_id': c['id'], 'details': '${c['name']} → ${n['name']}',
      'created_at': DateTime.now().millisecondsSinceEpoch});
  }
  static Future<void> award(String id, int d) async {
    final db = await AppDatabase.instance;
    await db.rawUpdate(
      'UPDATE characters SET stars = MAX(0, stars + ?) WHERE id = ?', [d, id]);
  }
}

class TaskSvc {
  static final _rng = Random();
  static const _t = ['مراجعة تقارير', 'إعداد خطة', 'تدريب عضو',
    'تحليل أداء', 'تنظيم فعالية', 'توثيق إنجازات'];
  static Future<void> assign() async {
    final db = await AppDatabase.instance;
    if ((await db.query('tasks', where: "status='pending'", limit: 20)).length < 10)
      await _gen();
    final ps = await db.query('tasks',
      where: "status='pending' AND assigned_character_id IS NULL", limit: 5);
    for (final t in ps) {
      final tid = t['team_id']; if (tid == null) continue;
      final el = await db.query('characters',
        where: 'team_id = ? AND is_human = 0 AND status IN ("active","participant")',
        whereArgs: [tid], limit: 20);
      if (el.isEmpty) continue;
      final c = el[_rng.nextInt(el.length)];
      await db.update('tasks', {
        'assigned_character_id': c['id'], 'status': 'in_progress',
        'started_at': DateTime.now().millisecondsSinceEpoch,
      }, where: 'id = ?', whereArgs: [t['id']]);
    }
    final ip = await db.query('tasks', where: "status='in_progress'", limit: 10);
    for (final t in ip) {
      final st = t['started_at'] as int?;
      if (st == null || DateTime.now().millisecondsSinceEpoch - st < 60000) continue;
      final ok = _rng.nextDouble() < 0.85;
      final cid = t['assigned_character_id'] as String?;
      if (ok) {
        await db.update('tasks', {'status': 'completed',
          'completed_at': DateTime.now().millisecondsSinceEpoch,
          'result': 'أُنجزت'}, where: 'id = ?', whereArgs: [t['id']]);
        if (cid != null) await PromotionSvc.award(cid, 3);
      } else {
        await db.update('tasks', {'status': 'failed',
          'completed_at': DateTime.now().millisecondsSinceEpoch,
          'result': 'فشل', 'assigned_character_id': null},
          where: 'id = ?', whereArgs: [t['id']]);
      }
    }
  }
  static Future<void> _gen() async {
    final db = await AppDatabase.instance;
    final ts = await db.query('teams', limit: 20);
    if (ts.isEmpty) return;
    final t = ts[_rng.nextInt(ts.length)];
    await db.insert('tasks', {'id': const Uuid().v4(),
      'title': _t[_rng.nextInt(_t.length)], 'description': 'مهمة تلقائية',
      'required_rank_level': 1, 'team_id': t['id'], 'region_id': t['region_id'],
      'status': 'pending', 'created_at': DateTime.now().millisecondsSinceEpoch});
  }
}

class ActivitySvc {
  static final _rng = Random();
  static Future<void> quizRound() async {
    final db = await AppDatabase.instance;
    final qs = await db.query('quizzes', limit: 100);
    if (qs.isEmpty) return;
    final q = qs[_rng.nextInt(qs.length)];
    final rms = await db.query('rooms',
      where: 'is_secret = 0 AND type = "chat"', limit: 10);
    if (rms.isEmpty) return;
    final rm = rms[_rng.nextInt(rms.length)];
    final ms = await db.rawQuery('''SELECT c.* FROM characters c
      JOIN room_members rm ON rm.character_id = c.id
      WHERE rm.room_id = ? AND c.is_human = 0 LIMIT 15''', [rm['id']]);
    if (ms.length < 2) return;
    final a = ms[_rng.nextInt(ms.length)];
    final b = ms[_rng.nextInt(ms.length)];
    if (a['id'] == b['id']) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('messages', {'id': const Uuid().v4(), 'room_id': rm['id'],
      'character_id': a['id'], 'content': '❓ ${q['question']}', 'created_at': now});
    await Future.delayed(const Duration(seconds: 2));
    final ok = _rng.nextDouble() < 0.7;
    await db.insert('messages', {'id': const Uuid().v4(), 'room_id': rm['id'],
      'character_id': b['id'],
      'content': ok ? '✅ ${q['answer']}' : '❌ ما أدري',
      'created_at': DateTime.now().millisecondsSinceEpoch});
    if (ok) await PromotionSvc.award(b['id'] as String, 2);
  }
}

class DecreeSvc {
  static Future<void> issue({required String title, required String content,
      required String by}) async {
    final db = await AppDatabase.instance;
    final id = const Uuid().v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('decrees', {'id': id, 'title': title, 'content': content,
      'status': 'new', 'issued_by': by, 'created_at': now});
    final rms = await db.query('rooms', where: 'type="decrees"', limit: 1);
    if (rms.isNotEmpty) await db.insert('messages', {'id': const Uuid().v4(),
      'room_id': rms.first['id'], 'character_id': by,
      'content': '📜 $title\n\n$content', 'created_at': now});
  }
  static Future<void> updateStatus(String id, String s) async {
    final db = await AppDatabase.instance;
    await db.update('decrees', {'status': s,
      'completed_at': s == 'completed' ? DateTime.now().millisecondsSinceEpoch : null},
      where: 'id = ?', whereArgs: [id]);
  }
}

class LawSvc {
  static Future<void> create({required String title, required String content}) async {
    final db = await AppDatabase.instance;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('laws', {'id': const Uuid().v4(), 'title': title,
      'content': content, 'status': 'active', 'effective_from': now,
      'version': 1, 'created_at': now});
  }
  static Future<void> toggle(String id) async {
    final db = await AppDatabase.instance;
    final r = await db.query('laws', where: 'id = ?', whereArgs: [id], limit: 1);
    if (r.isEmpty) return;
    final s = r.first['status'] == 'active' ? 'suspended' : 'active';
    await db.update('laws', {'status': s}, where: 'id = ?', whereArgs: [id]);
  }
}

class MemorySvc {
  static Future<void> refresh() async {
    final db = await AppDatabase.instance;
    final bs = await db.query('characters',
      where: 'is_human=0 AND status="active"', limit: 100);
    for (final b in bs) await _sum(b['id'] as String);
  }
  static Future<void> _sum(String id) async {
    final db = await AppDatabase.instance;
    final ms = await db.rawQuery('''SELECT m.content FROM messages m
      JOIN room_members rm ON rm.room_id = m.room_id
      WHERE rm.character_id = ? ORDER BY m.created_at DESC LIMIT 15''', [id]);
    if (ms.isEmpty) return;
    final t = ms.map((m) => (m['content'] as String).split(' ').take(3).join(' '))
      .take(5).join(' • ');
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('audit_log', {'id': 'mem_${id}_$now', 'actor_id': id,
      'action': 'memory_update', 'details': t, 'created_at': now});
  }
}

class CompetitionSvc {
  static final _rng = Random();
  static final _timers = <String, Timer>{};
  static Future<String> start({required String a, required String b, required int min}) async {
    final db = await AppDatabase.instance;
    final id = const Uuid().v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('competitions', {'id': id, 'team_a_id': a, 'team_b_id': b,
      'duration_minutes': min, 'status': 'running', 'started_at': now,
      'created_at': now});
    _run(id, a, b, min * 60);
    return id;
  }
  static void _run(String id, String a, String b, int total) {
    int el = 0;
    _timers[id] = Timer.periodic(const Duration(seconds: 5), (t) async {
      el += 5;
      if (el >= total) { t.cancel(); _timers.remove(id); await _finish(id, a, b); return; }
      await _ask(id, a, b);
    });
  }
  static Future<void> _ask(String id, String a, String b) async {
    final db = await AppDatabase.instance;
    final qs = await db.query('quizzes', limit: 50);
    if (qs.isEmpty) return;
    final tid = _rng.nextBool() ? a : b;
    final ms = await db.query('characters',
      where: 'team_id = ? AND is_human = 0 AND status="active"',
      whereArgs: [tid], limit: 10);
    if (ms.isEmpty) return;
    final r = ms[_rng.nextInt(ms.length)];
    final ok = _rng.nextDouble() < 0.6;
    final comp = await db.query('competitions', where: 'id = ?',
      whereArgs: [id], limit: 1);
    if (comp.isEmpty) return;
    final col = tid == a ? 'score_a' : 'score_b';
    await db.update('competitions',
      {col: (comp.first[col] as int) + (ok ? 2 : 0)},
      where: 'id = ?', whereArgs: [id]);
    if (ok) await PromotionSvc.award(r['id'] as String, 1);
  }
  static Future<void> _finish(String id, String a, String b) async {
    final db = await AppDatabase.instance;
    final c = await db.query('competitions', where: 'id = ?',
      whereArgs: [id], limit: 1);
    if (c.isEmpty) return;
    final sa = c.first['score_a'] as int, sb = c.first['score_b'] as int;
    final w = sa > sb ? a : sb > sa ? b : null;
    final tA = await db.query('teams', where: 'id = ?', whereArgs: [a], limit: 1);
    final tB = await db.query('teams', where: 'id = ?', whereArgs: [b], limit: 1);
    await db.update('competitions', {'status': 'completed',
      'ended_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?', whereArgs: [id]);
    final wn = w == a ? tA.first['name'] : w == b ? tB.first['name'] : 'تعادل';
    await NotifSvc.push(type: 'competition', title: 'انتهت مسابقة',
      body: 'الفائز: $wn ($sa-$sb)');
  }
  static Future<void> stop(String id) async {
    _timers[id]?.cancel(); _timers.remove(id);
    final db = await AppDatabase.instance;
    await db.update('competitions', {'status': 'cancelled'},
      where: 'id = ?', whereArgs: [id]);
  }
}

class ViolationSvc {
  static Future<void> record({required String charId,
      required String desc, String sev = 'minor'}) async {
    final db = await AppDatabase.instance;
    final now = DateTime.now().millisecondsSinceEpoch;
    final ls = await db.query('laws',
      where: 'status="active" AND effective_from <= ?',
      whereArgs: [now], orderBy: 'effective_from DESC', limit: 1);
    final lid = ls.isNotEmpty ? ls.first['id'] as String : null;
    final pen = {'minor': 2, 'moderate': 5, 'severe': 15}[sev] ?? 2;
    await db.insert('violations', {'id': const Uuid().v4(),
      'character_id': charId, 'law_id': lid, 'description': desc,
      'severity': sev, 'action_taken': 'خصم $pen نجمة', 'created_at': now});
    await PromotionSvc.award(charId, -pen);
    await NotifSvc.push(type: 'violation', title: 'مخالفة',
      body: '$desc (خصم $pen)');
  }
}

class MarketingSvc {
  static final _rng = Random();
  static const _n = ['سعد','منصور','عادل','عصام','غسان','جواد','نبيل','حسام',
    'رافت','صلاح','وصفي','هاني','فادي','جهاد','زكي','مروان'];
  static const _s = ['formal','casual','aggressive','helpful'];
  static Future<int> distribute() async {
    final db = await AppDatabase.instance;
    final count = 1 + _rng.nextInt(3);
    int added = 0;
    for (int i = 0; i < count; i++) {
      final ts = await db.rawQuery('''SELECT t.* FROM teams t
        JOIN regions r ON r.id = t.region_id
        JOIN empires e ON e.id = r.empire_id
        WHERE t.is_frozen=0 AND t.recruiting_open=1
          AND r.is_frozen=0 AND r.recruiting_open=1
          AND e.recruiting_open=1''');
      if (ts.isEmpty) continue;
      final t = ts[_rng.nextInt(ts.length)];
      final reg = await db.query('regions',
        where: 'id = ?', whereArgs: [t['region_id']], limit: 1);
      if (reg.isEmpty) continue;
      final eid = reg.first['empire_id'] as String;
      final mr = await db.query('ranks', where: 'level=1', limit: 1);
      if (mr.isEmpty) continue;
      final bid = const Uuid().v4();
      final name = _n[_rng.nextInt(_n.length)];
      await db.insert('characters', {'id': bid,
        'name': '$name-${DateTime.now().millisecond}',
        'personality': 'عضو تسويق', 'style': _s[_rng.nextInt(_s.length)],
        'is_human': 0, 'empire_id': eid, 'region_id': t['region_id'],
        'team_id': t['id'], 'rank_id': mr.first['id'], 'stars': 0,
        'status': 'active', 'created_at': DateTime.now().millisecondsSinceEpoch});
      added++;
      final gr = await db.query('rooms',
        where: 'type="chat" AND empire_id = ?', whereArgs: [eid], limit: 1);
      if (gr.isNotEmpty) await db.insert('room_members',
        {'room_id': gr.first['id'], 'character_id': bid,
          'joined_at': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.ignore);
      await NotifSvc.push(type: 'recruitment', title: 'عضو جديد',
        body: '$name انضم إلى ${t['name']}');
    }
    return added;
  }
}

class LeaderboardSvc {
  static Future<List<Map<String, dynamic>>> teams() async {
    final db = await AppDatabase.instance;
    return db.rawQuery('''SELECT t.id, t.name, r.name region_name,
      COUNT(c.id) members, COALESCE(SUM(c.stars),0) total_stars
      FROM teams t JOIN regions r ON r.id = t.region_id
      LEFT JOIN characters c ON c.team_id = t.id AND c.is_human = 0
      GROUP BY t.id ORDER BY total_stars DESC LIMIT 50''');
  }
  static Future<List<Map<String, dynamic>>> empires() async {
    final db = await AppDatabase.instance;
    return db.rawQuery('''SELECT e.id, e.name,
      (SELECT COUNT(*) FROM characters c WHERE c.empire_id = e.id AND c.is_human=0) members,
      COALESCE((SELECT SUM(c.stars) FROM characters c WHERE c.empire_id = e.id AND c.is_human=0),0) total_stars
      FROM empires e ORDER BY total_stars DESC LIMIT 50''');
  }
  static Future<List<Map<String, dynamic>>> members() async {
    final db = await AppDatabase.instance;
    return db.rawQuery('''SELECT c.id, c.name, c.stars, r.name rank_name,
      t.name team_name FROM characters c
      LEFT JOIN ranks r ON r.id = c.rank_id
      LEFT JOIN teams t ON t.id = c.team_id
      WHERE c.is_human=0 ORDER BY c.stars DESC LIMIT 100''');
  }
}

class EmperorEntrySvc {
  static Future<void> enter(String teamId, String empId) async {
    final db = await AppDatabase.instance;
    final now = DateTime.now().millisecondsSinceEpoch;
    final pr = await db.query('rooms', where: 'type="parliament"', limit: 1);
    if (pr.isNotEmpty) await db.insert('messages', {'id': 'ent_$now',
      'room_id': pr.first['id'], 'character_id': empId,
      'content': '📢 الإمبراطور دخل فريقاً', 'created_at': now});
    await db.update('characters', {'status': 'silent'},
      where: 'team_id = ? AND is_human = 0', whereArgs: [teamId]);
    final t = await db.query('teams', where: 'id = ?', whereArgs: [teamId], limit: 1);
    if (t.isNotEmpty) {
      for (final id in [t.first['head_id'], t.first['vice_id']]) {
        if (id != null) await db.update('characters', {'status': 'participant'},
          where: 'id = ?', whereArgs: [id]);
      }
    }
    await NotifSvc.push(type: 'emperor_entry', title: 'دخول الإمبراطور',
      body: 'الإمبراطور في الفريق');
  }
}

// ═══════════════════ SEED ═══════════════════
class SeedData {
  static Future<void> ensure() async {
    final db = await AppDatabase.instance;
    if ((await db.query('empires', limit: 1)).isNotEmpty) return;
    const u = Uuid();
    final now = DateTime.now().millisecondsSinceEpoch;
    const ranks = [
      ('عضو',1,0,null,null),('عضو نشيط',2,10,null,null),
      ('عضو متميز',3,25,null,null),('مساعد',4,45,null,null),
      ('مشرف',5,75,null,null),('مشرف أول',6,110,null,null),
      ('نائب مشرف',7,150,null,null),
      ('رئيس فريق',8,200,'team','team_head'),
      ('نائب رئيس فريق',9,230,'team','team_vice'),
      ('مستشار 1',10,240,'empire','advisor_1'),
      ('مستشار 2',11,300,'empire','advisor_2'),
      ('نائب إمبراطور',12,1000,null,null),
    ];
    final rankIds = <String, String>{};
    for (final r in ranks) {
      final id = u.v4();
      await db.insert('ranks', {'id': id, 'name': r.$1, 'level': r.$2,
        'min_stars': r.$3, 'unique_scope': r.$4, 'unique_slot': r.$5,
        'sort_order': r.$2});
      rankIds[r.$1] = id;
    }
    final eid = u.v4(), empId = u.v4();
    await db.insert('characters', {'id': empId, 'name': 'الإمبراطور',
      'is_human': 1, 'style': 'formal', 'status': 'active', 'stars': 9999,
      'created_at': now});
    await db.insert('empires', {'id': eid, 'name': 'الإمبراطورية الأولى',
      'description': 'إمبراطوريتك', 'emperor_id': empId,
      'is_human_empire': 1, 'created_at': now});
    await db.update('characters', {'empire_id': eid}, where: 'id = ?', whereArgs: [empId]);
    for (final name in ['إمبراطورية الشمال','إمبراطورية الجنوب','إمبراطورية الشرق']) {
      final oe = u.v4(), oeEmp = u.v4();
      await db.insert('characters', {'id': oeEmp, 'name': 'إمبراطور $name',
        'is_human': 0, 'style': 'formal', 'status': 'active', 'stars': 5000,
        'empire_id': oe, 'created_at': now});
      await db.insert('empires', {'id': oe, 'name': name,
        'emperor_id': oeEmp, 'is_human_empire': 0, 'created_at': now});
      for (int i = 0; i < 2; i++) {
        final rid = u.v4();
        await db.insert('regions', {'id': rid, 'empire_id': oe,
          'name': 'إقليم $name ${i+1}', 'created_at': now});
        for (int j = 0; j < 2; j++) {
          final tid = u.v4();
          await db.insert('teams', {'id': tid, 'region_id': rid,
            'name': 'فريق $name ${i+1}-${j+1}', 'created_at': now});
          for (int k = 0; k < 3; k++) {
            await db.insert('characters', {'id': u.v4(),
              'name': 'عضو-${i+1}-${j+1}-${k+1}',
              'style': ['formal','casual','aggressive','helpful'][(i+j+k)%4],
              'is_human': 0, 'empire_id': oe, 'region_id': rid,
              'team_id': tid, 'rank_id': rankIds['عضو'],
              'stars': 5+k*3, 'status': 'active', 'created_at': now});
          }
        }
      }
    }
    final myRegs = [('المماليك','فرسان الانضباط'),('الأساطير','أرض الأساطير')];
    final myRids = <String>[];
    for (final r in myRegs) {
      final rid = u.v4(); myRids.add(rid);
      await db.insert('regions', {'id': rid, 'empire_id': eid,
        'name': r.$1, 'description': r.$2, 'created_at': now});
    }
    final teamsSpec = [
      (myRids[0], ['الفرسان','الصقور','الحرس','النخبة']),
      (myRids[1], ['التنين','العمالقة','الظلال','الأبطال']),
    ];
    final allTids = <String>[];
    for (final g in teamsSpec) {
      for (final tn in g.$2) {
        final tid = u.v4(); allTids.add(tid);
        await db.insert('teams', {'id': tid, 'region_id': g.$1,
          'name': tn, 'created_at': now});
      }
    }
    final names = ['زياد','خالد','طارق','سالم','فهد','ياسر','عمر','بلال',
      'حمزة','أنس','نادر','رامي','كريم','أمير','وليد','سيف',
      'ماجد','راشد','حسن','علي','مصطفى','يوسف','إبراهيم','عبدالله'];
    final styles = ['formal','casual','aggressive','helpful'];
    int idx = 0;
    for (final tid in allTids) {
      final tr = await db.query('teams', where: 'id = ?', whereArgs: [tid], limit: 1);
      final rid = tr.first['region_id'] as String;
      for (int i = 0; i < 3; i++) {
        await db.insert('characters', {'id': u.v4(),
          'name': names[idx % names.length], 'style': styles[idx % 4],
          'personality': 'شخصية مستقلة', 'is_human': 0, 'empire_id': eid,
          'region_id': rid, 'team_id': tid, 'rank_id': rankIds['عضو'],
          'stars': idx % 15, 'status': 'active', 'created_at': now});
        idx++;
      }
    }
    final rooms = [
      (u.v4(),'غرفة الإمبراطورية','chat',0),
      (u.v4(),'مجلس نواب الإمبراطور','parliament',0),
      (u.v4(),'مجلس الشيوخ السري','senate',1),
      (u.v4(),'الديوان الإمبراطوري للقرارات','decrees',0),
      (u.v4(),'مجموعة تسويق الإمبراطوريات','marketing',0),
      (u.v4(),'مجموعة تسويق الفرق','team_marketing',0),
    ];
    for (final r in rooms) {
      await db.insert('rooms', {'id': r.$1, 'name': r.$2, 'type': r.$3,
        'empire_id': eid, 'is_secret': r.$4, 'created_at': now});
      await db.insert('room_members', {'room_id': r.$1,
        'character_id': empId, 'joined_at': now});
    }
    final bots = await db.query('characters',
      where: 'is_human=0 AND empire_id = ?', whereArgs: [eid]);
    for (final b in bots) await db.insert('room_members',
      {'room_id': rooms[0].$1, 'character_id': b['id'], 'joined_at': now});
    final heads = await db.rawQuery('''SELECT id FROM characters
      WHERE empire_id = ? AND is_human = 0 ORDER BY stars DESC LIMIT 5''', [eid]);
    for (final h in heads) await db.insert('room_members',
      {'room_id': rooms[1].$1, 'character_id': h['id'], 'joined_at': now});
    final sen = await db.rawQuery('''SELECT id FROM characters
      WHERE empire_id = ? AND is_human = 0 ORDER BY stars DESC LIMIT 3 OFFSET 5''', [eid]);
    for (final s in sen) await db.insert('room_members',
      {'room_id': rooms[2].$1, 'character_id': s['id'], 'joined_at': now});
    const quizzes = [
      ('عاصمة الإمبراطورية الرومانية؟','روما'),('أول إمبراطور روماني؟','أغسطس'),
      ('أيام السنة الميلادية؟','365'),('أكبر كوكب؟','المشتري'),
      ('أطول سلسلة جبال؟','الأنديز'),('مؤلف رواية البؤساء؟','فيكتور هوجو'),
      ('الغاز الأكثر وفرة في الغلاف الجوي؟','النيتروجين'),
      ('عام سقوط الأندلس؟','1492'),('عاصمة اليابان؟','طوكيو'),
      ('مؤسس علم الجبر؟','الخوارزمي'),('أسرع حيوان بري؟','الفهد'),
      ('عدد لاعبي كرة القدم؟','11'),('أعمق نقطة في المحيطات؟','ماريانا'),
      ('قائد معركة حطين؟','صلاح الدين'),('أطول نهر؟','النيل'),
      ('وحدة قياس القوة؟','النيوتن'),('مؤلف القانون في الطب؟','ابن سينا'),
      ('أكبر قارة؟','آسيا'),('عام تأسيس الأمم المتحدة؟','1945'),
      ('الشاعر الملقب بأمير الشعراء؟','أحمد شوقي'),
      ('اللغة الأكثر تحدثاً؟','الصينية'),('أسنان الإنسان البالغ؟','32'),
      ('أعلى جبل؟','إيفرست'),('مكتشف قانون الجذب؟','إسحاق نيوتن'),
      ('أصغر دولة؟','الفاتيكان'),('عام معركة بدر؟','624م'),
      ('أقدم مسجد؟','قباء'),('أول خليفة أموي؟','معاوية'),
      ('وحدة قياس الحرارة؟','كلفن'),('عاصمة فرنسا؟','باريس'),
    ];
    for (int i = 0; i < quizzes.length; i++) {
      await db.insert('quizzes', {'id': u.v4(), 'question': quizzes[i].$1,
        'answer': quizzes[i].$2, 'category': 'عام',
        'difficulty': (i%3)+1, 'created_at': now});
    }
    await db.insert('laws', {'id': u.v4(), 'title': 'قانون الانضباط العام',
      'content': 'يلتزم كل عضو باحترام رؤسائه.', 'status': 'active',
      'effective_from': now, 'version': 1, 'created_at': now});
    await db.insert('notifications', {'id': u.v4(), 'type': 'system',
      'title': 'مرحباً بك', 'body': 'عالمك جاهز. اضغط تشغيل لبدء النشاط.',
      'created_at': now});
  }
}

// ═══════════════════ WORLD CONTROLLER ═══════════════════
class WorldController extends ChangeNotifier {
  final AiQueue _queue;
  final _uuid = const Uuid();
  final _rng = Random();
  bool _running = false;
  Timer? _chat, _quiz, _task;
  String? _activeRoom;
  int _speed = 3;
  WorldController(this._queue);
  bool get isRunning => _running;
  int get speed => _speed;
  void setActiveRoom(String? id) => _activeRoom = id;
  void setSpeed(int l) { _speed = l.clamp(1,6); notifyListeners();
    if (_running) _restart(); }
  Future<void> start() async {
    if (_running) return;
    _running = true;
    final db = await AppDatabase.instance;
    await db.update('world_state', {'is_running': 1}, where: 'id=1');
    _restart(); notifyListeners();
  }
  Future<void> stop() async {
    _running = false;
    _chat?.cancel(); _quiz?.cancel(); _task?.cancel();
    final db = await AppDatabase.instance;
    await db.update('world_state', {'is_running': 0}, where: 'id=1');
    notifyListeners();
  }
  void pauseForBackground() { _chat?.cancel(); _quiz?.cancel(); _task?.cancel(); }
  void resumeFromBackground() { if (_running) _restart(); }
  void _restart() {
    _chat?.cancel(); _quiz?.cancel(); _task?.cancel();
    final s = const {1:60,2:30,3:15,4:10,5:5,6:3}[_speed] ?? 15;
    _chat = Timer.periodic(Duration(seconds: s), (_) => _chatTick());
    _quiz = Timer.periodic(Duration(seconds: s*4), (_) => _quizTick());
    _task = Timer.periodic(Duration(seconds: s*6), (_) => _taskTick());
  }
  Future<void> _chatTick() async {
    if (!_running || _queue.isBusy) return;
    final db = await AppDatabase.instance;
    String? rid = _activeRoom;
    if (rid == null) {
      final rs = await db.query('rooms', where: 'is_secret=0',
        orderBy: 'created_at ASC', limit: 20);
      if (rs.isEmpty) return;
      rid = rs[_rng.nextInt(rs.length)]['id'] as String;
    }
    final ms = await db.rawQuery('''SELECT c.* FROM characters c
      JOIN room_members rm ON rm.character_id = c.id
      WHERE rm.room_id = ? AND c.is_human=0
        AND c.status IN ('active','participant') LIMIT 20''', [rid]);
    if (ms.isEmpty) return;
    final c = ms[_rng.nextInt(ms.length)];
    try {
      final r = await _queue.enqueue(characterId: c['id'] as String,
        roomId: rid, priority: rid == _activeRoom ? 10 : 5);
      if (r.text.trim().isEmpty) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.insert('messages', {'id': _uuid.v4(), 'room_id': rid,
        'character_id': c['id'], 'content': r.text, 'created_at': now});
      if (r.reactions.isNotEmpty) {
        final last = await db.query('messages', where: 'room_id = ?',
          whereArgs: [rid], orderBy: 'created_at DESC', limit: 1);
        if (last.isNotEmpty) {
          for (final e in r.reactions) {
            try {
              await db.insert('reactions', {'id': _uuid.v4(),
                'message_id': last.first['id'], 'character_id': c['id'],
                'emoji': e, 'created_at': now},
                conflictAlgorithm: ConflictAlgorithm.ignore);
            } catch (_) {}
          }
        }
      }
      notifyListeners();
    } catch (_) {}
  }
  Future<void> _quizTick() async {
    if (!_running) return;
    await ActivitySvc.quizRound(); notifyListeners();
  }
  Future<void> _taskTick() async {
    if (!_running) return;
    await TaskSvc.assign();
    await PromotionSvc.evalAll();
    await MemorySvc.refresh();
    if (_rng.nextInt(5) == 0) await MarketingSvc.distribute();
    notifyListeners();
  }
}

// ═══════════════════ PROVIDERS ═══════════════════
final aiEngineProvider = Provider<AiEngine>((_) => TemplateAiEngine());
final aiQueueProvider = Provider<AiQueue>((r) => AiQueue(r.read(aiEngineProvider)));
final worldProvider = ChangeNotifierProvider<WorldController>(
  (r) => WorldController(r.read(aiQueueProvider)));

// ═══════════════════ MAIN APP ═══════════════════
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDatabase.instance;
  await SeedData.ensure();
  runApp(const ProviderScope(child: EmpiresApp()));
}

class EmpiresApp extends ConsumerStatefulWidget {
  const EmpiresApp({super.key});
  @override
  ConsumerState<EmpiresApp> createState() => _AppS();
}
class _AppS extends ConsumerState<EmpiresApp> with WidgetsBindingObserver {
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    final w = ref.read(worldProvider);
    if (s == AppLifecycleState.paused || s == AppLifecycleState.detached)
      w.pauseForBackground();
    else if (s == AppLifecycleState.resumed) w.resumeFromBackground();
  }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'الإمبراطوريات', debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, brightness: Brightness.dark,
      colorSchemeSeed: const Color(0xFFD4AF37)),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (c, ch) => Directionality(textDirection: TextDirection.rtl, child: ch!),
    home: const ChatListPage(),
  );
}

// ═══════════════════ CHAT LIST ═══════════════════
class ChatListPage extends ConsumerStatefulWidget {
  const ChatListPage({super.key});
  @override
  ConsumerState<ChatListPage> createState() => _ChatListS();
}
class _ChatListS extends ConsumerState<ChatListPage> {
  List<Map<String, dynamic>> _rooms = [];
  String? _humanId;
  bool _loading = true;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    final h = await db.query('characters', where: 'is_human=1', limit: 1);
    if (h.isEmpty) return;
    _humanId = h.first['id'] as String;
    final all = await db.query('rooms', orderBy: 'created_at ASC');
    final vis = <Map<String, dynamic>>[];
    for (final r in all) {
      final m = await db.query('room_members',
        where: 'room_id = ?', whereArgs: [r['id']]);
      final ids = m.map((e) => e['character_id'] as String).toList();
      if (ids.contains(_humanId)) vis.add(r);
    }
    if (mounted) setState(() { _rooms = vis; _loading = false; });
  }
  Future<int> _cnt(String id) async {
    final db = await AppDatabase.instance;
    return ((await db.rawQuery(
      'SELECT COUNT(*) c FROM room_members WHERE room_id = ?', [id])
      ).first['c']) as int;
  }
  Future<String> _last(String id) async {
    final db = await AppDatabase.instance;
    final r = await db.query('messages', where: 'room_id = ?',
      whereArgs: [id], orderBy: 'created_at DESC', limit: 1);
    if (r.isEmpty) return 'لا رسائل';
    final c = r.first['content'] as String;
    return c.length > 50 ? '${c.substring(0, 50)}…' : c;
  }
  Future<int> _unread() async {
    final db = await AppDatabase.instance;
    return (await db.query('notifications', where: 'is_read=0')).length;
  }
  @override
  Widget build(BuildContext context) {
    final w = ref.watch(worldProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('الإمبراطوريات'),
        actions: [
          FutureBuilder<int>(future: _unread(), builder: (_, s) => Stack(
            children: [
              IconButton(icon: const Icon(Icons.notifications),
                onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const NotificationsPage()),
                ).then((_) => setState(() {}))),
              if ((s.data ?? 0) > 0)
                Positioned(right: 8, top: 8, child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(
                    color: Colors.red, shape: BoxShape.circle),
                  child: Text('${s.data}',
                    style: const TextStyle(fontSize: 9, color: Colors.white)))),
            ])),
          IconButton(icon: const Icon(Icons.dashboard_customize),
            onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const CommandCenterPage()),
            ).then((_) => _load())),
          IconButton(
            icon: Icon(w.isRunning ? Icons.pause_circle : Icons.play_circle,
              color: w.isRunning ? Colors.green : Colors.orange),
            onPressed: () async {
              w.isRunning ? await w.stop() : await w.start();
              if (mounted) setState(() {});
            }),
        ],
      ),
      body: _loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(onRefresh: _load, child: ListView.builder(
          itemCount: _rooms.length,
          itemBuilder: (c, i) {
            final r = _rooms[i];
            final sec = (r['is_secret'] as int) == 1;
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: sec ? Colors.deepPurple
                  : Theme.of(context).colorScheme.primaryContainer,
                child: Icon(_icon(r['type']),
                  color: sec ? Colors.white : null)),
              title: Row(children: [
                Expanded(child: Text(r['name'] as String,
                  style: const TextStyle(fontWeight: FontWeight.bold))),
                if (sec) const Icon(Icons.lock, size: 14, color: Colors.amber),
              ]),
              subtitle: FutureBuilder<String>(
                future: _last(r['id'] as String),
                builder: (_, s) => Text(s.data ?? '…',
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
              trailing: FutureBuilder<int>(
                future: _cnt(r['id'] as String),
                builder: (_, s) => Text('${s.data ?? 0}',
                  style: const TextStyle(fontSize: 12))),
              onTap: () async {
                ref.read(worldProvider).setActiveRoom(r['id'] as String);
                await Navigator.push(context, MaterialPageRoute(
                  builder: (_) => ChatRoomPage(
                    roomId: r['id'] as String,
                    roomName: r['name'] as String,
                    humanId: _humanId!)));
                ref.read(worldProvider).setActiveRoom(null);
                _load();
              },
            );
          })),
    );
  }
  IconData _icon(String t) {
    switch (t) {
      case 'senate': return Icons.shield_moon;
      case 'parliament': return Icons.account_balance;
      case 'decrees': return Icons.gavel;
      case 'marketing': return Icons.trending_up;
      case 'team_marketing': return Icons.campaign;
      default: return Icons.forum;
    }
  }
}

// ═══════════════════ CHAT ROOM ═══════════════════
class ChatRoomPage extends ConsumerStatefulWidget {
  final String roomId, roomName, humanId;
  const ChatRoomPage({super.key, required this.roomId,
    required this.roomName, required this.humanId});
  @override
  ConsumerState<ChatRoomPage> createState() => _ChatS();
}
class _ChatS extends ConsumerState<ChatRoomPage> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _uuid = const Uuid();
  List<Map<String, dynamic>> _msgs = [];
  final Map<String, Map<String, dynamic>> _chars = {};
  final Map<String, Map<String, dynamic>> _ranks = {};
  bool _loading = true;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    final ms = await db.query('messages', where: 'room_id = ?',
      whereArgs: [widget.roomId], orderBy: 'created_at DESC', limit: 100);
    final ids = ms.map((m) => m['character_id']).toSet().toList();
    if (ids.isNotEmpty) {
      final ph = List.filled(ids.length, '?').join(',');
      final cs = await db.query('characters', where: 'id IN ($ph)', whereArgs: ids);
      for (final c in cs) _chars[c['id'] as String] = c;
      final rids = cs.map((c) => c['rank_id']).whereType<String>().toSet().toList();
      if (rids.isNotEmpty) {
        final ph2 = List.filled(rids.length, '?').join(',');
        final rs = await db.query('ranks', where: 'id IN ($ph2)', whereArgs: rids);
        for (final r in rs) _ranks[r['id'] as String] = r;
      }
    }
    if (!mounted) return;
    setState(() { _msgs = ms.reversed.toList(); _loading = false; });
    _bottom();
  }
  void _bottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  });
  Future<void> _send() async {
    final t = _ctrl.text.trim();
    if (t.isEmpty) return;
    _ctrl.clear();
    final db = await AppDatabase.instance;
    final m = {'id': _uuid.v4(), 'room_id': widget.roomId,
      'character_id': widget.humanId, 'content': t,
      'created_at': DateTime.now().millisecondsSinceEpoch};
    await db.insert('messages', m);
    setState(() => _msgs.add(m));
    _bottom();
    await Future.delayed(const Duration(milliseconds: 500));
    final ms = await db.rawQuery('''SELECT c.* FROM characters c
      JOIN room_members rm ON rm.character_id = c.id
      WHERE rm.room_id = ? AND c.is_human=0 AND c.status='active'
      ORDER BY RANDOM() LIMIT 1''', [widget.roomId]);
    if (ms.isEmpty) return;
    final bot = ms.first;
    final q = ref.read(aiQueueProvider);
    final r = await q.enqueue(characterId: bot['id'] as String,
      roomId: widget.roomId, priority: 10);
    if (r.text.isEmpty) return;
    final rep = {'id': _uuid.v4(), 'room_id': widget.roomId,
      'character_id': bot['id'], 'content': r.text,
      'created_at': DateTime.now().millisecondsSinceEpoch};
    await db.insert('messages', rep);
    _chars[bot['id'] as String] = bot;
    await PromotionSvc.award(bot['id'] as String, 1);
    if (!mounted) return;
    setState(() => _msgs.add(rep));
    _bottom();
  }
  @override
  Widget build(BuildContext context) {
    final w = ref.watch(worldProvider);
    ref.listen(worldProvider, (_, __) => _load());
    return Scaffold(
      appBar: AppBar(title: Text(widget.roomName), actions: [
        IconButton(icon: Icon(w.isRunning ? Icons.pause : Icons.play_arrow),
          onPressed: () async {
            w.isRunning ? await w.stop() : await w.start();
          }),
      ]),
      body: Column(children: [
        Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
            controller: _scroll, padding: const EdgeInsets.all(8),
            itemCount: _msgs.length,
            itemBuilder: (c, i) {
              final m = _msgs[i];
              final ch = _chars[m['character_id']];
              final rk = _ranks[ch?['rank_id']];
              return _Bubble(msg: m, char: ch, rank: rk);
            })),
        SafeArea(child: Padding(padding: const EdgeInsets.all(8),
          child: Row(children: [
            Expanded(child: TextField(
              controller: _ctrl, textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              decoration: const InputDecoration(hintText: 'اكتب رسالة…',
                border: OutlineInputBorder(), isDense: true))),
            const SizedBox(width: 8),
            IconButton.filled(onPressed: _send, icon: const Icon(Icons.send)),
          ]))),
      ]),
    );
  }
}
class _Bubble extends StatelessWidget {
  final Map<String, dynamic> msg;
  final Map<String, dynamic>? char, rank;
  const _Bubble({required this.msg, this.char, this.rank});
  @override
  Widget build(BuildContext context) {
    final isH = char != null && (char!['is_human'] as int) == 1;
    final n = char?['name'] as String? ?? '؟';
    final rn = rank?['name'] as String?;
    final t = DateTime.fromMillisecondsSinceEpoch(msg['created_at'] as int);
    final ts = '${t.hour.toString().padLeft(2,'0')}:${t.minute.toString().padLeft(2,'0')}';
    return Align(
      alignment: isH ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78),
        decoration: BoxDecoration(
          color: isH ? Theme.of(context).colorScheme.primaryContainer
            : Colors.grey.shade800,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
            bottomLeft: Radius.circular(isH ? 2 : 12),
            bottomRight: Radius.circular(isH ? 12 : 2))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(radius: 10,
              backgroundColor: isH ? Colors.amber : Colors.blueGrey,
              child: Text(n.isNotEmpty ? n[0] : '؟',
                style: const TextStyle(fontSize: 10, color: Colors.black))),
            const SizedBox(width: 6),
            Text(n, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
            if (rn != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.amber.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(6)),
                child: Text(rn, style: const TextStyle(fontSize: 9, color: Colors.amber))),
            ],
            const SizedBox(width: 6),
            Text(ts, style: const TextStyle(fontSize: 9, color: Colors.grey)),
          ]),
          const SizedBox(height: 4),
          Text(msg['content'] as String),
        ]),
      ),
    );
  }
}

// ═══════════════════ COMMAND CENTER ═══════════════════
class CommandCenterPage extends ConsumerWidget {
  const CommandCenterPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(worldProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('مركز القيادة')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        _Sec(title: 'أ. إدارة الإمبراطورية', icon: Icons.castle, children: [
          _Btn(label: w.isRunning ? 'إيقاف العالم' : 'تشغيل العالم',
            icon: w.isRunning ? Icons.pause : Icons.play_arrow,
            color: w.isRunning ? Colors.orange : Colors.green,
            onTap: () async {
              w.isRunning ? await w.stop() : await w.start();
            }),
          _Btn(label: 'إعادة ضبط', icon: Icons.delete_forever,
            color: Colors.red, onTap: () => _reset(context)),
          _Btn(label: 'إعادة تسمية', icon: Icons.edit,
            onTap: () => _rename(context)),
        ]),
        _Sec(title: 'سرعة النشاط', icon: Icons.speed, children: [
          Wrap(spacing: 8, runSpacing: 8, children: List.generate(6, (i) {
            final labels = ['بطيء جداً','بطيء','متوسط','عادي','سريع','سريع جداً'];
            return ChoiceChip(label: Text(labels[i]),
              selected: w.speed == i+1, onSelected: (_) => w.setSpeed(i+1));
          })),
        ]),
        _Sec(title: 'ب. إدارة الأقاليم', icon: Icons.map, children: [
          _Btn(label: 'إدارة الأقاليم', icon: Icons.list,
            onTap: () => _go(context, const RegionsPage())),
        ]),
        _Sec(title: 'ج. إدارة الفرق', icon: Icons.groups, children: [
          _Btn(label: 'إدارة الفرق', icon: Icons.list,
            onTap: () => _go(context, const TeamsPage())),
        ]),
        _Sec(title: 'د. إدارة الأعضاء', icon: Icons.people, children: [
          _Btn(label: 'الأعضاء', icon: Icons.list,
            onTap: () => _go(context, const MembersPage())),
        ]),
        _Sec(title: 'هـ. المجالس', icon: Icons.account_balance, children: [
          _Btn(label: 'المجالس', icon: Icons.list,
            onTap: () => _go(context, const CouncilsPage())),
        ]),
        _Sec(title: 'و. القرارات والقوانين', icon: Icons.gavel, children: [
          _Btn(label: 'إصدار قرار', icon: Icons.add_task,
            onTap: () => _newDecree(context)),
          _Btn(label: 'القرارات', icon: Icons.list_alt,
            onTap: () => _go(context, const DecreesPage())),
          _Btn(label: 'إضافة قانون', icon: Icons.library_add,
            onTap: () => _newLaw(context)),
          _Btn(label: 'القوانين', icon: Icons.menu_book,
            onTap: () => _go(context, const LawsPage())),
        ]),
        _Sec(title: 'ز. البطولات', icon: Icons.emoji_events, children: [
          _Btn(label: 'المسابقات', icon: Icons.sports_kabaddi,
            onTap: () => _go(context, const CompetitionsPage())),
        ]),
        _Sec(title: 'ح. الإحصائيات', icon: Icons.bar_chart, children: [
          _Btn(label: 'لوحة الإحصائيات', icon: Icons.insights,
            onTap: () => _go(context, const StatsPage())),
          _Btn(label: 'التصنيفات', icon: Icons.leaderboard,
            onTap: () => _go(context, const LeaderboardPage())),
        ]),
        _Sec(title: 'ط. الأمن', icon: Icons.security, children: [
          _Btn(label: 'سجل التدقيق', icon: Icons.history,
            onTap: () => _go(context, const SecurityPage())),
          _Btn(label: 'المخالفات', icon: Icons.warning,
            onTap: () => _go(context, const ViolationsPage())),
        ]),
        _Sec(title: 'ي. البوتات', icon: Icons.smart_toy, children: [
          _Btn(label: 'التحكم بالبوتات', icon: Icons.smart_toy,
            onTap: () => _go(context, const BotControlPage())),
        ]),
        _Sec(title: 'التجنيد', icon: Icons.group_add, children: [
          _Btn(label: 'إدارة التجنيد', icon: Icons.group_add,
            onTap: () => _go(context, const RecruitmentPage())),
        ]),
      ]),
    );
  }
  void _go(BuildContext c, Widget w) =>
    Navigator.push(c, MaterialPageRoute(builder: (_) => w));
  Future<void> _reset(BuildContext c) async {
    final ok = await showDialog<bool>(context: c, builder: (_) => AlertDialog(
      title: const Text('إعادة ضبط كاملة'),
      content: const Text('سيتم حذف كل البيانات. متأكد؟'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تأكيد')),
      ]));
    if (ok == true) {
      await AppDatabase.reset();
      if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(
        const SnackBar(content: Text('تمت إعادة الضبط — أعد تشغيل التطبيق')));
    }
  }
  Future<void> _rename(BuildContext c) async {
    final n = TextEditingController();
    final ok = await showDialog<bool>(context: c, builder: (_) => AlertDialog(
      title: const Text('تغيير الاسم'),
      content: TextField(controller: n,
        decoration: const InputDecoration(labelText: 'الاسم الجديد')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
      ]));
    if (ok == true && n.text.isNotEmpty) {
      final db = await AppDatabase.instance;
      await db.update('empires', {'name': n.text}, where: 'is_human_empire=1');
    }
  }
  Future<void> _newDecree(BuildContext c) async {
    final t = TextEditingController(), x = TextEditingController();
    final ok = await showDialog<bool>(context: c, builder: (_) => AlertDialog(
      title: const Text('قرار جديد'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: t, decoration: const InputDecoration(labelText: 'العنوان')),
        TextField(controller: x, maxLines: 4,
          decoration: const InputDecoration(labelText: 'المحتوى')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('إصدار')),
      ]));
    if (ok == true && t.text.isNotEmpty) {
      final db = await AppDatabase.instance;
      final h = await db.query('characters', where: 'is_human=1', limit: 1);
      if (h.isNotEmpty) await DecreeSvc.issue(
        title: t.text, content: x.text, by: h.first['id'] as String);
    }
  }
  Future<void> _newLaw(BuildContext c) async {
    final t = TextEditingController(), x = TextEditingController();
    final ok = await showDialog<bool>(context: c, builder: (_) => AlertDialog(
      title: const Text('قانون جديد'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: t, decoration: const InputDecoration(labelText: 'العنوان')),
        TextField(controller: x, maxLines: 4,
          decoration: const InputDecoration(labelText: 'المحتوى')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('إضافة')),
      ]));
    if (ok == true && t.text.isNotEmpty)
      await LawSvc.create(title: t.text, content: x.text);
  }
}
class _Sec extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;
  const _Sec({required this.title, required this.icon, required this.children});
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    child: ExpansionTile(leading: Icon(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      children: [Padding(padding: const EdgeInsets.all(8),
        child: Wrap(spacing: 8, runSpacing: 8, children: children))]));
}
class _Btn extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color? color;
  final VoidCallback onTap;
  const _Btn({required this.label, required this.icon, this.color, required this.onTap});
  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
    onPressed: onTap, icon: Icon(icon, size: 18), label: Text(label),
    style: color != null ? FilledButton.styleFrom(
      backgroundColor: color!.withOpacity(0.2), foregroundColor: color) : null);
}

// ═══════════════════ REGIONS ═══════════════════
class RegionsPage extends StatefulWidget {
  const RegionsPage({super.key});
  @override
  State<RegionsPage> createState() => _S();
}
class _S extends State<RegionsPage> {
  List<Map<String, dynamic>> _l = [];
  bool _loading = true;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _l = await db.query('regions', orderBy: 'created_at DESC');
    if (mounted) setState(() => _loading = false);
  }
  Future<void> _add() async {
    final n = TextEditingController(), d = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (_) => AlertDialog(
      title: const Text('إقليم جديد'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: n, decoration: const InputDecoration(labelText: 'الاسم')),
        TextField(controller: d, decoration: const InputDecoration(labelText: 'الوصف')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إنشاء')),
      ]));
    if (ok == true && n.text.isNotEmpty) {
      final db = await AppDatabase.instance;
      final e = await db.query('empires', where: 'is_human_empire=1', limit: 1);
      if (e.isEmpty) return;
      await db.insert('regions', {'id': const Uuid().v4(),
        'empire_id': e.first['id'], 'name': n.text, 'description': d.text,
        'created_at': DateTime.now().millisecondsSinceEpoch});
      _load();
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('إدارة الأقاليم'),
      actions: [IconButton(icon: const Icon(Icons.add), onPressed: _add)]),
    body: _loading ? const Center(child: CircularProgressIndicator())
      : ListView.builder(itemCount: _l.length, itemBuilder: (c, i) {
        final r = _l[i];
        final fz = r['is_frozen'] == 1;
        return ListTile(
          leading: Icon(Icons.map, color: fz ? Colors.red : Colors.green),
          title: Text(r['name']),
          subtitle: Text(r['description'] ?? ''),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: Icon(fz ? Icons.lock_open : Icons.lock, size: 18),
              onPressed: () async {
                final db = await AppDatabase.instance;
                await db.update('regions', {'is_frozen': fz ? 0 : 1},
                  where: 'id = ?', whereArgs: [r['id']]);
                _load();
              }),
            IconButton(icon: const Icon(Icons.delete, size: 18, color: Colors.red),
              onPressed: () async {
                final ok = await showDialog<bool>(context: context,
                  builder: (_) => AlertDialog(
                    title: const Text('حذف إقليم'),
                    content: const Text('حذف كل الفرق التابعة؟'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context, false),
                        child: const Text('إلغاء')),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: Colors.red),
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('حذف')),
                    ]));
                if (ok == true) {
                  final db = await AppDatabase.instance;
                  await db.delete('regions', where: 'id = ?', whereArgs: [r['id']]);
                  _load();
                }
              }),
          ]));
      }));
}

// ═══════════════════ TEAMS ═══════════════════
class TeamsPage extends StatefulWidget {
  const TeamsPage({super.key});
  @override
  State<TeamsPage> createState() => _S();
}
class _S extends State<TeamsPage> {
  List<Map<String, dynamic>> _l = [];
  bool _loading = true;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _l = await db.rawQuery('''SELECT t.*, r.name region_name FROM teams t
      JOIN regions r ON r.id = t.region_id ORDER BY t.created_at DESC''');
    if (mounted) setState(() => _loading = false);
  }
  Future<void> _add() async {
    final db = await AppDatabase.instance;
    final rs = await db.query('regions');
    if (rs.isEmpty) return;
    final n = TextEditingController();
    String rid = rs.first['id'] as String;
    final ok = await showDialog<bool>(context: context,
      builder: (_) => StatefulBuilder(builder: (c, setS) => AlertDialog(
        title: const Text('فريق جديد'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: n, decoration: const InputDecoration(labelText: 'الاسم')),
          DropdownButtonFormField<String>(value: rid,
            items: rs.map((r) => DropdownMenuItem(
              value: r['id'] as String, child: Text(r['name'] as String))).toList(),
            onChanged: (v) => setS(() => rid = v!),
            decoration: const InputDecoration(labelText: 'الإقليم')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إنشاء')),
        ])));
    if (ok == true && n.text.isNotEmpty) {
      await db.insert('teams', {'id': const Uuid().v4(), 'region_id': rid,
        'name': n.text, 'created_at': DateTime.now().millisecondsSinceEpoch});
      _load();
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('إدارة الفرق'),
      actions: [IconButton(icon: const Icon(Icons.add), onPressed: _add)]),
    body: _loading ? const Center(child: CircularProgressIndicator())
      : ListView.builder(itemCount: _l.length, itemBuilder: (c, i) {
        final t = _l[i];
        final fz = t['is_frozen'] == 1;
        return ListTile(
          leading: Icon(Icons.groups, color: fz ? Colors.red : Colors.green),
          title: Text(t['name']),
          subtitle: Text('الإقليم: ${t['region_name']}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(icon: Icon(fz ? Icons.lock_open : Icons.lock, size: 18),
              onPressed: () async {
                final db = await AppDatabase.instance;
                await db.update('teams', {'is_frozen': fz ? 0 : 1},
                  where: 'id = ?', whereArgs: [t['id']]);
                _load();
              }),
            IconButton(icon: const Icon(Icons.delete, size: 18, color: Colors.red),
              onPressed: () async {
                final db = await AppDatabase.instance;
                await db.delete('teams', where: 'id = ?', whereArgs: [t['id']]);
                _load();
              }),
          ]));
      }));
}

// ═══════════════════ MEMBERS ═══════════════════
class MembersPage extends StatefulWidget {
  const MembersPage({super.key});
  @override
  State<MembersPage> createState() => _S();
}
class _S extends State<MembersPage> {
  List<Map<String, dynamic>> _l = [];
  bool _loading = true;
  String _q = '';
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _l = await db.rawQuery('''SELECT c.*, r.name rank_name, r.level rank_level,
      t.name team_name FROM characters c
      LEFT JOIN ranks r ON r.id = c.rank_id
      LEFT JOIN teams t ON t.id = c.team_id
      WHERE c.is_human=0 ORDER BY c.stars DESC LIMIT 300''');
    if (mounted) setState(() => _loading = false);
  }
  Future<void> _manage(Map<String, dynamic> m) async {
    final db = await AppDatabase.instance;
    await showDialog(context: context, builder: (_) => AlertDialog(
      title: Text(m['name']),
      content: SizedBox(width: 300, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('الرتبة: ${m['rank_name'] ?? '—'}'),
        Text('الفريق: ${m['team_name'] ?? '—'}'),
        Text('النجوم: ${m['stars']}'),
        Text('الحالة: ${m['status']}'),
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          FilledButton.tonalIcon(icon: const Icon(Icons.star, size: 16),
            label: const Text('+10'), onPressed: () async {
              await db.rawUpdate(
                'UPDATE characters SET stars = stars + 10 WHERE id = ?', [m['id']]);
              Navigator.pop(context); _load();
            }),
          FilledButton.tonalIcon(icon: const Icon(Icons.star_border, size: 16),
            label: const Text('-10'), onPressed: () async {
              await db.rawUpdate(
                'UPDATE characters SET stars = MAX(0, stars - 10) WHERE id = ?', [m['id']]);
              Navigator.pop(context); _load();
            }),
          FilledButton.tonalIcon(icon: const Icon(Icons.arrow_upward, size: 16),
            label: const Text('ترقية'), onPressed: () async {
              final n = await db.query('ranks', where: 'level > ?',
                whereArgs: [m['rank_level'] ?? 1], orderBy: 'level ASC', limit: 1);
              if (n.isNotEmpty) await db.update('characters',
                {'rank_id': n.first['id']}, where: 'id = ?', whereArgs: [m['id']]);
              Navigator.pop(context); _load();
            }),
          FilledButton.tonalIcon(icon: const Icon(Icons.arrow_downward, size: 16),
            label: const Text('تخفيض'), onPressed: () async {
              final p = await db.query('ranks', where: 'level < ?',
                whereArgs: [m['rank_level'] ?? 1], orderBy: 'level DESC', limit: 1);
              if (p.isNotEmpty) await db.update('characters',
                {'rank_id': p.first['id']}, where: 'id = ?', whereArgs: [m['id']]);
              Navigator.pop(context); _load();
            }),
          FilledButton.tonalIcon(icon: const Icon(Icons.pause, size: 16),
            label: const Text('إيقاف'), onPressed: () async {
              await db.update('characters', {'status': 'locked'},
                where: 'id = ?', whereArgs: [m['id']]);
              Navigator.pop(context); _load();
            }),
          FilledButton.tonalIcon(icon: const Icon(Icons.play_arrow, size: 16),
            label: const Text('تنشيط'), onPressed: () async {
              await db.update('characters', {'status': 'active'},
                where: 'id = ?', whereArgs: [m['id']]);
              Navigator.pop(context); _load();
            }),
          FilledButton.tonalIcon(icon: const Icon(Icons.delete, size: 16),
            label: const Text('حظر'),
            style: FilledButton.styleFrom(foregroundColor: Colors.red),
            onPressed: () async {
              await db.delete('characters', where: 'id = ?', whereArgs: [m['id']]);
              await NotifSvc.push(type: 'ban', title: 'عضو محظور', body: '${m['name']}');
              Navigator.pop(context); _load();
            }),
        ]),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context),
        child: const Text('إغلاق'))]));
  }
  @override
  Widget build(BuildContext context) {
    final f = _q.isEmpty ? _l : _l.where((m) =>
      (m['name'] as String).contains(_q)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة الأعضاء')),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(8),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'بحث…', prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(), isDense: true),
            onChanged: (v) => setState(() => _q = v))),
        Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(itemCount: f.length, itemBuilder: (c, i) {
            final m = f[i];
            final st = m['status'] as String;
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: st == 'locked' ? Colors.red
                  : st == 'silent' ? Colors.orange : Colors.blueGrey,
                child: Text((m['name'] as String)[0])),
              title: Text(m['name']),
              subtitle: Text('${m['rank_name'] ?? '—'} • ${m['team_name'] ?? '—'}'),
              trailing: Column(mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('⭐ ${m['stars']}',
                  style: const TextStyle(color: Colors.amber, fontSize: 12)),
                Text(st, style: const TextStyle(fontSize: 10, color: Colors.grey)),
              ]),
              onTap: () => _manage(m));
          })),
      ]),
    );
  }
}

// ═══════════════════ COUNCILS ═══════════════════
class CouncilsPage extends StatefulWidget {
  const CouncilsPage({super.key});
  @override
  State<CouncilsPage> createState() => _S();
}
class _S extends State<CouncilsPage> {
  List<Map<String, dynamic>> _rooms = [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _rooms = await db.query('rooms',
      where: 'type IN ("parliament","senate")');
    if (mounted) setState(() {});
  }
  Future<void> _manage(Map<String, dynamic> rm) async {
    final db = await AppDatabase.instance;
    final ms = await db.rawQuery('''SELECT c.*, r.name rank_name
      FROM characters c JOIN room_members rmm ON rmm.character_id = c.id
      LEFT JOIN ranks r ON r.id = c.rank_id WHERE rmm.room_id = ?''', [rm['id']]);
    final all = await db.query('characters', where: 'is_human=0', limit: 200);
    await showDialog(context: context, builder: (_) => AlertDialog(
      title: Text(rm['name']),
      content: SizedBox(width: 350, height: 400, child: Column(children: [
        const Text('الأعضاء الحاليون', style: TextStyle(fontWeight: FontWeight.bold)),
        Expanded(child: ListView(children: ms.map((m) => ListTile(
          dense: true, title: Text(m['name'] as String),
          subtitle: Text(m['rank_name'] ?? '—'),
          trailing: IconButton(
            icon: const Icon(Icons.remove_circle, color: Colors.red, size: 18),
            onPressed: () async {
              await db.delete('room_members',
                where: 'room_id = ? AND character_id = ?',
                whereArgs: [rm['id'], m['id']]);
              Navigator.pop(context); _manage(rm);
            }))).toList())),
        const Divider(),
        const Text('إضافة عضو', style: TextStyle(fontWeight: FontWeight.bold)),
        Expanded(child: ListView(children: all
          .where((c) => !ms.any((m) => m['id'] == c['id']))
          .take(30).map((c) => ListTile(
            dense: true, title: Text(c['name'] as String),
            trailing: IconButton(
              icon: const Icon(Icons.add_circle, color: Colors.green, size: 18),
              onPressed: () async {
                await db.insert('room_members', {'room_id': rm['id'],
                  'character_id': c['id'],
                  'joined_at': DateTime.now().millisecondsSinceEpoch},
                  conflictAlgorithm: ConflictAlgorithm.ignore);
                Navigator.pop(context); _manage(rm);
              }))).toList())),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context),
        child: const Text('إغلاق'))]));
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المجالس')),
    body: ListView.builder(itemCount: _rooms.length, itemBuilder: (c, i) {
      final r = _rooms[i];
      return ListTile(
        leading: Icon(r['type'] == 'senate'
          ? Icons.shield_moon : Icons.account_balance,
          color: r['type'] == 'senate' ? Colors.deepPurple : Colors.amber),
        title: Text(r['name']),
        subtitle: Text(r['type'] == 'senate' ? 'مجلس سري' : 'مجلس نواب'),
        onTap: () => _manage(r));
    }),
  );
}

// ═══════════════════ DECREES / LAWS ═══════════════════
class DecreesPage extends StatefulWidget {
  const DecreesPage({super.key});
  @override
  State<DecreesPage> createState() => _S();
}
class _S extends State<DecreesPage> {
  List<Map<String, dynamic>> _l = [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _l = await db.query('decrees', orderBy: 'created_at DESC');
    if (mounted) setState(() {});
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('القرارات')),
    body: ListView.builder(itemCount: _l.length, itemBuilder: (c, i) {
      final d = _l[i];
      final s = d['status'] as String;
      final col = {'new': Colors.blue, 'in_progress': Colors.orange,
        'completed': Colors.green, 'failed': Colors.red,
        'cancelled': Colors.grey}[s] ?? Colors.grey;
      return ListTile(
        leading: Icon(Icons.gavel, color: col),
        title: Text(d['title']),
        subtitle: Text(d['content']),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            await DecreeSvc.updateStatus(d['id'], v);
            _load();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'new', child: Text('جديد')),
            PopupMenuItem(value: 'in_progress', child: Text('قيد التنفيذ')),
            PopupMenuItem(value: 'completed', child: Text('مكتمل')),
            PopupMenuItem(value: 'failed', child: Text('فشل')),
          ]));
    }),
  );
}

class LawsPage extends StatefulWidget {
  const LawsPage({super.key});
  @override
  State<LawsPage> createState() => _S();
}
class _S extends State<LawsPage> {
  List<Map<String, dynamic>> _l = [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _l = await db.query('laws', orderBy: 'created_at DESC');
    if (mounted) setState(() {});
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('القوانين')),
    body: ListView.builder(itemCount: _l.length, itemBuilder: (c, i) {
      final l = _l[i];
      final s = l['status'] as String;
      final col = s == 'active' ? Colors.green
        : s == 'suspended' ? Colors.orange : Colors.grey;
      return ListTile(
        leading: Icon(Icons.menu_book, color: col),
        title: Text('${l['title']} (v${l['version']})'),
        subtitle: Text(l['content']),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(s, style: TextStyle(color: col, fontSize: 11)),
          IconButton(icon: const Icon(Icons.swap_horiz, size: 18),
            onPressed: () async {
              await LawSvc.toggle(l['id']);
              _load();
            }),
        ]));
    }),
  );
}

// ═══════════════════ COMPETITIONS ═══════════════════
class CompetitionsPage extends StatefulWidget {
  const CompetitionsPage({super.key});
  @override
  State<CompetitionsPage> createState() => _S();
}
class _S extends State<CompetitionsPage> {
  List<Map<String, dynamic>> _teams = [], _comps = [];
  String? _a, _b;
  int _min = 15;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _teams = await db.query('teams');
    _comps = await db.rawQuery('''SELECT c.*, tA.name a_name, tB.name b_name
      FROM competitions c
      LEFT JOIN teams tA ON tA.id = c.team_a_id
      LEFT JOIN teams tB ON tB.id = c.team_b_id
      ORDER BY c.created_at DESC LIMIT 30''');
    if (mounted) setState(() {});
  }
  Future<void> _start() async {
    if (_a == null || _b == null || _a == _b) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اختر فريقين مختلفين')));
      return;
    }
    await CompetitionSvc.start(a: _a!, b: _b!, min: _min);
    _load();
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المسابقات')),
    body: Column(children: [
      Card(margin: const EdgeInsets.all(8), child: Padding(
        padding: const EdgeInsets.all(12), child: Column(children: [
          Row(children: [
            Expanded(child: DropdownButtonFormField<String>(value: _a,
              decoration: const InputDecoration(labelText: 'الفريق الأول'),
              items: _teams.map((t) => DropdownMenuItem(
                value: t['id'] as String, child: Text(t['name'] as String))).toList(),
              onChanged: (v) => setState(() => _a = v))),
            const SizedBox(width: 8),
            Expanded(child: DropdownButtonFormField<String>(value: _b,
              decoration: const InputDecoration(labelText: 'الفريق الثاني'),
              items: _teams.map((t) => DropdownMenuItem(
                value: t['id'] as String, child: Text(t['name'] as String))).toList(),
              onChanged: (v) => setState(() => _b = v))),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 6, children: [5,15,30,60].map((m) => ChoiceChip(
            label: Text('$m د'), selected: _min == m,
            onSelected: (_) => setState(() => _min = m))).toList()),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            icon: const Icon(Icons.play_arrow), label: const Text('بدء'),
            onPressed: _start)),
        ]))),
      Expanded(child: ListView.builder(itemCount: _comps.length, itemBuilder: (c, i) {
        final comp = _comps[i];
        final s = comp['status'] as String;
        final col = s == 'running' ? Colors.orange
          : s == 'completed' ? Colors.green : Colors.grey;
        return ListTile(
          leading: Icon(Icons.sports_kabaddi, color: col),
          title: Text('${comp['a_name']} vs ${comp['b_name']}'),
          subtitle: Text('${comp['score_a']} - ${comp['score_b']} • ${comp['duration_minutes']} د'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(s, style: TextStyle(color: col, fontSize: 11)),
            if (s == 'running') IconButton(
              icon: const Icon(Icons.stop, size: 18, color: Colors.red),
              onPressed: () { CompetitionSvc.stop(comp['id']); _load(); }),
          ]));
      })),
    ]),
  );
}

// ═══════════════════ STATS / LEADERBOARD / NOTIFICATIONS ═══════════════════
class StatsPage extends StatelessWidget {
  const StatsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('الإحصائيات')),
    body: FutureBuilder<Map<String, int>>(future: () async {
      final db = await AppDatabase.instance;
      Future<int> c(String q) async => (await db.rawQuery(q)).first['c'] as int;
      return {
        'إمبراطوريات': await c('SELECT COUNT(*) c FROM empires'),
        'أقاليم': await c('SELECT COUNT(*) c FROM regions'),
        'فرق': await c('SELECT COUNT(*) c FROM teams'),
        'بوتات': await c('SELECT COUNT(*) c FROM characters WHERE is_human=0'),
        'رسائل': await c('SELECT COUNT(*) c FROM messages'),
        'قرارات': await c('SELECT COUNT(*) c FROM decrees'),
        'قوانين': await c('SELECT COUNT(*) c FROM laws'),
        'مهام': await c('SELECT COUNT(*) c FROM tasks'),
        'مهام منجزة': await c("SELECT COUNT(*) c FROM tasks WHERE status='completed'"),
        'أسئلة': await c('SELECT COUNT(*) c FROM quizzes'),
        'مخالفات': await c('SELECT COUNT(*) c FROM violations'),
        'مسابقات': await c('SELECT COUNT(*) c FROM competitions'),
      };
    }(), builder: (c, s) {
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      return GridView.count(crossAxisCount: 2, padding: const EdgeInsets.all(12),
        childAspectRatio: 1.6, children: s.data!.entries.map((e) => Card(
          child: Center(child: Column(
            mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('${e.value}', style: const TextStyle(fontSize: 28,
              fontWeight: FontWeight.bold, color: Colors.amber)),
            const SizedBox(height: 4),
            Text(e.key, style: const TextStyle(fontSize: 12)),
          ])))).toList());
    }),
  );
}

class LeaderboardPage extends StatelessWidget {
  const LeaderboardPage({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3, child: Scaffold(
      appBar: AppBar(title: const Text('التصنيفات'),
        bottom: const TabBar(tabs: [
          Tab(text: 'فرق'), Tab(text: 'إمبراطوريات'), Tab(text: 'أعضاء')])),
      body: TabBarView(children: [
        _LB(f: LeaderboardSvc.teams, sK: 'total_stars', tK: 'name', subK: 'region_name'),
        _LB(f: LeaderboardSvc.empires, sK: 'total_stars', tK: 'name', subK: 'members'),
        _LB(f: LeaderboardSvc.members, sK: 'stars', tK: 'name', subK: 'team_name'),
      ])));
}
class _LB extends StatelessWidget {
  final Future<List<Map<String, dynamic>>> Function() f;
  final String sK, tK, subK;
  const _LB({required this.f, required this.sK, required this.tK, required this.subK});
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: f(), builder: (c, s) {
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      if (s.data!.isEmpty) return const Center(child: Text('لا بيانات'));
      return ListView.builder(itemCount: s.data!.length, itemBuilder: (c, i) {
        final m = s.data![i];
        final medal = i == 0 ? '🥇' : i == 1 ? '🥈' : i == 2 ? '🥉' : '${i+1}';
        return ListTile(
          leading: Text(medal, style: const TextStyle(fontSize: 20)),
          title: Text('${m[tK]}'),
          subtitle: Text('${m[subK] ?? ''}'),
          trailing: Text('${m[sK]}',
            style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold)));
      });
    });
}

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('الإشعارات')),
    body: FutureBuilder<List<Map<String, dynamic>>>(future: () async {
      final db = await AppDatabase.instance;
      final r = await db.query('notifications', orderBy: 'created_at DESC', limit: 100);
      await db.update('notifications', {'is_read': 1}, where: 'is_read=0');
      return r;
    }(), builder: (c, s) {
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      if (s.data!.isEmpty) return const Center(child: Text('لا إشعارات'));
      return ListView.builder(itemCount: s.data!.length, itemBuilder: (c, i) {
        final n = s.data![i];
        final t = n['type'] as String;
        IconData ic = Icons.info;
        if (t == 'promotion') ic = Icons.star;
        if (t == 'decree') ic = Icons.gavel;
        if (t == 'violation') ic = Icons.warning;
        if (t == 'competition') ic = Icons.sports_kabaddi;
        if (t == 'recruitment') ic = Icons.group_add;
        return ListTile(
          leading: Icon(ic, color: Colors.amber),
          title: Text(n['title']),
          subtitle: Text(n['body'] ?? ''),
          trailing: (n['is_read'] as int) == 0
            ? const Icon(Icons.circle, size: 8, color: Colors.blue) : null);
      });
    }),
  );
}

// ═══════════════════ VIOLATIONS / SECURITY / BOTS / RECRUITMENT ═══════════════════
class ViolationsPage extends StatefulWidget {
  const ViolationsPage({super.key});
  @override
  State<ViolationsPage> createState() => _S();
}
class _S extends State<ViolationsPage> {
  List<Map<String, dynamic>> _l = [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _l = await db.rawQuery('''SELECT v.*, c.name char_name, l.title law_title
      FROM violations v LEFT JOIN characters c ON c.id = v.character_id
      LEFT JOIN laws l ON l.id = v.law_id ORDER BY v.created_at DESC LIMIT 100''');
    if (mounted) setState(() {});
  }
  Future<void> _add() async {
    final db = await AppDatabase.instance;
    final cs = await db.query('characters', where: 'is_human=0', limit: 100);
    if (cs.isEmpty) return;
    String cid = cs.first['id'] as String;
    final d = TextEditingController();
    String sv = 'minor';
    final ok = await showDialog<bool>(context: context,
      builder: (_) => StatefulBuilder(builder: (c, setS) => AlertDialog(
        title: const Text('مخالفة جديدة'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(value: cid, isExpanded: true,
            items: cs.map((ch) => DropdownMenuItem(
              value: ch['id'] as String, child: Text(ch['name'] as String))).toList(),
            onChanged: (v) => setS(() => cid = v!),
            decoration: const InputDecoration(labelText: 'العضو')),
          TextField(controller: d, decoration: const InputDecoration(labelText: 'الوصف')),
          DropdownButtonFormField<String>(value: sv,
            items: const [
              DropdownMenuItem(value: 'minor', child: Text('بسيطة')),
              DropdownMenuItem(value: 'moderate', child: Text('متوسطة')),
              DropdownMenuItem(value: 'severe', child: Text('خطيرة')),
            ],
            onChanged: (v) => setS(() => sv = v!),
            decoration: const InputDecoration(labelText: 'الخطورة')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تسجيل')),
        ])));
    if (ok == true && d.text.isNotEmpty) {
      await ViolationSvc.record(charId: cid, desc: d.text, sev: sv);
      _load();
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المخالفات'),
      actions: [IconButton(icon: const Icon(Icons.add), onPressed: _add)]),
    body: ListView.builder(itemCount: _l.length, itemBuilder: (c, i) {
      final v = _l[i];
      final sv = v['severity'] as String;
      final col = sv == 'severe' ? Colors.red
        : sv == 'moderate' ? Colors.orange : Colors.yellow;
      return ListTile(
        leading: Icon(Icons.warning, color: col),
        title: Text(v['char_name'] ?? '—'),
        subtitle: Text('${v['description']}\nالقانون: ${v['law_title'] ?? '—'}'),
        isThreeLine: true,
        trailing: Text(v['action_taken'] ?? '—',
          style: const TextStyle(fontSize: 10)));
    }),
  );
}

class SecurityPage extends StatefulWidget {
  const SecurityPage({super.key});
  @override
  State<SecurityPage> createState() => _S();
}
class _S extends State<SecurityPage> {
  List<Map<String, dynamic>> _l = [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _l = await db.query('audit_log', where: 'action != "memory_update"',
      orderBy: 'created_at DESC', limit: 100);
    if (mounted) setState(() {});
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('سجل التدقيق')),
    body: ListView.builder(itemCount: _l.length, itemBuilder: (c, i) {
      final l = _l[i];
      final dt = DateTime.fromMillisecondsSinceEpoch(l['created_at'] as int);
      return ListTile(
        leading: const Icon(Icons.security, size: 20),
        title: Text(l['action'] as String),
        subtitle: Text('${l['details'] ?? ''}\n${dt.day}/${dt.month} ${dt.hour}:${dt.minute.toString().padLeft(2,'0')}'),
        isThreeLine: true);
    }),
  );
}

class BotControlPage extends StatefulWidget {
  const BotControlPage({super.key});
  @override
  State<BotControlPage> createState() => _S();
}
class _S extends State<BotControlPage> {
  List<Map<String, dynamic>> _l = [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _l = await db.rawQuery('''SELECT c.*, t.name team_name FROM characters c
      LEFT JOIN teams t ON t.id = c.team_id WHERE c.is_human=0
      ORDER BY c.status, c.name LIMIT 200''');
    if (mounted) setState(() {});
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('التحكم بالبوتات')),
    body: ListView.builder(itemCount: _l.length, itemBuilder: (c, i) {
      final b = _l[i];
      final s = b['status'] as String;
      final col = s == 'active' ? Colors.green : s == 'silent' ? Colors.orange
        : s == 'locked' ? Colors.red : s == 'participant' ? Colors.blue : Colors.grey;
      return ListTile(
        leading: CircleAvatar(backgroundColor: col.withOpacity(0.3),
          child: Text((b['name'] as String)[0])),
        title: Text(b['name']),
        subtitle: Text('${b['team_name'] ?? '—'} • $s'),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            final db = await AppDatabase.instance;
            await db.update('characters', {'status': v},
              where: 'id = ?', whereArgs: [b['id']]);
            _load();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'active', child: Text('نشط')),
            PopupMenuItem(value: 'participant', child: Text('مشارك')),
            PopupMenuItem(value: 'silent', child: Text('صامت')),
            PopupMenuItem(value: 'busy', child: Text('مشغول')),
            PopupMenuItem(value: 'locked', child: Text('مقفل')),
          ]));
    }),
  );
}

class RecruitmentPage extends StatefulWidget {
  const RecruitmentPage({super.key});
  @override
  State<RecruitmentPage> createState() => _S();
}
class _S extends State<RecruitmentPage> {
  List<Map<String, dynamic>> _teams = [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final db = await AppDatabase.instance;
    _teams = await db.rawQuery('''SELECT t.*, r.name region_name FROM teams t
      JOIN regions r ON r.id = t.region_id''');
    if (mounted) setState(() {});
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('إدارة التجنيد'), actions: [
      IconButton(icon: const Icon(Icons.group_add),
        tooltip: 'توزيع بوتات جديدة',
        onPressed: () async {
          final n = await MarketingSvc.distribute();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('تم توزيع $n بوت جديد')));
            _load();
          }
        }),
    ]),
    body: ListView.builder(itemCount: _teams.length, itemBuilder: (c, i) {
      final t = _teams[i];
      final open = t['recruiting_open'] == 1;
      return SwitchListTile(
        title: Text(t['name']),
        subtitle: Text('الإقليم: ${t['region_name']}'),
        value: open,
        onChanged: (v) async {
          final db = await AppDatabase.instance;
          await db.update('teams', {'recruiting_open': v ? 1 : 0},
            where: 'id = ?', whereArgs: [t['id']]);
          _load();
        });
    }),
  );
}