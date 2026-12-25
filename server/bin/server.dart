import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import 'package:domino_server/progression.dart';

const int kTargetScore = 100;

/// Rewarded store ads a single account can claim per day. Client-reported
/// until AdMob server-side verification (SSV) is enabled, so keep the cap and
/// the reward amounts small.
const int kDailyAdRewards = 10;
const int kAdRewardCoins = 100;
const int kAdRewardGems = 5;

const List<Map<String, dynamic>> kMissions = [
  {
    'key': 'play3',
    'title': 'Play 3 matches',
    'subtitle': 'Block, draw or fives',
    'target': 3,
    'reward': 250
  },
  {
    'key': 'win2',
    'title': 'Win 2 matches in a row',
    'subtitle': 'Any mode',
    'target': 2,
    'reward': 400
  },
  {
    'key': 'doubles5',
    'title': 'Play 5 doubles',
    'subtitle': 'Place a double in any match',
    'target': 5,
    'reward': 200
  },
  {
    'key': 'score100',
    'title': 'Score 100 points',
    'subtitle': 'Team score across matches',
    'target': 100,
    'reward': 350
  },
  {
    'key': 'noPass',
    'title': 'Finish a hand without passing',
    'subtitle': 'No passes in one hand',
    'target': 1,
    'reward': 300
  },
  {
    'key': 'inviteFriend',
    'title': 'Invite a friend',
    'subtitle': 'Share your code once',
    'target': 1,
    'reward': 500
  },
];
const int kPlayersPerRoom = 4;
const int kHandSize = 7;

class Tile {
  final int a;
  final int b;
  const Tile(this.a, this.b);

  bool get isDouble => a == b;
  int get pips => a + b;
  bool matches(int v) => a == v || b == v;
  int other(int v) => a == v ? b : a;

  List<int> toJson() => [a, b];
}

class Placed {
  final Tile tile;
  final String side;
  final int connected;

  Placed(this.tile, this.side, this.connected);

  Map<String, dynamic> toJson() => {
        'a': tile.a,
        'b': tile.b,
        'side': side,
        'conn': connected,
      };
}

class Client {
  final WebSocket socket;
  String name;
  int? seat;
  Room? room;
  bool inQueue = false;
  int? userId;
  String? token;
  int level = 0;
  int xp = 0;

  /// Cosmetic identity relayed to the other seats. -1 / '' means unknown.
  int avatarIndex = -1;
  String frameAsset = '';

  /// Stable id sent by the app, so a player can rejoin after leaving.
  String? clientId;

  Client(this.socket, this.name);

  bool get alive => socket.readyState == WebSocket.open;

  void send(Map<String, dynamic> message) {
    if (!alive) return;
    socket.add(jsonEncode(message));
  }

  void sendError(String message) {
    send({'type': 'error', 'message': message});
  }
}

class Room {
  final int id;
  final List<Client?> seats;
  final List<bool> stagedSeats = List<bool>.filled(4, false);
  final List<List<Tile>> hands = List.generate(4, (_) => <Tile>[]);
  final List<Placed> board = [];
  final List<int> scores = [0, 0];
  int left = -1;
  int right = -1;
  int turn = 0;
  int passes = 0;
  int doublesPlayed = 0;
  String status = 'playing';
  String? lastMessage;
  int? winningTeam;
  bool matchRecorded = false;

  /// Set when the previous hand was won outright: that seat starts the next
  /// hand and may open with any tile.
  int? nextStarter;
  bool freeOpening = false;

  Room(this.id, List<Client?> seats) : seats = List.of(seats) {
    for (var i = 0; i < seats.length; i++) {
      final client = seats[i];
      if (client == null) continue;
      client.seat = i;
      client.room = this;
    }
    _deal();
  }

  List<Tile> _set() {
    final tiles = <Tile>[];
    for (var i = 0; i <= 6; i++) {
      for (var j = i; j <= 6; j++) {
        tiles.add(Tile(i, j));
      }
    }
    tiles.shuffle(Random());
    return tiles;
  }

  void _deal() {
    freeOpening = false;
    nextStarter = null;
    stagedSeats.fillRange(0, stagedSeats.length, false);
    final tiles = _set();
    for (var i = 0; i < 4; i++) {
      hands[i] = tiles.sublist(i * kHandSize, (i + 1) * kHandSize);
    }
    board.clear();
    left = -1;
    right = -1;
    passes = 0;

    // Highest double starts; otherwise seat 0.
    var best = -1;
    turn = 0;
    for (var i = 0; i < 4; i++) {
      for (final tile in hands[i]) {
        if (tile.isDouble && tile.a > best) {
          best = tile.a;
          turn = i;
        }
      }
    }
  }

  bool get boardEmpty => board.isEmpty;
  bool get isBotTurn => seats[turn] == null;

  bool canPlay(Tile tile) {
    if (boardEmpty) return true;
    return tile.matches(left) || tile.matches(right);
  }

  bool handHasMove(int seat) => hands[seat].any(canPlay);

  /// Play passes to the player on your right (café way: counter-clockwise).
  void _advance() {
    turn = (turn + 3) % 4;
  }

  void play(int seat, Tile tile, String side) {
    if (status != 'playing') throw 'The game is over.';
    if (seat != turn) throw 'It is not your turn.';
    final hand = hands[seat];
    final index = hand.indexWhere((t) => t.a == tile.a && t.b == tile.b);
    if (index < 0) throw 'That tile is not in your hand.';
    // Block dominoes: the match opens with the highest double in the
    // starter's hand (the dealer already picks that player to start).
    if (boardEmpty && !freeOpening) {
      final highest = hands[seat]
          .where((t) => t.isDouble)
          .fold<int>(-1, (best, t) => t.a > best ? t.a : best);
      if (!(tile.isDouble && tile.a == highest)) {
        throw 'The first tile must be your highest double.';
      }
    }
    if (!canPlay(tile)) throw 'That tile does not fit either end.';
    if (!boardEmpty && side != 'left' && side != 'right') {
      throw 'Choose a side.';
    }

    final connected = boardEmpty
        ? tile.a
        : (side == 'left'
            ? (tile.matches(left) ? left : -1)
            : (tile.matches(right) ? right : -1));
    if (!boardEmpty && connected < 0) {
      throw 'That tile does not fit the ${side} end.';
    }

    hand.removeAt(index);
    final opening = boardEmpty;
    board.add(Placed(tile, opening ? 'right' : side, connected));
    if (opening) {
      left = tile.a;
      right = tile.b;
    } else if (side == 'left') {
      left = tile.other(connected);
    } else {
      right = tile.other(connected);
    }
    passes = 0;

    if (hand.isEmpty) {
      _endHand(seat);
      return;
    }
    _advance();
  }

  void pass(int seat) {
    if (status != 'playing') throw 'The game is over.';
    if (seat != turn) throw 'It is not your turn.';
    if (handHasMove(seat)) throw 'You still have a playable tile.';
    passes++;
    if (passes >= 4) {
      _blocked();
      return;
    }
    _advance();
  }

  void playBotTurn() {
    if (status != 'playing' || !isBotTurn) return;
    // Forced opening (first hand / after a draw): the bot must play its
    // highest double. After a normal win the opener is free to choose.
    if (boardEmpty && !freeOpening) {
      final doubles = hands[turn].where((t) => t.isDouble).toList()
        ..sort((a, b) => b.a.compareTo(a.a));
      if (doubles.isNotEmpty) {
        play(turn, doubles.first, 'right');
        return;
      }
    }
    final moves = hands[turn].where(canPlay);
    if (moves.isEmpty) {
      pass(turn);
      return;
    }
    final tile = moves.first;
    final fitsLeft = tile.matches(left);
    final fitsRight = tile.matches(right);
    final side = boardEmpty || (fitsLeft && fitsRight)
        ? (Random().nextBool() ? 'left' : 'right')
        : (fitsLeft ? 'left' : 'right');
    play(turn, tile, side);
  }

  void _endHand(int winnerSeat) {
    nextStarter = winnerSeat;
    final team = winnerSeat % 2;
    var points = 0;
    for (var i = 0; i < 4; i++) {
      if (i % 2 != team) {
        points += hands[i].fold<int>(0, (sum, t) => sum + t.pips);
      }
    }
    _award(team, points, 'Player ${winnerSeat + 1} finished');
  }

  void _blocked() {
    final teamPips = [0, 1].map((team) {
      var total = 0;
      for (var i = team; i < 4; i += 2) {
        total += hands[i].fold<int>(0, (sum, t) => sum + t.pips);
      }
      return total;
    }).toList();
    final team = teamPips[0] <= teamPips[1] ? 0 : 1;
    final points = teamPips[1 - team];
    // The winning-team player with the fewest pips left opens the next hand.
    var starter = team;
    var bestPips = 1 << 30;
    for (var i = team; i < 4; i += 2) {
      final pips = hands[i].fold<int>(0, (sum, t) => sum + t.pips);
      if (pips < bestPips) {
        bestPips = pips;
        starter = i;
      }
    }
    nextStarter = starter;
    _award(team, points, 'Blocked');
  }

  void _award(int team, int points, String reason) {
    scores[team] += points;
    lastMessage = '$reason · +$points';
    if (scores[team] >= kTargetScore) {
      status = 'gameover';
      winningTeam = team;
      return;
    }
    // Pause so every client can show the reveal before the next deal.
    status = 'handover';
  }

  /// Deals the next hand after the hand-over pause. After any finished hand
  /// the designated winning-side player opens freely with any tile. Only the
  /// first hand of a match uses the forced highest-double opening.
  void resumeAfterHandover() {
    if (status != 'handover') return;
    final starter = nextStarter;
    status = 'playing';
    _deal();
    if (starter != null) {
      turn = starter % 4;
      freeOpening = true;
    }
  }

  /// Sends an emote from [seat] to everyone at the table.
  void broadcastEmote(int seat, String emote) {
    for (final client in seats) {
      if (client == null || !client.alive) continue;
      client.send({'type': 'emote', 'seat': seat, 'emote': emote});
    }
  }

  /// Publishes readiness only. Never includes the staged tile or its index.
  void setStaged(int seat, bool ready) {
    if (seat < 0 || seat >= stagedSeats.length || stagedSeats[seat] == ready) {
      return;
    }
    stagedSeats[seat] = ready;
    for (final client in seats) {
      if (client == null || !client.alive) continue;
      client.send({
        'type': 'staged',
        'stagedSeats': List<bool>.of(stagedSeats),
      });
    }
  }

  void clearStaged() => stagedSeats.fillRange(0, stagedSeats.length, false);

  void broadcast(String type, {String? message}) {
    final note = message ?? lastMessage;
    lastMessage = null;
    for (final client in seats) {
      if (client == null || !client.alive) continue;
      final seat = client.seat!;
      client.send({
        'type': type,
        'room': id,
        'you': seat,
        // This client's own progression (per-client, not shared). Only send it
        // for authenticated accounts so a guest's local progress is not reset.
        if (client.userId != null) 'level': client.level,
        if (client.userId != null) 'xp': client.xp,
        'turn': turn,
        'status': status,
        'scores': scores,
        'left': left,
        'right': right,
        // True when the current opener may lead with any tile (winner of the
        // previous hand). False on the first hand and after a draw, when the
        // 6-6 owner opens.
        'freeOpening': freeOpening,
        'stagedSeats': List<bool>.of(stagedSeats),
        'board': board.map((p) => p.toJson()).toList(),
        'hand': hands[seat].map((t) => t.toJson()).toList(),
        'counts': [for (final h in hands) h.length],
        if (status == 'handover' || status == 'gameover')
          'allHands': [
            for (final h in hands) h.map((t) => t.toJson()).toList(),
          ],
        'players': [
          for (var i = 0; i < seats.length; i++)
            {
              'name': seats[i]?.name ?? 'Bot ${i + 1}',
              'seat': i,
              'team': i % 2,
              'bot': seats[i] == null,
              'level': seats[i]?.level ?? -1,
              'avatar': seats[i]?.avatarIndex ?? -1,
              'frame': seats[i]?.frameAsset ?? '',
            },
        ],
        if (note != null) 'message': note,
      });
    }
  }
}

class Server {
  final List<Client> queue = [];
  final List<Room> rooms = [];
  final Set<Client> _clients = {};
  final Map<int, Client> onlineUsers = {};

  /// Distinct connected players: one entry per logged-in account, otherwise
  /// per device (clientId), so an account socket and a game socket don't double
  /// count. Includes guests and APK players, not just logged-in accounts.
  int get _onlinePlayerCount {
    final players = <String>{};
    for (final client in _clients) {
      if (!client.alive) continue;
      final uid = client.userId;
      if (uid != null) {
        players.add('user:$uid');
      } else if (client.clientId != null && client.clientId!.isNotEmpty) {
        players.add('client:${client.clientId}');
      } else {
        players.add('socket:${identityHashCode(client)}');
      }
    }
    return players.length;
  }

  final Map<Room, Timer> _botTimers = {};
  final Map<Room, Timer> _handoverTimers = {};

  /// Seats a player left while the game kept running: clientId -> room/seat.
  final Map<String, ({int roomId, int seat, String name})> _savedSeats = {};
  int _nextRoom = 1;
  Timer? _matchmakingTimer;
  DateTime? _matchDeadline;
  late Database db;

  void _initDb() {
    final path = Platform.environment['DB_PATH'] ?? 'data/domino.db';
    final dir = Directory(path).parent;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    db = sqlite3.open(path);
    db.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        created_at TEXT NOT NULL
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS stats (
        user_id INTEGER PRIMARY KEY,
        games_played INTEGER NOT NULL DEFAULT 0,
        wins INTEGER NOT NULL DEFAULT 0,
        losses INTEGER NOT NULL DEFAULT 0,
        total_score INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (user_id) REFERENCES users(id)
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS matches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        room_id INTEGER NOT NULL,
        winner_team INTEGER NOT NULL,
        scores TEXT NOT NULL,
        played_at TEXT NOT NULL
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS wallet (
        user_id INTEGER PRIMARY KEY,
        coins INTEGER NOT NULL DEFAULT 0,
        gems INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (user_id) REFERENCES users(id)
      );
    ''');
    try {
      db.execute(
          'ALTER TABLE stats ADD COLUMN win_streak INTEGER NOT NULL DEFAULT 0');
    } catch (_) {}
    try {
      db.execute(
          'ALTER TABLE users ADD COLUMN level INTEGER NOT NULL DEFAULT 1');
    } catch (_) {}
    try {
      db.execute('ALTER TABLE users ADD COLUMN xp INTEGER NOT NULL DEFAULT 0');
    } catch (_) {}
    // Persistent login sessions. A token survives server restarts, so the app
    // can auto-login and always show the real account level/XP.
    db.execute('''
      CREATE TABLE IF NOT EXISTS sessions (
        token TEXT PRIMARY KEY,
        user_id INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users(id)
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        user_id INTEGER PRIMARY KEY,
        sound INTEGER NOT NULL DEFAULT 1,
        music INTEGER NOT NULL DEFAULT 1,
        vibration INTEGER NOT NULL DEFAULT 1,
        hints INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (user_id) REFERENCES users(id)
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS missions (
        user_id INTEGER NOT NULL,
        mission_key TEXT NOT NULL,
        progress INTEGER NOT NULL DEFAULT 0,
        claimed INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (user_id, mission_key)
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS ad_rewards (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER,
        reward_type TEXT NOT NULL,
        created_at TEXT NOT NULL
      );
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS friends (
        user_id INTEGER NOT NULL,
        friend_id INTEGER NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        PRIMARY KEY (user_id, friend_id)
      );
    ''');
    stdout.writeln('Database ready: $path');
  }

  Future<void> start(int port) async {
    _initDb();
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    server.autoCompress = true;
    stdout.writeln('Domino server listening on port $port');
    await for (final request in server) {
      if (request.uri.path == '/health') {
        request.response
          ..statusCode = 200
          ..write('ok');
        await request.response.close();
        continue;
      }
      if (request.uri.path == '/privacy') {
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.html
          ..write(_privacyPage);
        await request.response.close();
        continue;
      }
      // Private admin dashboard: server-only, never linked from the app.
      if (request.uri.path == '/admin' ||
          request.uri.path == '/admin/api/stats') {
        await _serveAdmin(request);
        continue;
      }
      if (WebSocketTransformer.isUpgradeRequest(request)) {
        final socket = await WebSocketTransformer.upgrade(request);
        _onSocket(socket);
        continue;
      }
      if (request.uri.path == '/domino.apk') {
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set(HttpHeaders.locationHeader,
              'https://github.com/skeletonion247-ai/domino/releases/latest/download/domino.apk');
        await request.response.close();
        continue;
      }
      await _serveStatic(request);
    }
  }

  static const String _privacyPage = r'''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Privacy Policy - dominoes-dz</title>
<style>
body{font-family:system-ui,Segoe UI,Roboto,sans-serif;max-width:800px;margin:40px auto;padding:0 20px;line-height:1.6;color:#222}
h1{color:#0b2a5b} h2{margin-top:24px;color:#0b2a5b}
</style>
</head>
<body>
<h1>Privacy Policy</h1>
<p>Last updated: 2026-11-27</p>
<p>This privacy policy applies to the mobile game <strong>dominoes-dz</strong> ("the app").</p>

<h2>Information we collect</h2>
<ul>
<li><strong>Account information:</strong> username and a hashed password when you register.</li>
<li><strong>Gameplay data:</strong> match results, scores, coins, gems, missions, friends list.</li>
<li><strong>Settings:</strong> sound/vibration preferences.</li>
<li><strong>Device/technical data:</strong> IP address and connection info for multiplayer.</li>
</ul>

<h2>How we use your information</h2>
<p>To provide the game, run multiplayer matches, maintain your profile and wallet, and improve the service.</p>

<h2>Advertising</h2>
<p>The app may display ads provided by third-party networks (such as Google AdMob). These providers may collect device identifiers and usage data to serve personalized or non-personalized ads, subject to their own privacy policies.</p>

<h2>Data sharing</h2>
<p>We do not sell personal information. Data is shared only with service providers needed to operate the app (hosting, advertising) and as required by law.</p>

<h2>Data retention &amp; deletion</h2>
<p>You may request deletion of your account and associated data by contacting us. We retain minimal records as required for security and fraud prevention.</p>

<h2>Children</h2>
<p>The app is not directed at children under 13. We do not knowingly collect personal information from children under 13.</p>

<h2>Contact</h2>
<p>For privacy questions, contact the developer via the app's support channel.</p>
</body>
</html>
''';

  bool _adminAuthorized(HttpRequest request) {
    final header = request.headers.value(HttpHeaders.authorizationHeader);
    if (header == null || !header.startsWith('Basic ')) return false;
    final user = Platform.environment['ADMIN_USER'] ?? 'admin';
    final pass = Platform.environment['ADMIN_PASS'] ?? 'domino-admin';
    try {
      final decoded = utf8.decode(base64.decode(header.substring(6)));
      return decoded == '$user:$pass';
    } catch (_) {
      return false;
    }
  }

  Future<void> _serveAdmin(HttpRequest request) async {
    if (!_adminAuthorized(request)) {
      request.response
        ..statusCode = HttpStatus.unauthorized
        ..headers.set(
          HttpHeaders.wwwAuthenticateHeader,
          'Basic realm="Domino Admin", charset="UTF-8"',
        )
        ..write('Authentication required');
      await request.response.close();
      return;
    }
    request.response.headers.set('Cache-Control', 'no-store');
    if (request.uri.path == '/admin/api/stats') {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(_adminStats()));
    } else {
      request.response.headers.contentType = ContentType.html;
      request.response.write(_adminPage);
    }
    await request.response.close();
  }

  int _count(String sql) {
    final rows = db.select(sql);
    if (rows.isEmpty) return 0;
    final v = rows.first.values.first;
    return (v as num?)?.toInt() ?? 0;
  }

  Map<String, dynamic> _adminStats() {
    final days = db.select(
      "SELECT substr(played_at,1,10) AS d, COUNT(*) AS n FROM matches "
      "GROUP BY d ORDER BY d DESC LIMIT 7",
    );
    final recent = db.select(
      'SELECT room_id, winner_team, scores, played_at FROM matches '
      'ORDER BY id DESC LIMIT 12',
    );
    final top = db.select(
      'SELECT u.username, s.wins, s.losses, s.total_score, s.games_played '
      'FROM stats s JOIN users u ON u.id = s.user_id '
      'ORDER BY s.total_score DESC, s.wins DESC LIMIT 10',
    );
    return {
      'online': _onlinePlayerCount,
      'rooms': rooms.length,
      'queue': queue.length,
      'accounts': _count('SELECT COUNT(*) FROM users'),
      'newAccounts': _count(
        "SELECT COUNT(*) FROM users WHERE created_at >= date('now','-7 day')",
      ),
      'matches': _count('SELECT COUNT(*) FROM matches'),
      'coins': _count('SELECT COALESCE(SUM(coins),0) FROM wallet'),
      'gems': _count('SELECT COALESCE(SUM(gems),0) FROM wallet'),
      'wins': _count('SELECT COALESCE(SUM(wins),0) FROM stats'),
      'losses': _count('SELECT COALESCE(SUM(losses),0) FROM stats'),
      'ads': _count('SELECT COUNT(*) FROM ad_rewards'),
      'adsToday': _count(
        "SELECT COUNT(*) FROM ad_rewards WHERE created_at >= date('now')",
      ),
      'days': [
        for (final r in days) {'d': r['d'], 'n': r['n']},
      ],
      'recent': [
        for (final r in recent)
          {
            'room': r['room_id'],
            'winner': r['winner_team'],
            'scores': r['scores'],
            'played': r['played_at'],
          },
      ],
      'top': [
        for (final r in top)
          {
            'name': r['username'],
            'wins': r['wins'],
            'losses': r['losses'],
            'score': r['total_score'],
            'games': r['games_played'],
          },
      ],
    };
  }

  static const String _adminPage = r'''
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Domino Admin</title>
<style>
:root{--bg:#0b1424;--panel:#152238;--line:#22314a;--text:#e8eefc;--dim:#8fa3c4;--gold:#ffd84d;--aqua:#45f0d2;--pink:#ff5fa2}
*{box-sizing:border-box}
body{margin:0;font:14px/1.4 system-ui,Segoe UI,Roboto,sans-serif;color:var(--text);background:radial-gradient(1200px 700px at 20% 0%,#15305c,#0b1424 60%)}
header{display:flex;align-items:center;justify-content:space-between;padding:18px 22px;border-bottom:1px solid var(--line)}
h1{font-size:18px;margin:0;letter-spacing:2px}
h1 span{color:var(--gold)}
.pill{padding:4px 10px;border:1px solid var(--line);border-radius:999px;color:var(--dim);font-size:12px}
main{padding:18px 22px;max-width:1200px;margin:0 auto}
.grid{display:grid;gap:14px;grid-template-columns:repeat(auto-fit,minmax(170px,1fr))}
.card{background:linear-gradient(180deg,#16243b,#111c2e);border:1px solid var(--line);border-radius:14px;padding:14px 16px;box-shadow:0 10px 24px #0006}
.card .k{color:var(--dim);font-size:11px;letter-spacing:1.4px;text-transform:uppercase}
.card .v{font-size:26px;font-weight:800;margin-top:6px}
.gold{color:var(--gold)}.aqua{color:var(--aqua)}.pink{color:var(--pink)}
h2{font-size:12px;letter-spacing:1.6px;color:var(--dim);margin:26px 0 10px;text-transform:uppercase}
table{width:100%;border-collapse:collapse;background:var(--panel);border:1px solid var(--line);border-radius:12px;overflow:hidden}
th,td{padding:9px 12px;text-align:left;border-bottom:1px solid #1c2a42;font-size:13px}
th{color:var(--dim);font-size:11px;letter-spacing:1px;text-transform:uppercase}
tr:last-child td{border-bottom:0}
.bars{display:grid;gap:8px}
.bar{display:grid;grid-template-columns:110px 1fr 40px;align-items:center;gap:10px;color:var(--dim);font-size:12px}
.bar i{display:block;height:10px;border-radius:6px;background:linear-gradient(90deg,#2e94ea,#45f0d2)}
.muted{color:var(--dim)}
</style>
</head>
<body>
<header><h1>DOMINO <span>· ADMIN</span></h1><div class="pill" id="upd">updating…</div></header>
<main>
<div class="grid" id="cards"></div>
<h2>Matches per day</h2><div class="bars" id="days"></div>
<h2>Recent matches</h2><div id="matches"></div>
<h2>Top players</h2><div id="top"></div>
<p class="muted" style="margin-top:26px">Auto-refresh every 5s · private URL, keep the key to yourself.</p>
</main>
<script>
const KEY = '';
const el = id => document.getElementById(id);
const card = (k,v,cls) => '<div class="card"><div class="k">'+k+'</div><div class="v '+(cls||'')+'">'+v+'</div></div>';
function table(cols, rows){
  if(!rows.length) return '<p class="muted">No data yet.</p>';
  return '<table><thead><tr>'+cols.map(c=>'<th>'+c+'</th>').join('')+'</tr></thead><tbody>'+
    rows.map(r=>'<tr>'+r.map(c=>'<td>'+c+'</td>').join('')+'</tr>').join('')+'</tbody></table>';
}
async function tick(){
  try{
    const r = await fetch('/admin/api/stats?key='+encodeURIComponent(KEY));
    if(!r.ok) throw new Error('HTTP '+r.status+' (bad key?)');
    const d = await r.json();
    el('cards').innerHTML = [
      card('Online players', d.online, 'aqua'),
      card('Live rooms', d.rooms),
      card('In queue', d.queue),
      card('Accounts', d.accounts, 'gold'),
      card('Matches played', d.matches, 'gold'),
      card('Coins in play', d.coins),
      card('Gems in play', d.gems, 'pink'),
      card('Wins / losses', d.wins+' / '+d.losses),
      card('Ads watched', d.ads),
      card('Ads today', d.adsToday, 'pink'),
      card('New accounts (7d)', d.newAccounts)
    ].join('');
    const max = Math.max(1, ...d.days.map(x=>x.n));
    el('days').innerHTML = d.days.length
      ? d.days.map(x=>'<div class="bar"><span>'+x.d+'</span><i style="width:'+Math.round(100*x.n/max)+'%"></i><span>'+x.n+'</span></div>').join('')
      : '<p class="muted">No matches yet.</p>';
    el('matches').innerHTML = table(['Room','Winner','Score','Played'],
      d.recent.map(m=>[m.room, 'Team '+(m.winner+1), m.scores, (m.played||'').replace('T',' ').slice(0,16)]));
    el('top').innerHTML = table(['Player','Wins','Losses','Score','Games'],
      d.top.map(t=>[t.name,t.wins,t.losses,t.score,t.games]));
    el('upd').textContent = 'updated '+new Date().toLocaleTimeString();
  }catch(e){
    el('upd').textContent = 'error: '+e.message;
  }
}
tick(); setInterval(tick, 5000);
</script>
</body>
</html>
''';

  Future<void> _serveStatic(HttpRequest request) async {
    final root = Platform.environment['STATIC_DIR'] ?? 'web';
    var path = request.uri.path;
    if (path == '/' || path.isEmpty) path = '/index.html';
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.any((s) => s == '..' || s.contains('\\\\'))) {
      request.response.statusCode = 400;
      await request.response.close();
      return;
    }
    var file = File('$root/${segments.join('/')}');
    if (!await file.exists()) {
      file = File('$root/index.html');
      if (!await file.exists()) {
        request.response.statusCode = 404;
        request.response.write('Not found');
        await request.response.close();
        return;
      }
    }
    final ext = path.split('.').last.toLowerCase();
    final isIndex = file.path.endsWith('index.html');
    request.response.headers.contentType =
        isIndex ? ContentType.html : _contentType(ext);
    if (isIndex) {
      // The app itself renders the Android download link on the main menu.
      request.response.write(await file.readAsString());
    } else {
      await request.response.addStream(file.openRead());
    }
    await request.response.close();
  }

  ContentType _contentType(String ext) {
    switch (ext) {
      case 'html':
        return ContentType.html;
      case 'js':
        return ContentType('application', 'javascript', charset: 'utf-8');
      case 'css':
        return ContentType('text', 'css', charset: 'utf-8');
      case 'json':
        return ContentType.json;
      case 'png':
        return ContentType('image', 'png');
      case 'jpg':
      case 'jpeg':
        return ContentType('image', 'jpeg');
      case 'svg':
        return ContentType('image', 'svg+xml');
      case 'ico':
        return ContentType('image', 'x-icon');
      case 'wasm':
        return ContentType('application', 'wasm');
      case 'apk':
        return ContentType('application', 'vnd.android.package-archive');
      case 'txt':
        return ContentType.text;
      default:
        return ContentType.binary;
    }
  }

  void _onSocket(WebSocket socket) {
    final client = Client(socket, 'Player');
    _clients.add(client);
    socket.listen(
      (raw) => _onMessage(client, raw),
      onDone: () => _onDisconnect(client),
      onError: (_) => _onDisconnect(client),
    );
  }

  void _onMessage(Client client, dynamic raw) {
    Map<String, dynamic> message;
    try {
      message = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      client.sendError('Bad message.');
      return;
    }

    try {
      switch (message['type']) {
        case 'register':
          _register(client, message);
          break;
        case 'login':
          _login(client, message);
          break;
        case 'login_token':
          _loginToken(client, message);
          break;
        case 'leaderboard':
          _leaderboard(client);
          break;
        case 'wallet':
          _wallet(client);
          break;
        case 'ad_reward':
          _adReward(client, message);
          break;
        case 'settings_get':
          _settingsGet(client);
          break;
        case 'settings_set':
          _settingsSet(client, message);
          break;
        case 'missions_get':
          _missionsGet(client);
          break;
        case 'mission_update':
          _missionUpdate(client, message);
          break;
        case 'mission_claim':
          _missionClaim(client, message);
          break;
        case 'friends_list':
          _friendsList(client);
          break;
        case 'friend_add':
          _friendAdd(client, message);
          break;
        case 'friend_accept':
          _friendAccept(client, message);
          break;
        case 'friend_remove':
          _friendRemove(client, message);
          break;
        case 'invite_friend':
          _inviteFriend(client, message);
          break;
        case 'profile_get':
          _profileGet(client);
          break;
        case 'player_stats':
          _playerStats(client, message);
          break;
        case 'merge_progress':
          _mergeProgress(client, message);
          break;
        case 'practice_result':
          _practiceResult(client, message);
          break;
        case 'identify':
          final cid = (message['clientId'] as String?)?.trim();
          if (cid != null && cid.isNotEmpty && cid.length <= 128) {
            client.clientId = cid;
          }
          break;
        case 'ping':
          client.send({'type': 'pong'});
          break;
        case 'join':
          _join(client, message);
          break;
        case 'cancel':
          _leaveQueue(client);
          break;
        case 'play':
          _play(client, message);
          break;
        case 'stage':
          _stage(client, message);
          break;
        case 'pass':
          _pass(client);
          break;
        case 'leave':
        case 'quit':
          _detachFromRoom(client, permanent: true);
          break;
        case 'emote':
          _emote(client, message);
          break;
        default:
          client.sendError('Unknown message type.');
      }
    } catch (error) {
      client.sendError(error.toString());
    }
  }

  void _join(Client client, Map<String, dynamic> message) {
    if (client.inQueue || client.room != null) return;

    // Attach this socket to the logged-in account when it presents a token.
    // The account/auth socket is separate from the game socket, so without
    // this the match result cannot be credited to the player.
    if (client.userId == null) {
      final rawToken = (message['token'] as String?)?.trim();
      if (rawToken != null && rawToken.isNotEmpty) {
        _attachSession(client, rawToken);
      }
    }
    if (client.userId == null) {
      final raw = (message['name'] as String?)?.trim() ?? '';
      client.name =
          raw.isEmpty ? 'Player' : raw.substring(0, min(raw.length, 16));
    }
    final cid = (message['clientId'] as String?)?.trim();
    if (cid != null && cid.isNotEmpty) client.clientId = cid;

    // Cosmetic identity is relayed to the other seats so opponents see the
    // avatar and frame the player actually picked. Validate before trusting it.
    final rawAvatar = message['avatar'];
    if (rawAvatar is num) {
      client.avatarIndex = rawAvatar.toInt().clamp(0, 7);
    }
    final rawFrame = (message['frame'] as String?)?.trim();
    if (rawFrame != null &&
        rawFrame.startsWith('assets/frames/') &&
        rawFrame.length <= 120) {
      client.frameAsset = rawFrame;
    }

    // Back into a game this player left running?
    if (_resumeRoom(client)) return;

    // A dead socket can leave a ghost in the queue. Keep one entry per device.
    final ghostQueue =
        queue.where((c) => c != client && c.clientId == cid).toList();
    for (final ghost in ghostQueue) {
      ghost.inQueue = false;
      try {
        ghost.socket.close();
      } catch (_) {
        // Already gone.
      }
    }
    queue.removeWhere((c) => c != client && c.clientId == cid);

    client.inQueue = true;
    queue.add(client);
    _startMatchmakingClock();
    _notifyQueue();
  }

  void _sendStart(Client client, Room room, int seat) {
    client.send({
      'type': 'start',
      'room': room.id,
      'seat': seat,
      'players': [
        for (var i = 0; i < room.seats.length; i++)
          {
            'name': room.seats[i]?.name ?? 'Bot ${i + 1}',
            'seat': i,
            'team': i % 2,
            'bot': room.seats[i] == null,
            'level': room.seats[i]?.level ?? -1,
            'avatar': room.seats[i]?.avatarIndex ?? -1,
            'frame': room.seats[i]?.frameAsset ?? '',
          },
      ],
    });
  }

  bool _resumeRoom(Client client) {
    final cid = client.clientId;
    if (cid == null) return false;

    // A network drop can leave the old socket looking alive. The same device
    // reconnecting with its clientId takes its seat back from the ghost.
    for (final room in rooms) {
      if (room.status == 'gameover') continue;
      for (var seat = 0; seat < room.seats.length; seat++) {
        final old = room.seats[seat];
        if (old == null || old == client || old.clientId != cid) continue;
        room.seats[seat] = client;
        client.room = room;
        client.seat = seat;
        client.inQueue = false;
        old.room = null;
        old.seat = null;
        try {
          old.socket.close();
        } catch (_) {
          // The ghost socket may already be gone.
        }
        _savedSeats.remove(cid);
        _sendStart(client, room, seat);
        _publishRoom(room);
        return true;
      }
    }

    final saved = _savedSeats[cid];
    if (saved == null) return false;

    Room? room;
    for (final r in rooms) {
      if (r.id == saved.roomId) {
        room = r;
        break;
      }
    }
    if (room == null ||
        room.status == 'gameover' ||
        room.seats[saved.seat] != null) {
      _savedSeats.remove(cid);
      return false;
    }

    _savedSeats.remove(cid);
    room.seats[saved.seat] = client;
    client.room = room;
    client.seat = saved.seat;
    client.inQueue = false;
    client.name = saved.name;
    _sendStart(client, room, saved.seat);
    _publishRoom(room);
    return true;
  }

  void _startMatchmakingClock() {
    if (_matchmakingTimer != null) return;
    _matchDeadline = DateTime.now().add(const Duration(seconds: 20));
    _matchmakingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (queue.isEmpty) {
        timer.cancel();
        _matchmakingTimer = null;
        _matchDeadline = null;
        return;
      }

      final remaining = _matchDeadline!.difference(DateTime.now()).inSeconds;
      if (remaining <= 0) {
        timer.cancel();
        _matchmakingTimer = null;
        _matchDeadline = null;
        _startQueuedMatches();
      } else {
        _notifyQueue(remaining);
      }
    });
  }

  void _startQueuedMatches() {
    final waiting = queue.where((client) => client.alive).toList();
    queue.clear();
    while (waiting.isNotEmpty) {
      final seats = <Client?>[];
      for (var seat = 0; seat < kPlayersPerRoom; seat++) {
        final client = waiting.isEmpty ? null : waiting.removeAt(0);
        if (client != null) client.inQueue = false;
        seats.add(client);
      }

      final room = Room(_nextRoom++, seats);
      rooms.add(room);
      for (var seat = 0; seat < room.seats.length; seat++) {
        final client = room.seats[seat];
        if (client == null) continue;
        client.send({
          'type': 'start',
          'room': room.id,
          'seat': seat,
          'players': [
            for (var i = 0; i < room.seats.length; i++)
              {
                'name': room.seats[i]?.name ?? 'Bot ${i + 1}',
                'seat': i,
                'team': i % 2,
                'bot': room.seats[i] == null,
                'level': room.seats[i]?.level ?? -1,
                'avatar': room.seats[i]?.avatarIndex ?? -1,
                'frame': room.seats[i]?.frameAsset ?? '',
              },
          ],
        });
      }
      _publishRoom(room);
    }
    _notifyQueue(0);
  }

  void _notifyQueue([int? secondsRemaining]) {
    final remaining = secondsRemaining ??
        ((_matchDeadline?.difference(DateTime.now()).inMilliseconds ?? 20000) /
                1000)
            .ceil()
            .clamp(0, 20);
    for (var i = 0; i < queue.length; i++) {
      queue[i].send({
        'type': 'queued',
        'waiting': queue.length,
        'needed': kPlayersPerRoom,
        'position': i + 1,
        'secondsRemaining': remaining,
        // Queue order matches the seats the room will use, so the lobby can
        // show real avatars/names before the match starts.
        'players': [
          for (final c in queue)
            {
              'name': c.name,
              'you': c == queue[i],
              'bot': false,
              'level': c.level,
              'avatar': c.avatarIndex,
              'frame': c.frameAsset,
            },
        ],
      });
    }
  }

  void _leaveQueue(Client client) {
    if (!client.inQueue) return;
    client.inQueue = false;
    queue.remove(client);
    if (queue.isEmpty) {
      _matchmakingTimer?.cancel();
      _matchmakingTimer = null;
      _matchDeadline = null;
    }
    _notifyQueue();
  }

  String _hashPassword(String password) {
    final bytes = utf8.encode('domino-salt:$password');
    return sha256.convert(bytes).toString();
  }

  String _generateToken() {
    return '${Random().nextInt(1 << 32).toRadixString(16)}'
        '${Random().nextInt(1 << 32).toRadixString(16)}';
  }

  void _register(Client client, Map<String, dynamic> message) {
    final username = (message['username'] as String?)?.trim() ?? '';
    final password = (message['password'] as String?) ?? '';
    if (username.length < 3 || username.length > 16) {
      throw 'Username must be 3-16 characters.';
    }
    if (password.length < 4) {
      throw 'Password must be at least 4 characters.';
    }
    final hash = _hashPassword(password);
    try {
      db.execute(
        'INSERT INTO users(username, password_hash, created_at, level, xp) VALUES (?,?,?,?,?)',
        [username, hash, DateTime.now().toIso8601String(), 0, 0],
      );
    } catch (_) {
      throw 'Username already taken.';
    }
    final row =
        db.select('SELECT id FROM users WHERE username = ?', [username]).first;
    final userId = row['id'] as int;
    db.execute('INSERT OR IGNORE INTO stats(user_id) VALUES (?)', [userId]);
    db.execute('INSERT OR IGNORE INTO wallet(user_id) VALUES (?)', [userId]);
    db.execute('INSERT OR IGNORE INTO settings(user_id) VALUES (?)', [userId]);
    _ensureMissionRows(userId);
    client.userId = userId;
    client.level = 0;
    client.xp = 0;
    client.name = username;
    client.token = _generateToken();
    _saveSession(client.token!, userId);
    onlineUsers[userId] = client;
    client.send({
      'type': 'auth',
      'ok': true,
      'mode': 'register',
      'username': username,
      'token': client.token,
      'userId': userId,
      'level': 0,
      'xp': 0,
    });
  }

  void _login(Client client, Map<String, dynamic> message) {
    final username = (message['username'] as String?)?.trim() ?? '';
    final password = (message['password'] as String?) ?? '';
    final rows = db.select(
      'SELECT id, password_hash, level, xp FROM users WHERE username = ?',
      [username],
    );
    if (rows.isEmpty) throw 'Invalid credentials.';
    final row = rows.first;
    if (row['password_hash'] as String != _hashPassword(password)) {
      throw 'Invalid credentials.';
    }
    final userId = row['id'] as int;
    client.userId = userId;
    client.level = (row['level'] as num?)?.toInt() ?? 0;
    client.xp = (row['xp'] as num?)?.toInt() ?? 0;
    client.name = username;
    client.token = _generateToken();
    _saveSession(client.token!, userId);
    onlineUsers[userId] = client;
    client.send({
      'type': 'auth',
      'ok': true,
      'mode': 'login',
      'username': username,
      'token': client.token,
      'userId': userId,
      'level': client.level,
      'xp': client.xp,
    });
  }

  void _saveSession(String token, int userId) {
    db.execute(
      'INSERT OR REPLACE INTO sessions(token, user_id, created_at) VALUES (?,?,?)',
      [token, userId, DateTime.now().toIso8601String()],
    );
  }

  /// Attaches a socket to an account using a persisted session token.
  bool _attachSession(Client client, String token) {
    final rows = db.select(
      'SELECT u.id, u.username, u.level, u.xp '
      'FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token = ?',
      [token],
    );
    if (rows.isEmpty) return false;
    final r = rows.first;
    client.userId = r['id'] as int;
    client.name = r['username'] as String;
    client.level = (r['level'] as num?)?.toInt() ?? 0;
    client.xp = (r['xp'] as num?)?.toInt() ?? 0;
    client.token = token;
    onlineUsers[client.userId!] = client;
    return true;
  }

  void _loginToken(Client client, Map<String, dynamic> message) {
    final token = (message['token'] as String?)?.trim() ?? '';
    if (!_attachSession(client, token)) {
      client.send({
        'type': 'auth',
        'ok': false,
        'mode': 'token',
        'message': 'Session expired.',
      });
      return;
    }
    client.send({
      'type': 'auth',
      'ok': true,
      'mode': 'token',
      'username': client.name,
      'token': token,
      'userId': client.userId,
      'level': client.level,
      'xp': client.xp,
    });
  }

  void _leaderboard(Client client) {
    final rows = db.select('''
      SELECT u.username, s.wins, s.losses, s.total_score, s.games_played
      FROM stats s JOIN users u ON u.id = s.user_id
      ORDER BY s.total_score DESC, s.wins DESC
      LIMIT 20
    ''');
    client.send({
      'type': 'leaderboard',
      'entries': rows
          .map((r) => {
                'username': r['username'],
                'wins': r['wins'],
                'losses': r['losses'],
                'totalScore': r['total_score'],
                'gamesPlayed': r['games_played'],
              })
          .toList(),
    });
  }

  void _recordMatch(Room room) {
    if (room.matchRecorded) return;
    room.matchRecorded = true;
    _savedSeats.removeWhere((_, v) => v.roomId == room.id);
    final winner = room.winningTeam;
    if (winner == null) return;
    db.execute(
      'INSERT INTO matches(room_id, winner_team, scores, played_at) VALUES (?,?,?,?)',
      [
        room.id,
        winner,
        jsonEncode(room.scores),
        DateTime.now().toIso8601String()
      ],
    );
    for (var seat = 0; seat < 4; seat++) {
      final client = room.seats[seat];
      if (client == null || client.userId == null) continue;
      final team = seat % 2;
      final won = team == winner;
      final points = room.scores[team];
      db.execute('''
        INSERT INTO stats(user_id, games_played, wins, losses, total_score, win_streak)
        VALUES (?,?,?,?,?,?)
        ON CONFLICT(user_id) DO UPDATE SET
          games_played = games_played + 1,
          wins = wins + ?,
          losses = losses + ?,
          total_score = total_score + ?,
          win_streak = CASE WHEN ? THEN win_streak + 1 ELSE 0 END
      ''', [
        client.userId,
        1,
        won ? 1 : 0,
        won ? 0 : 1,
        points,
        won ? 1 : 0,
        won ? 1 : 0,
        won ? 0 : 1,
        points,
        won ? 1 : 0,
      ]);
      _ensureMissionRows(client.userId!);
      // play3: +1 per match
      db.execute(
        'UPDATE missions SET progress = progress + 1 WHERE user_id=? AND mission_key=?',
        [client.userId, 'play3'],
      );
      // doubles5: every double placed in this match counts once.
      if (room.doublesPlayed > 0) {
        db.execute(
          'UPDATE missions SET progress = progress + ? WHERE user_id=? AND mission_key=?',
          [room.doublesPlayed, client.userId, 'doubles5'],
        );
      }
      // score100: cumulative total score
      final tsRows = db.select(
          'SELECT total_score FROM stats WHERE user_id=?', [client.userId]);
      final totalScore =
          tsRows.isEmpty ? 0 : (tsRows.first['total_score'] as int);
      db.execute(
        'UPDATE missions SET progress = ? WHERE user_id=? AND mission_key=?',
        [totalScore, client.userId, 'score100'],
      );
      // win2: streak
      final streakRows = db.select(
          'SELECT win_streak FROM stats WHERE user_id=?', [client.userId]);
      final streak =
          streakRows.isEmpty ? 0 : (streakRows.first['win_streak'] as int);
      db.execute(
        'UPDATE missions SET progress = ? WHERE user_id=? AND mission_key=?',
        [streak, client.userId, 'win2'],
      );

      // Level / XP: every finished match gives XP (win more than loss), plus
      // a small bonus for match points and win streaks.
      final gained = Progression.matchXp(
        win: won,
        matchPoints: points,
        winStreak: won ? streak : 0,
      );
      final levelRows = db.select(
        'SELECT level, xp FROM users WHERE id = ?',
        [client.userId],
      );
      if (levelRows.isNotEmpty) {
        final next = Progression.apply(
          (levelRows.first['level'] as num?)?.toInt() ?? 0,
          (levelRows.first['xp'] as num?)?.toInt() ?? 0,
          gained,
        );
        db.execute(
          'UPDATE users SET level = ?, xp = ? WHERE id = ?',
          [next.level, next.xp, client.userId],
        );
        client.level = next.level;
        client.xp = next.xp;
      }

      // Match coins: also awarded online so the wallet matches local play.
      final coinReward = won ? 60 : 20;
      db.execute(
        'INSERT INTO wallet(user_id, coins) VALUES (?, ?) '
        'ON CONFLICT(user_id) DO UPDATE SET coins = coins + ?',
        [client.userId, coinReward, coinReward],
      );

      // noPass: complete if no passes this hand
      if (room.passes == 0) {
        db.execute(
          'UPDATE missions SET progress = 1 WHERE user_id=? AND mission_key=?',
          [client.userId, 'noPass'],
        );
      }
    }
  }

  /// Practice is local by default, but a logged-in player wants that progress
  /// to persist. It counts for level/XP and coins, but not for the competitive
  /// `total_score` used by the leaderboard.
  void _practiceResult(Client client, Map<String, dynamic> message) {
    if (client.userId == null) throw 'Login required.';
    final win = message['win'] == true;
    final points = ((message['points'] as num?)?.toInt() ?? 0).clamp(0, 1000);
    final rows = db.select(
      'SELECT level, xp FROM users WHERE id = ?',
      [client.userId],
    );
    if (rows.isEmpty) return;

    db.execute('''
      INSERT INTO stats(user_id, games_played, wins, losses, win_streak)
      VALUES (?,?,?,?,?)
      ON CONFLICT(user_id) DO UPDATE SET
        games_played = games_played + 1,
        wins = wins + ?,
        losses = losses + ?,
        win_streak = CASE WHEN ? THEN win_streak + 1 ELSE 0 END
    ''', [
      client.userId,
      1,
      win ? 1 : 0,
      win ? 0 : 1,
      win ? 1 : 0,
      win ? 1 : 0,
      win ? 0 : 1,
      win ? 1 : 0,
    ]);

    final streakRows = db.select(
      'SELECT win_streak FROM stats WHERE user_id = ?',
      [client.userId],
    );
    final streak =
        streakRows.isEmpty ? 0 : (streakRows.first['win_streak'] as int);
    // Practice advances the same per-account missions as online play, except
    // score100 which tracks the competitive total score.
    _ensureMissionRows(client.userId!);
    db.execute(
      'UPDATE missions SET progress = progress + 1 WHERE user_id=? AND mission_key=?',
      [client.userId, 'play3'],
    );
    db.execute(
      'UPDATE missions SET progress = ? WHERE user_id=? AND mission_key=?',
      [streak, client.userId, 'win2'],
    );
    final gained = Progression.matchXp(
      win: win,
      matchPoints: points,
      winStreak: win ? streak : 0,
    );
    final next = Progression.apply(
      (rows.first['level'] as num?)?.toInt() ?? 0,
      (rows.first['xp'] as num?)?.toInt() ?? 0,
      gained,
    );
    db.execute(
      'UPDATE users SET level = ?, xp = ? WHERE id = ?',
      [next.level, next.xp, client.userId],
    );
    client.level = next.level;
    client.xp = next.xp;

    final coinReward = win ? 60 : 20;
    db.execute(
      'INSERT INTO wallet(user_id, coins) VALUES (?, ?) '
      'ON CONFLICT(user_id) DO UPDATE SET coins = coins + ?',
      [client.userId, coinReward, coinReward],
    );

    _profileGet(client);
  }

  void _adReward(Client client, Map<String, dynamic> message) {
    final type = (message['rewardType'] as String?) ?? 'coins';
    if (type != 'coins' && type != 'gems') throw 'Bad reward type.';
    if (client.userId == null) {
      // Guests have no account wallet; the client keeps the reward locally.
      client.send({
        'type': 'ad_reward',
        'ok': true,
        'guest': true,
        'rewardType': type,
      });
      return;
    }
    final today = db.select(
      "SELECT COUNT(*) AS n FROM ad_rewards "
      "WHERE user_id = ? AND created_at >= date('now')",
      [client.userId],
    );
    final used = today.isEmpty ? 0 : (today.first['n'] as num).toInt();
    if (used >= kDailyAdRewards) {
      client.send({
        'type': 'ad_reward',
        'ok': false,
        'message': 'Daily ad reward limit reached.',
      });
      return;
    }
    final coins = type == 'coins' ? kAdRewardCoins : 0;
    final gems = type == 'gems' ? kAdRewardGems : 0;
    db.execute(
      'INSERT INTO ad_rewards(user_id, reward_type, created_at) '
      'VALUES (?,?,?)',
      [client.userId, type, DateTime.now().toIso8601String()],
    );
    db.execute('INSERT OR IGNORE INTO wallet(user_id) VALUES (?)', [
      client.userId,
    ]);
    db.execute(
      'UPDATE wallet SET coins = coins + ?, gems = gems + ? WHERE user_id = ?',
      [coins, gems, client.userId],
    );
    client.send({
      'type': 'ad_reward',
      'ok': true,
      'rewardType': type,
      'coins': coins,
      'gems': gems,
    });
    _wallet(client);
  }

  void _wallet(Client client) {
    if (client.userId == null) throw 'Login required.';
    final rows = db.select(
      'SELECT coins, gems FROM wallet WHERE user_id = ?',
      [client.userId],
    );
    int coins = 0;
    int gems = 0;
    if (rows.isNotEmpty) {
      coins = rows.first['coins'] as int;
      gems = rows.first['gems'] as int;
    } else {
      db.execute(
          'INSERT OR IGNORE INTO wallet(user_id) VALUES (?)', [client.userId]);
    }
    client.send({'type': 'wallet', 'coins': coins, 'gems': gems});
  }

  void _settingsGet(Client client) {
    if (client.userId == null) throw 'Login required.';
    db.execute(
        'INSERT OR IGNORE INTO settings(user_id) VALUES (?)', [client.userId]);
    final rows = db.select(
      'SELECT sound, music, vibration, hints FROM settings WHERE user_id = ?',
      [client.userId],
    );
    final r = rows.first;
    client.send({
      'type': 'settings',
      'sound': (r['sound'] as int) == 1,
      'music': (r['music'] as int) == 1,
      'vibration': (r['vibration'] as int) == 1,
      'hints': (r['hints'] as int) == 1,
    });
  }

  void _settingsSet(Client client, Map<String, dynamic> message) {
    if (client.userId == null) throw 'Login required.';
    db.execute(
        'INSERT OR IGNORE INTO settings(user_id) VALUES (?)', [client.userId]);
    db.execute(
      'UPDATE settings SET sound=?, music=?, vibration=?, hints=? WHERE user_id=?',
      [
        (message['sound'] == true) ? 1 : 0,
        (message['music'] == true) ? 1 : 0,
        (message['vibration'] == true) ? 1 : 0,
        (message['hints'] == true) ? 1 : 0,
        client.userId,
      ],
    );
    _settingsGet(client);
  }

  void _ensureMissionRows(int userId) {
    for (final m in kMissions) {
      db.execute(
        'INSERT OR IGNORE INTO missions(user_id, mission_key, progress, claimed, updated_at) VALUES (?,?,?,?,?)',
        [userId, m['key'], 0, 0, DateTime.now().toIso8601String()],
      );
    }
  }

  void _missionsGet(Client client) {
    if (client.userId == null) throw 'Login required.';
    _ensureMissionRows(client.userId!);
    final rows = db.select(
      'SELECT mission_key, progress, claimed FROM missions WHERE user_id = ?',
      [client.userId],
    );
    final byKey = {for (final r in rows) r['mission_key'] as String: r};
    client.send({
      'type': 'missions',
      'missions': kMissions.map((m) {
        final r = byKey[m['key'] as String];
        return {
          'key': m['key'],
          'title': m['title'],
          'subtitle': m['subtitle'],
          'target': m['target'],
          'reward': m['reward'],
          'progress': r == null ? 0 : (r['progress'] as int),
          'claimed': r == null ? false : (r['claimed'] as int) == 1,
        };
      }).toList(),
    });
  }

  void _missionUpdate(Client client, Map<String, dynamic> message) {
    if (client.userId == null) throw 'Login required.';
    final key = message['key'] as String?;
    final progress = (message['progress'] as num?)?.toInt();
    if (key == null || progress == null) throw 'Bad mission update.';
    _ensureMissionRows(client.userId!);
    db.execute(
      'UPDATE missions SET progress=?, updated_at=? WHERE user_id=? AND mission_key=?',
      [progress, DateTime.now().toIso8601String(), client.userId, key],
    );
    _missionsGet(client);
  }

  void _missionClaim(Client client, Map<String, dynamic> message) {
    if (client.userId == null) throw 'Login required.';
    final key = message['key'] as String?;
    if (key == null) throw 'Bad mission.';
    _ensureMissionRows(client.userId!);
    final rows = db.select(
      'SELECT progress, claimed FROM missions WHERE user_id=? AND mission_key=?',
      [client.userId, key],
    );
    if (rows.isEmpty) throw 'Unknown mission.';
    final r = rows.first;
    final progress = r['progress'] as int;
    final claimed = (r['claimed'] as int) == 1;
    final mission =
        kMissions.firstWhere((m) => m['key'] == key, orElse: () => {});
    if (mission.isEmpty) throw 'Unknown mission.';
    final target = mission['target'] as int;
    final reward = mission['reward'] as int;
    if (progress < target) throw 'Mission not complete.';
    if (claimed) throw 'Already claimed.';
    db.execute(
      'UPDATE missions SET claimed=1 WHERE user_id=? AND mission_key=?',
      [client.userId, key],
    );
    db.execute(
        'INSERT OR IGNORE INTO wallet(user_id) VALUES (?)', [client.userId]);
    db.execute('UPDATE wallet SET coins = coins + ? WHERE user_id = ?',
        [reward, client.userId]);
    _wallet(client);
    _missionsGet(client);
  }

  void _friendsList(Client client) {
    if (client.userId == null) throw 'Login required.';
    final rows = db.select('''
      SELECT u.id, u.username, f.status
      FROM friends f JOIN users u ON u.id = f.friend_id
      WHERE f.user_id = ?
    ''', [client.userId]);
    client.send({
      'type': 'friends',
      'friends': rows
          .map((r) => {
                'id': r['id'],
                'username': r['username'],
                'status': r['status'],
              })
          .toList(),
    });
  }

  void _friendAdd(Client client, Map<String, dynamic> message) {
    if (client.userId == null) throw 'Login required.';
    final name = (message['username'] as String?)?.trim() ?? '';
    if (name.isEmpty) throw 'Username required.';
    final rows = db.select('SELECT id FROM users WHERE username = ?', [name]);
    if (rows.isEmpty) throw 'User not found.';
    final friendId = rows.first['id'] as int;
    if (friendId == client.userId) throw 'Cannot add yourself.';
    db.execute(
      'INSERT OR IGNORE INTO friends(user_id, friend_id, status, created_at) VALUES (?,?,?,?)',
      [client.userId, friendId, 'pending', DateTime.now().toIso8601String()],
    );
    // mirror pending request on the other side as 'incoming'
    db.execute(
      'INSERT OR IGNORE INTO friends(user_id, friend_id, status, created_at) VALUES (?,?,?,?)',
      [friendId, client.userId, 'incoming', DateTime.now().toIso8601String()],
    );
    _friendsList(client);
  }

  void _friendAccept(Client client, Map<String, dynamic> message) {
    if (client.userId == null) throw 'Login required.';
    final friendId = (message['friendId'] as num?)?.toInt();
    if (friendId == null) throw 'Bad request.';
    db.execute(
      'UPDATE friends SET status=? WHERE user_id=? AND friend_id=?',
      ['accepted', client.userId, friendId],
    );
    db.execute(
      'UPDATE friends SET status=? WHERE user_id=? AND friend_id=?',
      ['accepted', friendId, client.userId],
    );
    _friendsList(client);
  }

  void _friendRemove(Client client, Map<String, dynamic> message) {
    if (client.userId == null) throw 'Login required.';
    final friendId = (message['friendId'] as num?)?.toInt();
    if (friendId == null) throw 'Bad request.';
    db.execute('DELETE FROM friends WHERE user_id=? AND friend_id=?',
        [client.userId, friendId]);
    db.execute('DELETE FROM friends WHERE user_id=? AND friend_id=?',
        [friendId, client.userId]);
    _friendsList(client);
  }

  /// Merges guest-only progress (earned while not logged in) into an account.
  void _mergeProgress(Client client, Map<String, dynamic> message) {
    final uid = client.userId;
    if (uid == null) {
      client.send({'type': 'progress_merged', 'ok': false});
      return;
    }
    final games =
        ((message['games'] as num?)?.toInt() ?? 0).clamp(0, 100000).toInt();
    final wins =
        ((message['wins'] as num?)?.toInt() ?? 0).clamp(0, games).toInt();
    final losses = ((message['losses'] as num?)?.toInt() ?? 0)
        .clamp(0, games - wins)
        .toInt();
    final xpGain =
        ((message['xp'] as num?)?.toInt() ?? 0).clamp(0, 500000).toInt();
    final coinGain =
        ((message['coins'] as num?)?.toInt() ?? 0).clamp(0, 500000).toInt();

    if (games > 0) {
      db.execute('''
        INSERT INTO stats(user_id, games_played, wins, losses, win_streak)
        VALUES (?,?,?,?,0)
        ON CONFLICT(user_id) DO UPDATE SET
          games_played = games_played + excluded.games_played,
          wins = wins + excluded.wins,
          losses = losses + excluded.losses
      ''', [uid, games, wins, losses]);
    }
    if (xpGain > 0) {
      final rows = db.select('SELECT level, xp FROM users WHERE id = ?', [uid]);
      if (rows.isNotEmpty) {
        final next = Progression.apply(
          (rows.first['level'] as num?)?.toInt() ?? 0,
          (rows.first['xp'] as num?)?.toInt() ?? 0,
          xpGain,
        );
        db.execute(
          'UPDATE users SET level = ?, xp = ? WHERE id = ?',
          [next.level, next.xp, uid],
        );
        client.level = next.level;
        client.xp = next.xp;
      }
    }
    if (coinGain > 0) {
      db.execute(
        'INSERT INTO wallet(user_id, coins) VALUES (?, ?) '
        'ON CONFLICT(user_id) DO UPDATE SET coins = coins + ?',
        [uid, coinGain, coinGain],
      );
    }
    if (games > 0) {
      _ensureMissionRows(uid);
      db.execute(
        'UPDATE missions SET progress = progress + ? WHERE user_id = ? AND mission_key = ?',
        [games, uid, 'play3'],
      );
    }
    client.send({
      'type': 'progress_merged',
      'ok': true,
      'games': games,
      'wins': wins,
      'losses': losses,
    });
  }

  void _playerStats(Client client, Map<String, dynamic> message) {
    final room = client.room;
    if (room == null) return;
    final seat = (message['seat'] as num?)?.toInt();
    if (seat == null || seat < 0 || seat >= room.seats.length) return;
    final target = room.seats[seat];
    if (target == null) {
      client.send({
        'type': 'player_stats',
        'seat': seat,
        'name': 'Bot ${seat + 1}',
        'bot': true,
        'guest': false,
        'level': -1,
        'avatar': -1,
        'frame': '',
        'gamesPlayed': 0,
        'wins': 0,
        'losses': 0,
        'totalScore': 0,
        'winStreak': 0,
      });
      return;
    }
    var name = target.name;
    var level = target.level;
    var games = 0;
    var wins = 0;
    var losses = 0;
    var total = 0;
    var streak = 0;
    final uid = target.userId;
    if (uid != null) {
      final u =
          db.select('SELECT username, level FROM users WHERE id = ?', [uid]);
      if (u.isNotEmpty) {
        name = (u.first['username'] ?? name).toString();
        level = (u.first['level'] as num?)?.toInt() ?? level;
      }
      final st = db.select(
        'SELECT games_played, wins, losses, total_score, win_streak FROM stats WHERE user_id = ?',
        [uid],
      );
      if (st.isNotEmpty) {
        games = (st.first['games_played'] as num?)?.toInt() ?? 0;
        wins = (st.first['wins'] as num?)?.toInt() ?? 0;
        losses = (st.first['losses'] as num?)?.toInt() ?? 0;
        total = (st.first['total_score'] as num?)?.toInt() ?? 0;
        streak = (st.first['win_streak'] as num?)?.toInt() ?? 0;
      }
    }
    client.send({
      'type': 'player_stats',
      'seat': seat,
      'name': name,
      'bot': false,
      'guest': uid == null,
      'level': level,
      'avatar': target.avatarIndex,
      'frame': target.frameAsset,
      'gamesPlayed': games,
      'wins': wins,
      'losses': losses,
      'totalScore': total,
      'winStreak': streak,
    });
  }

  void _profileGet(Client client) {
    if (client.userId == null) throw 'Login required.';
    final rows = db.select(
        'SELECT username, created_at, level, xp FROM users WHERE id = ?',
        [client.userId]);
    if (rows.isEmpty) throw 'User not found.';
    final u = rows.first;
    client.level = (u['level'] as num?)?.toInt() ?? 0;
    client.xp = (u['xp'] as num?)?.toInt() ?? 0;
    final stats = db.select(
        'SELECT games_played, wins, losses, total_score FROM stats WHERE user_id = ?',
        [client.userId]);
    final s = stats.isEmpty ? null : stats.first;
    _wallet(client);
    _settingsGet(client);
    _missionsGet(client);
    client.send({
      'type': 'profile',
      'username': u['username'],
      'createdAt': u['created_at'],
      'level': u['level'] ?? 1,
      'xp': u['xp'] ?? 0,
      'gamesPlayed': s == null ? 0 : s['games_played'],
      'wins': s == null ? 0 : s['wins'],
      'losses': s == null ? 0 : s['losses'],
      'totalScore': s == null ? 0 : s['total_score'],
    });
  }

  void _inviteFriend(Client client, Map<String, dynamic> message) {
    if (client.userId == null) throw 'Login required.';
    final friendId = (message['friendId'] as num?)?.toInt();
    if (friendId == null) throw 'Bad request.';
    final friend = onlineUsers[friendId];
    if (friend == null || !friend.alive) throw 'Friend is offline.';
    _leaveQueue(client);
    _leaveQueue(friend);
    final seats = <Client?>[client, friend, null, null];
    final room = Room(_nextRoom++, seats);
    rooms.add(room);
    for (var seat = 0; seat < room.seats.length; seat++) {
      final c = room.seats[seat];
      if (c == null) continue;
      c.send({
        'type': 'start',
        'room': room.id,
        'seat': seat,
        'players': [
          for (var i = 0; i < room.seats.length; i++)
            {
              'name': room.seats[i]?.name ?? 'Bot ${i + 1}',
              'seat': i,
              'team': i % 2,
              'bot': room.seats[i] == null,
              'level': room.seats[i]?.level ?? -1,
              'avatar': room.seats[i]?.avatarIndex ?? -1,
              'frame': room.seats[i]?.frameAsset ?? '',
            },
        ],
      });
    }
    _publishRoom(room);
  }

  void _play(Client client, Map<String, dynamic> message) {
    final room = client.room;
    if (room == null) throw 'You are not in a game.';
    final rawTile = message['tile'];
    if (rawTile is! List || rawTile.length != 2) throw 'Bad tile.';
    final tile = Tile(rawTile[0] as int, rawTile[1] as int);
    room.play(client.seat!, tile, (message['side'] as String?) ?? 'right');
    room.setStaged(client.seat!, false);
    if (tile.a == tile.b) room.doublesPlayed++;
    _publishRoom(room);
  }

  void _stage(Client client, Map<String, dynamic> message) {
    final room = client.room;
    final seat = client.seat;
    if (room == null || seat == null || room.status != 'playing') return;
    room.setStaged(seat, message['ready'] == true);
  }

  void _emote(Client client, Map<String, dynamic> message) {
    final room = client.room;
    final seat = client.seat;
    if (room == null || seat == null) return;
    final emote = (message['emote'] as String?)?.trim();
    if (emote == null || emote.isEmpty) return;
    room.broadcastEmote(seat, emote);
  }

  void _pass(Client client) {
    final room = client.room;
    if (room == null) throw 'You are not in a game.';
    room.pass(client.seat!);
    room.setStaged(client.seat!, false);
    _publishRoom(room);
  }

  void _publishRoom(Room room) {
    if (room.status != 'playing') room.clearStaged();
    if (room.status == 'gameover') _recordMatch(room);
    final type = room.status == 'gameover' ? 'gameover' : 'state';
    room.broadcast(type);
    _scheduleBotTurn(room);
    _scheduleHandover(room);
  }

  /// Holds the table for 5.2s after a hand so clients can run the reveal.
  void _scheduleHandover(Room room) {
    if (room.status != 'handover') {
      _handoverTimers.remove(room)?.cancel();
      return;
    }
    if (_handoverTimers.containsKey(room)) return;
    _handoverTimers[room] = Timer(const Duration(milliseconds: 8600), () {
      _handoverTimers.remove(room);
      if (!rooms.contains(room) || room.status != 'handover') return;
      room.resumeAfterHandover();
      _publishRoom(room);
    });
  }

  void _scheduleBotTurn(Room room) {
    if (room.status != 'playing' || !room.isBotTurn) {
      _botTimers.remove(room)?.cancel();
      return;
    }
    if (_botTimers.containsKey(room)) return;

    _botTimers[room] = Timer(const Duration(milliseconds: 2500), () {
      _botTimers.remove(room);
      if (!rooms.contains(room) ||
          room.status != 'playing' ||
          !room.isBotTurn) {
        return;
      }
      room.playBotTurn();
      _publishRoom(room);
    });
  }

  /// Takes a player off the table. [permanent] (quit) clears the saved seat
  /// so they cannot come back; otherwise the seat is remembered and the bot
  /// plays the hand until they rejoin.
  void _detachFromRoom(Client client, {required bool permanent}) {
    final room = client.room;
    if (room == null) return;
    client.room = null;
    final seat = client.seat;
    client.seat = null;
    if (seat == null) return;

    final cid = client.clientId;
    if (!permanent && cid != null && room.status != 'gameover') {
      _savedSeats[cid] = (roomId: room.id, seat: seat, name: client.name);
    } else if (cid != null) {
      _savedSeats.remove(cid);
    }

    room.setStaged(seat, false);
    room.seats[seat] = null; // the bot plays the remaining hand
    if (room.status == 'gameover') {
      _maybeRemoveRoom(room);
      return;
    }
    room.lastMessage = '${client.name} left · bot is playing';
    _publishRoom(room);
  }

  void _maybeRemoveRoom(Room room) {
    if (room.status != 'gameover') return;
    if (room.seats.any((c) => c != null)) return;
    rooms.remove(room);
    _botTimers.remove(room)?.cancel();
    _handoverTimers.remove(room)?.cancel();
    _savedSeats.removeWhere((_, v) => v.roomId == room.id);
  }

  void _onDisconnect(Client client) {
    // Both the account socket and the game socket can exist for one player.
    // Only clear the account from onlineUsers when no socket remains, and pick
    // another live socket as the replacement otherwise.
    if (!_clients.remove(client)) return;
    final uid = client.userId;
    if (uid != null) {
      Client? replacement;
      for (final other in _clients) {
        if (other.userId == uid && other.alive) {
          replacement = other;
          break;
        }
      }
      if (replacement != null) {
        onlineUsers[uid] = replacement;
      } else {
        onlineUsers.remove(uid);
      }
    }
    _leaveQueue(client);
    _detachFromRoom(client, permanent: false);
  }
}

Future<void> main(List<String> args) async {
  final port = int.tryParse(Platform.environment['PORT'] ?? '') ??
      (args.isNotEmpty ? int.tryParse(args[0]) ?? 8080 : 8080);
  await Server().start(port);
}
