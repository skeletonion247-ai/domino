import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'frame_catalog.dart';
import 'player_profile.dart';

class AccountService extends ChangeNotifier {
  AccountService._();
  static final AccountService instance = AccountService._();

  /// Stable id for this app session, shared by the account socket and the game
  /// socket so the server counts this device as one online player.
  static final String clientId =
      'c${DateTime.now().microsecondsSinceEpoch}${math.Random().nextInt(1 << 30)}';

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;

  String get _host {
    final base = Uri.base.host;
    return base.isEmpty ? 'domino.sahla4eco.com' : base;
  }

  bool get isLocal =>
      _host == '127.0.0.1' || _host == 'localhost' || _host == '0.0.0.0';

  Uri get _uri {
    final base = Uri.base;
    if (isLocal) {
      return Uri(scheme: 'ws', host: _host, port: 8080);
    }
    // Local LAN pages (http://<ip>:8080) talk straight to the same port.
    if (base.scheme == 'http' && base.port != 443) {
      return Uri(
        scheme: 'ws',
        host: _host,
        port: base.port == 80 ? 8080 : base.port,
      );
    }
    return Uri(scheme: 'wss', host: _host);
  }

  int? userId;
  String? token;
  String? username;
  int coins = 0;
  int gems = 0;
  int gamesPlayed = 0;
  int wins = 0;
  int losses = 0;
  int totalScore = 0;
  bool sound = true;
  bool music = true;
  bool vibration = true;
  bool hints = false;
  bool connected = false;
  String? error;

  List<Map<String, dynamic>> leaderboard = [];
  List<Map<String, dynamic>> missions = [];
  List<Map<String, dynamic>> friends = [];
  Completer<Map<String, dynamic>?>? _adRewardCompleter;

  /// When false, [connect] does nothing. Widget tests switch this off so the
  /// suite never opens a real socket (which leaves a pending connect timer).
  bool autoConnect = true;

  SharedPreferences? _prefs;
  bool _sessionLoaded = false;

  /// Restores a saved login token so the account (and its real level/XP)
  /// survives app restarts. Safe to call more than once.
  Future<void> loadSession() async {
    if (_sessionLoaded) return;
    _sessionLoaded = true;
    try {
      _prefs = await SharedPreferences.getInstance();
      token = _prefs!.getString('session.token');
      username = _prefs!.getString('session.username');
      userId = _prefs!.getInt('session.userId');
    } catch (_) {
      // No persistence available: stay logged out.
    }
  }

  Future<void> _saveSession() async {
    final p = _prefs;
    if (p == null) return;
    if (token == null) {
      await p.remove('session.token');
    } else {
      await p.setString('session.token', token!);
    }
    if (username == null) {
      await p.remove('session.username');
    } else {
      await p.setString('session.username', username!);
    }
    if (userId == null) {
      await p.remove('session.userId');
    } else {
      await p.setInt('session.userId', userId!);
    }
  }

  Future<void> connect() async {
    if (!autoConnect) return;
    await loadSession();
    if (_channel != null) return;
    try {
      final ch = WebSocketChannel.connect(_uri);
      _channel = ch;
      _subscription = ch.stream.listen(
        _onMessage,
        onError: (Object e) {
          error = '$e';
          notifyListeners();
        },
        onDone: () {
          connected = false;
          _channel = null;
          notifyListeners();
        },
      );
      await ch.ready;
      connected = true;
      notifyListeners();
      _send({'type': 'identify', 'clientId': clientId});
      // Silent auto-login when a previous session token was saved.
      final savedToken = token;
      if (savedToken != null && savedToken.isNotEmpty) {
        _send({'type': 'login_token', 'token': savedToken});
      }
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  void _onMessage(dynamic raw) {
    Map<String, dynamic> m;
    try {
      m = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (m['type']) {
      case 'auth':
        if (m['ok'] == true) {
          final authenticatedUserId = (m['userId'] as num?)?.toInt();
          if (userId != authenticatedUserId) {
            missions = [];
            PlayerProfile.instance.setUnlockedFrameAssets(const []);
          }
          userId = authenticatedUserId;
          token = m['token']?.toString();
          username = m['username']?.toString();
          error = null;
          PlayerProfile.instance.setLevel(
            (m['level'] as num?)?.toInt() ?? 0,
            (m['xp'] as num?)?.toInt() ?? 0,
          );
          // Merge any guest-only progress (not logged in) into this account.
          final pending = PlayerProfile.instance;
          if (pending.hasPendingProgress) {
            _send({
              'type': 'merge_progress',
              'games': pending.pendingGames,
              'wins': pending.pendingWins,
              'losses': pending.pendingLosses,
              'xp': pending.pendingXp,
              'coins': pending.pendingCoins,
            });
          }
          _saveSession();
          requestWallet();
          requestSettings();
          requestProfile();
        } else {
          error = m['message']?.toString() ?? 'Auth failed';
        }
        break;
      case 'progress_merged':
        PlayerProfile.instance.clearPendingProgress();
        break;
      case 'wallet':
        coins = (m['coins'] as num?)?.toInt() ?? coins;
        gems = (m['gems'] as num?)?.toInt() ?? gems;
        _syncProfile();
        break;
      case 'profile':
        username = m['username']?.toString() ?? username;
        gamesPlayed = (m['gamesPlayed'] as num?)?.toInt() ?? gamesPlayed;
        wins = (m['wins'] as num?)?.toInt() ?? wins;
        losses = (m['losses'] as num?)?.toInt() ?? losses;
        totalScore = (m['totalScore'] as num?)?.toInt() ?? totalScore;
        if (m['level'] != null) {
          PlayerProfile.instance.setLevel(
            (m['level'] as num).toInt(),
            (m['xp'] as num?)?.toInt(),
          );
        }
        _syncProfile();
        break;
      case 'settings':
        sound = m['sound'] == true;
        music = m['music'] == true;
        vibration = m['vibration'] == true;
        hints = m['hints'] == true;
        final p = PlayerProfile.instance;
        p.setSound(sound);
        p.setMusic(music);
        p.setVibration(vibration);
        p.setHints(hints);
        break;
      case 'leaderboard':
        leaderboard = (m['entries'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        break;
      case 'missions':
        missions = (m['missions'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final claimedMissionKeys = missions
            .where((mission) => mission['claimed'] == true)
            .map((mission) => mission['key']?.toString())
            .whereType<String>()
            .toSet();
        PlayerProfile.instance.setUnlockedFrameAssets(
          kFrames
              .where((frame) => claimedMissionKeys.contains(frame.missionKey))
              .map((frame) => frame.asset),
        );
        break;
      case 'friends':
        friends = (m['friends'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        break;
      case 'ad_reward':
        final pending = _adRewardCompleter;
        _adRewardCompleter = null;
        if (pending != null && !pending.isCompleted) pending.complete(m);
        break;
      case 'error':
        error = m['message']?.toString();
        final pendingAd = _adRewardCompleter;
        if (pendingAd != null && !pendingAd.isCompleted) {
          _adRewardCompleter = null;
          pendingAd.complete({'ok': false, 'message': error});
        }
        if (error == 'Session expired.') {
          token = null;
          userId = null;
          username = null;
          missions = [];
          PlayerProfile.instance.setUnlockedFrameAssets(const []);
          _saveSession();
        }
        break;
    }
    notifyListeners();
  }

  void _syncProfile() {
    final p = PlayerProfile.instance;
    if (username != null) p.setName(username!);
    p.setCoins(coins);
    p.setGems(gems);
    p.setWins(wins);
    p.setLosses(losses);
  }

  void _send(Map<String, Object?> msg) {
    final ch = _channel;
    if (ch == null) return;
    try {
      ch.sink.add(jsonEncode(msg));
    } catch (_) {}
  }

  Future<void> register(String username, String password) async {
    await connect();
    _send({'type': 'register', 'username': username, 'password': password});
  }

  Future<void> login(String username, String password) async {
    await connect();
    _send({'type': 'login', 'username': username, 'password': password});
  }

  void logout() {
    userId = null;
    token = null;
    username = null;
    coins = 0;
    gems = 0;
    leaderboard = [];
    missions = [];
    PlayerProfile.instance.setUnlockedFrameAssets(const []);
    _saveSession();
    notifyListeners();
  }

  void requestWallet() => _send({'type': 'wallet'});

  /// Asks the server to credit a store reward after the player watched a
  /// rewarded ad. Self-reported until AdMob server-side verification is
  /// enabled, so the server enforces a strict daily cap.
  Future<Map<String, dynamic>?> claimAdReward(String rewardType) async {
    await loadSession();
    if (userId == null) return null;
    if (_channel == null) {
      await connect();
    } else if (!connected) {
      // connect() is in flight; wait until it sent identify + login_token so
      // the reward is credited to the account instead of a guest socket.
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!connected && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    if (_channel == null) {
      return {'ok': false, 'message': 'No connection to the game server.'};
    }
    final completer = Completer<Map<String, dynamic>?>();
    _adRewardCompleter = completer;
    _send({'type': 'ad_reward', 'rewardType': rewardType});
    return completer.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        if (identical(_adRewardCompleter, completer)) {
          _adRewardCompleter = null;
        }
        return {'ok': false, 'message': 'No response from the server.'};
      },
    );
  }

  void requestSettings() => _send({'type': 'settings_get'});

  void requestProfile() => _send({'type': 'profile_get'});

  /// Reports a finished practice match so a logged-in account earns XP/coins
  /// from it too (practice is excluded from the competitive leaderboard score).
  void recordPracticeResult({required bool win, required int points}) {
    if (userId == null) return;
    _send({'type': 'practice_result', 'win': win, 'points': points});
  }

  void updateSettings({
    bool? sound,
    bool? music,
    bool? vibration,
    bool? hints,
  }) {
    this.sound = sound ?? this.sound;
    this.music = music ?? this.music;
    this.vibration = vibration ?? this.vibration;
    this.hints = hints ?? this.hints;
    _send({
      'type': 'settings_set',
      'sound': this.sound,
      'music': this.music,
      'vibration': this.vibration,
      'hints': this.hints,
    });
    notifyListeners();
  }

  void requestLeaderboard() => _send({'type': 'leaderboard'});

  void _requestMissions() => requestMissions();
  void requestMissions() => _send({'type': 'missions_get'});

  void updateMission(String key, int progress) =>
      _send({'type': 'mission_update', 'key': key, 'progress': progress});

  void claimMission(String key) => _send({'type': 'mission_claim', 'key': key});

  void requestFriends() => _send({'type': 'friends_list'});

  void addFriend(String username) =>
      _send({'type': 'friend_add', 'username': username});

  void acceptFriend(int friendId) =>
      _send({'type': 'friend_accept', 'friendId': friendId});

  void removeFriend(int friendId) =>
      _send({'type': 'friend_remove', 'friendId': friendId});

  void inviteFriend(int friendId) =>
      _send({'type': 'invite_friend', 'friendId': friendId});
}
