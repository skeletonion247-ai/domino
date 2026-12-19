import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../l10n/translations.dart';
import '../models/domino_tile.dart';
import '../models/game_state.dart';
import '../models/player.dart';
import '../theme/arcade_ui.dart';
import '../widgets/brick_throw.dart';
import '../widgets/emote_burst.dart';
import '../widgets/emote_picker.dart';
import '../widgets/game_board.dart';
import '../widgets/hand_over_dialog.dart';
import '../widgets/hand_reveal.dart';
import '../widgets/leave_game_dialog.dart';
import '../widgets/opponent_seat.dart';
import '../widgets/player_rack.dart';
import '../widgets/player_stats_dialog.dart';
import '../widgets/matchmaking_team_board.dart';
import '../widgets/score_fly.dart';
import '../widgets/score_header.dart';
import '../widgets/sprite_domino_tile.dart';
import '../services/account_service.dart';
import '../services/ad_service.dart';
import '../services/player_profile.dart';
import 'game_screen.dart' show FeltTable;

/// Joins the LAN matchmaker, then shows the authoritative server game.
class MatchmakingScreen extends StatefulWidget {
  /// When true (default) the screen connects and queues immediately, hiding
  /// the account/server setup so the player only sees "finding a match".
  final bool autoJoin;

  const MatchmakingScreen({super.key, this.autoJoin = true});

  @override
  State<MatchmakingScreen> createState() => _MatchmakingScreenState();
}

class _MatchmakingScreenState extends State<MatchmakingScreen>
    with SingleTickerProviderStateMixin {
  final _nameController = TextEditingController(text: 'Player');
  final _serverController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  // ignore: unused_field
  int? _userId; // kept for future server-profile sync
  String? _authToken;
  String? _authMessage;
  List<Map<String, dynamic>> _leaderboardEntries = [];
  int _coins = 0;
  int _gems = 0;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Map<String, dynamic>? _state;
  int _seat = -1;
  DominoTile? _stagedTile;
  List<bool> _stagedSeats = List<bool>.filled(4, false);
  int _waiting = 1;
  int _secondsRemaining = 20;
  String _phase = 'ready';

  /// Players currently in the matchmaking queue, in join order (so index =
  /// seat once the room starts). Sent by the server with 'queued'.
  List<Map<String, dynamic>> _queuePlayers = [];
  String? _error;

  /// True while the socket is down and the screen keeps retrying. The board
  /// or lobby stays visible underneath the banner.
  bool _reconnecting = false;
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;
  bool _awaitingPong = false;
  int _missedPongs = 0;

  static const int _maxReconnectAttempts = 8;
  DominoTile? _selected;
  DominoTile? _dragTile;
  final GlobalKey _boardKey = GlobalKey();
  final GlobalKey _tableKey = GlobalKey();
  final GlobalKey _rackKey = GlobalKey();
  final GlobalKey _team1Key = GlobalKey();
  final GlobalKey _team2Key = GlobalKey();
  ScoreFlyRun? _scoreFlyRun;
  BrickThrowRun? _brickRun;
  EmoteBurstRun? _emoteBurst;
  final GlobalKey _rackAvatarKey = GlobalKey();
  final GlobalKey _topAvatarKey = GlobalKey();
  HandRevealRun? _revealRun;
  bool _revealing = false;
  double _topRun = 3;
  double _bottomRun = 3;
  double? _scaleCeiling;
  bool _resultRecorded = false;
  bool _resultDialogShown = false;
  List<DominoTile>? _localHand;
  Rect? _selectedFromRect;
  bool _animating = false;
  late final AnimationController _flyController;
  OverlayEntry? _flyEntry;
  final ValueNotifier<double> _turnProgress = ValueNotifier<double>(1);
  Timer? _turnTicker;
  Timer? _passTimer;
  Timer? _openingTimer;
  bool _openingPending = false;
  int _timerTurn = -1;

  /// Credits the finished online match to the local profile once.
  @override
  void initState() {
    super.initState();
    _flyController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _nameController.text = PlayerProfile.instance.name;
    _usernameController.text = PlayerProfile.instance.name.toLowerCase();
    final baseHost = Uri.base.host;
    _serverController.text = baseHost.isEmpty
        ? 'domino.sahla4eco.com'
        : baseHost;
    if (widget.autoJoin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _joinQueue();
      });
    }
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    _reconnectTimer?.cancel();
    _turnTicker?.cancel();
    _passTimer?.cancel();
    _openingTimer?.cancel();
    _flyEntry?.remove();
    _flyEntry = null;
    _revealRun?.dispose();
    _revealRun = null;
    _scoreFlyRun?.dispose();
    _scoreFlyRun = null;
    _brickRun?.dispose();
    _brickRun = null;
    _emoteBurst?.dispose();
    _emoteBurst = null;
    _flyController.dispose();
    _turnProgress.dispose();
    _nameController.dispose();
    _serverController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _subscription?.cancel();
    final channel = _channel;
    if (channel != null) {
      try {
        // Leaving a game keeps it running; only lobby exits are cancelled.
        if (_state == null) {
          channel.sink.add(jsonEncode({'type': 'cancel'}));
        }
        unawaited(channel.sink.close());
      } catch (_) {
        // The connection may already have closed.
      }
    }
    super.dispose();
  }

  Future<void> _joinQueue() async {
    if (_phase == 'connecting' || _phase == 'queue' || _phase == 'playing') {
      return;
    }
    // Reuse the authenticated connection when register/login already opened
    // one, otherwise the server sees a fresh anonymous socket.
    final channel = _channel ?? WebSocketChannel.connect(_serverUri());
    final isNew = _channel == null;
    _channel = channel;
    setState(() {
      _phase = 'connecting';
      _error = null;
      _secondsRemaining = 20;
    });

    if (isNew) _attach(channel);

    try {
      await channel.ready;
      channel.sink.add(
        jsonEncode({
          'type': 'join',
          'clientId': AccountService.clientId,
          'name': _nameController.text.trim().isEmpty
              ? PlayerProfile.instance.name
              : _nameController.text.trim(),
          'avatar': PlayerProfile.instance.avatarIndex,
          'frame': PlayerProfile.instance.frameAsset,
          if ((_authToken ?? AccountService.instance.token) != null)
            'token': _authToken ?? AccountService.instance.token,
        }),
      );
      _startHeartbeat();
    } catch (error) {
      _connectionFailed(error);
    }
  }

  void _onServerMessage(dynamic raw) {
    if (!mounted) return;
    try {
      final message = jsonDecode(raw as String) as Map<String, dynamic>;
      if (_reconnecting &&
          const {
            'start',
            'state',
            'gameover',
            'queued',
          }.contains(message['type'])) {
        setState(() {
          _reconnecting = false;
          _reconnectAttempts = 0;
        });
      }
      switch (message['type']) {
        case 'pong':
          _awaitingPong = false;
          _missedPongs = 0;
          break;
        case 'queued':
          setState(() {
            _phase = 'queue';
            _waiting = (message['waiting'] as num?)?.toInt() ?? _waiting;
            _secondsRemaining =
                (message['secondsRemaining'] as num?)?.toInt() ??
                _secondsRemaining;
            final players = message['players'];
            _queuePlayers = players is List
                ? players
                      .whereType<Map>()
                      .map((p) => Map<String, dynamic>.from(p))
                      .toList()
                : const [];
          });
          break;
        case 'player_stats':
          _showStatsFromServer(message);
          break;
        case 'start':
          setState(() {
            _phase = 'playing';
            _seat = (message['seat'] as num?)?.toInt() ?? _seat;
            _stagedTile = null;
            _stagedSeats = List<bool>.filled(4, false);
            _queuePlayers = const [];
            _resultRecorded = false;
            _resultDialogShown = false;
            _localHand = null;
            _timerTurn = -1;
            _selectedFromRect = null;
            _animating = false;
          });
          _flyEntry?.remove();
          _flyEntry = null;
          _turnProgress.value = 1;
          break;
        case 'staged':
          final staged = message['stagedSeats'];
          if (staged is List) {
            setState(() {
              _stagedSeats = List<bool>.generate(
                4,
                (i) => i < staged.length && staged[i] == true,
              );
              if (_seat >= 0 && !_stagedSeats[_seat]) _stagedTile = null;
            });
          }
          break;
        case 'state':
        case 'gameover':
          final prevScores = _state?['scores'];
          final incomingBoard = message['board'];
          String? newlyPlaced;
          if (incomingBoard is List &&
              incomingBoard.length > _board.length &&
              incomingBoard.isNotEmpty) {
            final last = incomingBoard.last;
            if (last is Map) {
              newlyPlaced = '${last['a']}-${last['b']}';
            }
          }
          setState(() {
            _phase = 'playing';
            _state = message;
            final staged = message['stagedSeats'];
            _stagedSeats = staged is List
                ? List<bool>.generate(
                    4,
                    (i) => i < staged.length && staged[i] == true,
                  )
                : List<bool>.filled(4, false);
            if (message['status'] != 'playing' ||
                (_seat >= 0 && !_stagedSeats[_seat])) {
              _stagedTile = null;
            }
            _seat = (message['you'] as num?)?.toInt() ?? _seat;
            _selected = null;
            _selectedFromRect = null;
            final incomingTiles = (message['board'] as List?)?.length ?? 0;
            if (incomingTiles <= 1) {
              _topRun = 3;
              _bottomRun = 3;
              _scaleCeiling = null;
            }
          });
          // Server is authoritative for level/XP. Every state message carries
          // this client's current pair, so the profile stays in sync.
          final myLevel = (message['level'] as num?)?.toInt();
          if (myLevel != null) {
            PlayerProfile.instance.setLevel(
              myLevel,
              (message['xp'] as num?)?.toInt(),
            );
          }
          _syncHandOrder();
          _startTurnTimer(
            (message['turn'] as num?)?.toInt() ?? -1,
            message['status']?.toString() ?? 'playing',
          );
          _syncAutoPass();
          _maybeAutoOpening();
          _maybeGrowVerticalRuns();

          // Points fly from the losing seats to the winner's counter.
          final nowScores = message['scores'];
          final ended =
              message['status']?.toString() == 'handover' ||
              message['type'] == 'gameover';
          if (ended &&
              prevScores is List &&
              nowScores is List &&
              prevScores.length >= 2 &&
              nowScores.length >= 2) {
            final d0 =
                (nowScores[0] as num).toInt() - (prevScores[0] as num).toInt();
            final d1 =
                (nowScores[1] as num).toInt() - (prevScores[1] as num).toInt();
            if (d0 > 0 || d1 > 0) {
              final winner = d0 >= d1 ? 0 : 1;
              _playScoreFly(winner, d0 >= d1 ? d0 : d1);
            }
          }
          if (message['status']?.toString() == 'handover') {
            final hands = _parseHands(message['allHands']);
            if (hands != null) _playRevealHands(hands);
          }
          if (message['type'] == 'gameover') {
            final hands = _parseHands(message['allHands']);
            if (hands != null) {
              _playRevealHands(
                hands,
                onDone: () {
                  _recordOnlineResult(message);
                  _showResultDialog(message);
                },
              );
            } else {
              _recordOnlineResult(message);
              _showResultDialog(message);
            }
          }
          break;
        case 'emote':
          final emoteSeat = (message['seat'] as num?)?.toInt();
          final emote = message['emote']?.toString();
          if (emoteSeat != null && emote != null && emoteSeat != _seat) {
            _playRemoteEmote(emote, emoteSeat);
          }
          break;
        case 'auth':
          if (message['ok'] == true) {
            setState(() {
              _userId = (message['userId'] as num?)?.toInt();
              _authToken = message['token']?.toString();
              _authMessage = '${tr('Logged in as')} ${message['username']}';
              if (_nameController.text.trim().isEmpty) {
                _nameController.text =
                    message['username']?.toString() ?? 'Player';
              }
              _send({'type': 'wallet'});
            });
          } else {
            _connectionFailed(
              message['message']?.toString() ?? tr('Auth failed.'),
            );
          }
          break;
        case 'leaderboard':
          setState(() {
            _leaderboardEntries = (message['entries'] as List? ?? [])
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
          });
          _showLeaderboardDialog();
          break;
        case 'wallet':
          setState(() {
            _coins = (message['coins'] as num?)?.toInt() ?? _coins;
            _gems = (message['gems'] as num?)?.toInt() ?? _gems;
          });
          break;
        case 'error':
          _connectionFailed(
            message['message']?.toString() ?? tr('Server error.'),
          );
          break;
      }
    } catch (error) {
      _connectionFailed('${tr('Could not read the server response:')} $error');
    }
  }

  /// Keeps a stable local order for the hand so the player can reorder and
  /// sort it without fighting every server state update.
  void _syncHandOrder() {
    final server = _hand;
    final previous = _localHand ?? const <DominoTile>[];
    final kept = [
      for (final t in previous)
        if (server.contains(t)) t,
    ];
    final added = [
      for (final t in server)
        if (!kept.contains(t)) t,
    ];
    _localHand = [...kept, ...added];
  }

  void _sortHand() {
    if (_animating) return;
    setState(() {
      final hand = [...(_localHand ?? _hand)];
      hand.sort((a, b) {
        if (a.isDouble != b.isDouble) return a.isDouble ? -1 : 1;
        final byPips = (b.top + b.bottom).compareTo(a.top + a.bottom);
        return byPips != 0 ? byPips : a.top.compareTo(b.top);
      });
      _localHand = hand;
    });
  }

  void _reorderHand(int oldIndex, int newIndex) {
    if (_animating) return;
    setState(() {
      final hand = [...(_localHand ?? _hand)];
      if (oldIndex < 0 || oldIndex >= hand.length) return;
      final tile = hand.removeAt(oldIndex);
      hand.insert(newIndex.clamp(0, hand.length), tile);
      _localHand = hand;
    });
  }

  /// A fresh 20s visual timer for the active seat.
  void _startTurnTimer(int turn, String status) {
    if (status != 'playing') {
      _turnTicker?.cancel();
      _turnProgress.value = 0;
      return;
    }
    if (turn == _timerTurn) return;
    _timerTurn = turn;
    _turnTicker?.cancel();
    _turnProgress.value = 1;
    var elapsed = 0.0;
    _turnTicker = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      elapsed += 0.1;
      final value = (1 - elapsed / 20).clamp(0.0, 1.0);
      _turnProgress.value = value;
      if (value > 0) return;
      timer.cancel();
      // Time is up on your turn: auto-play a legal tile, otherwise pass.
      if (!mounted || _animating || !_myTurn) return;
      final playable = _playable;
      if (playable.isEmpty) {
        _send({'type': 'pass'});
      } else {
        final tile = playable.first;
        final fitsLeft = _left >= 0 && tile.matches(_left);
        _play(tile, fitsLeft ? 'left' : 'right');
      }
    });
  }

  /// Passing is automatic when the player has no legal tile.
  void _syncAutoPass() {
    _passTimer?.cancel();
    if (!_myTurn || _playable.isNotEmpty) return;
    _passTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted || !_myTurn || _playable.isNotEmpty) return;
      _send({'type': 'pass'});
    });
  }

  /// The first hand and the hand after a draw always open with the 6-6. When
  /// this client owns it, play it automatically so nobody has to hunt for it.
  void _maybeAutoOpening() {
    if (!_myTurn || !_board.isEmpty || _freeOpening) {
      _openingPending = false;
      _openingTimer?.cancel();
      return;
    }
    if (_openingPending) return;
    final tile = _highestDouble();
    if (tile == null) return;
    _openingPending = true;
    _openingTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted || !_myTurn || !_board.isEmpty || _freeOpening) {
        _openingPending = false;
        return;
      }
      _openingPending = false;
      _play(tile, 'right');
    });
  }

  /// Rewarded-ad gate for starting another online match.
  Future<void> _rematch() async {
    if (!kIsWeb) {
      final ok = await adService.showRewardedAd(rewardType: 'rematch');
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Watch the full ad to play again.'))),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    // Leave the finished room, reset the table and rejoin the queue.
    _send({'type': 'quit'});
    setState(() {
      _state = null;
      _phase = 'ready';
      _resultRecorded = false;
      _resultDialogShown = false;
      _selected = null;
      _selectedFromRect = null;
      _localHand = null;
      _animating = false;
      _revealing = false;
      _stagedTile = null;
      _stagedSeats = List<bool>.filled(4, false);
      _scaleCeiling = null;
      _queuePlayers = const [];
      _secondsRemaining = 20;
      _error = null;
    });
    _joinQueue();
  }

  void _showResultDialog(Map<String, dynamic> message) {
    if (_resultDialogShown) return;
    final scores = message['scores'] as List?;
    if (scores == null || scores.length < 2) return;
    _resultDialogShown = true;
    final s0 = (scores[0] as num).toInt();
    final s1 = (scores[1] as num).toInt();
    final winner = s0 >= 100 ? 0 : (s1 >= 100 ? 1 : -1);
    if (winner < 0) return;
    final myTeam = _seat < 0 ? 0 : _seat % 2;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => HandOverDialog(
        isWin: myTeam == winner,
        isGameOver: true,
        winningTeam: winner,
        points: winner == 0 ? s0 : s1,
        team1Score: s0,
        team2Score: s1,
        targetScore: 100,
        onPrimary: () {
          Navigator.pop(ctx);
          _rematch();
        },
        onMenu: () {
          Navigator.pop(ctx);
          _leave();
        },
      ),
    );
  }

  void _recordOnlineResult(Map<String, dynamic> message) {
    if (_resultRecorded) return;
    final scores = message['scores'] as List?;
    if (scores == null || scores.length < 2) return;
    _resultRecorded = true;
    final account = AccountService.instance;
    if (account.userId == null) {
      // Guest: the server has no account to credit, so keep the result
      // locally. It is merged into the account on the next login/register.
      final team = _seat < 0 ? 0 : _seat % 2;
      final myScore = (scores[team] as num?)?.toInt() ?? 0;
      final otherScore = (scores[1 - team] as num?)?.toInt() ?? 0;
      PlayerProfile.instance.recordMatch(
        win: myScore > otherScore,
        matchPoints: myScore,
        guest: true,
      );
      return;
    }
    // The server already awarded XP, coins and stats for this match. Pull the
    // authoritative profile instead of adding points locally (which would
    // double-count and then get overwritten on the next sync).
    account.requestProfile();
  }

  /// Screen centres of the tiles already on the board, used by the reveal.
  List<
    ({
      DominoTile tile,
      Offset center,
      double scale,
      bool horizontal,
      bool flipped,
    })
  >
  _boardTileSpecs() {
    final box = _boardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return const [];
    final size = box.size;
    final board = _board;
    if (board.isEmpty) return const [];
    final layout = computeLayout(
      board,
      maxWidth: size.width,
      maxHeight: size.height,
      smart: true,
      topRun: _topRun,
      bottomRun: _bottomRun,
      rotated: size.width > size.height,
      maxScale: _scaleCeiling,
    );
    final origin = box.localToGlobal(Offset.zero);
    return [
      for (final p in layout.positions)
        (
          tile: p.tile,
          center: origin + boardOrigin(size, layout.bounds) + p.offset,
          scale: layout.scale * 0.90,
          horizontal: p.horizontal,
          flipped: p.isFlipped,
        ),
    ];
  }

  /// Same vertical-run growth as practice, so both boards lay out the same.
  void _noteScale(double scale) {
    if (!mounted) return;
    final ceiling = _scaleCeiling;
    if (ceiling == null || scale < ceiling - 0.0005) {
      setState(() => _scaleCeiling = scale);
    }
  }

  void _maybeGrowVerticalRuns() {
    if (_topRun == 4 && _bottomRun == 4) return;
    final box = _boardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final board = _board;
    if (board.isEmpty) return;
    final next = growVerticalRuns(
      board: board,
      size: box.size,
      top: _topRun,
      bottom: _bottomRun,
      rotated: box.size.width > box.size.height,
    );
    if (next.top != _topRun || next.bottom != _bottomRun) {
      setState(() {
        _topRun = next.top;
        _bottomRun = next.bottom;
      });
    }
  }

  List<List<DominoTile>>? _parseHands(dynamic raw) {
    if (raw is! List || raw.length != 4) return null;
    final hands = <List<DominoTile>>[];
    for (final hand in raw) {
      if (hand is! List) return null;
      hands.add([
        for (final item in hand)
          if (item is List && item.length == 2)
            DominoTile((item[0] as num).toInt(), (item[1] as num).toInt()),
      ]);
    }
    return hands;
  }

  Rect? _rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Chips fly from the losing team's seats to the winner's score counter.
  void _playScoreFly(int winningTeam, int points) {
    final table = _rectOf(_tableKey);
    if (table == null) return;
    final rack = _rectOf(_rackKey);
    final losing = 1 - winningTeam;
    final mySeat = _seat < 0 ? 0 : _seat;
    final from = <Offset>[];
    for (var s = 0; s < 4; s++) {
      if (s % 2 != losing) continue;
      final side = ((s - mySeat) % 4 + 4) % 4;
      from.add(switch (side) {
        0 => rack?.center ?? Offset(table.center.dx, table.bottom - 14),
        2 => Offset(table.center.dx, table.top + 34),
        1 => Offset(table.left + 30, table.center.dy),
        _ => Offset(table.right - 30, table.center.dy),
      });
    }

    final key = winningTeam == 0 ? _team1Key : _team2Key;
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    final to = box != null && box.hasSize
        ? box.localToGlobal(box.size.center(Offset.zero))
        : const Offset(0, 48);

    _scoreFlyRun?.dispose();
    _scoreFlyRun = ScoreFly.play(
      context: context,
      vsync: this,
      from: from,
      to: to,
      points: points,
    );
  }

  /// Plays the shared end-of-hand reveal. Seats are mapped to the local view:
  /// you at the bottom, then left, top, right.
  void _playRevealHands(List<List<DominoTile>> hands, {VoidCallback? onDone}) {
    if (_revealRun != null) {
      onDone?.call();
      return;
    }
    final table = _rectOf(_tableKey);
    if (table == null) {
      onDone?.call();
      return;
    }
    final seat = _seat < 0 ? 0 : _seat;
    setState(() => _revealing = true);
    _revealRun = HandReveal.play(
      context: context,
      vsync: this,
      table: table,
      rack: _rectOf(_rackKey),
      hands: hands,
      boardTiles: _boardTileSpecs(),
      sideOfHand: (s) => ((s - seat) % 4 + 4) % 4,
    );
    if (_revealRun == null) {
      setState(() => _revealing = false);
      onDone?.call();
      return;
    }
    _revealRun!.done.whenComplete(() {
      _revealRun = null;
      if (!mounted) return;
      setState(() => _revealing = false);
      onDone?.call();
    });
  }

  void _connectionFailed(Object error) {
    if (!mounted) return;
    setState(() {
      _phase = 'error';
      _error = '$error';
    });
  }

  /// WebSocket address for the current server setting (localhost, LAN or
  /// the public HTTPS host).
  Uri _serverUri() {
    final rawHost = _serverController.text.trim().isEmpty
        ? (Uri.base.host.isEmpty ? '127.0.0.1' : Uri.base.host)
        : _serverController.text.trim();
    final isLocal =
        rawHost == '127.0.0.1' ||
        rawHost == 'localhost' ||
        rawHost == '0.0.0.0';
    final base = Uri.base;
    final lanHttp = base.scheme == 'http' && base.port != 443;
    final scheme = base.scheme == 'https'
        ? 'wss'
        : (isLocal || lanHttp)
        ? 'ws'
        : 'wss';
    final port = isLocal
        ? 8080
        : lanHttp
        ? (base.port == 80 ? 8080 : base.port)
        : null;
    return Uri(scheme: scheme, host: rawHost, port: port);
  }

  void _attach(WebSocketChannel channel) {
    _channel = channel;
    _subscription = channel.stream.listen(
      _onServerMessage,
      onError: (Object error) => _handleDisconnect(channel, error),
      onDone: () =>
          _handleDisconnect(channel, tr('The game server disconnected.')),
    );
  }

  /// A 4s app-level ping detects a dead Wi-Fi/4G link even when the OS has
  /// not closed the socket yet. Two missing replies (~10s) = disconnected.
  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _awaitingPong = false;
    _missedPongs = 0;
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      final channel = _channel;
      if (channel == null) return;
      if (_awaitingPong) {
        _missedPongs++;
        if (_missedPongs >= 2) {
          _handleDisconnect(channel, tr('The connection timed out.'));
          return;
        }
      }
      _awaitingPong = true;
      _send({'type': 'ping'});
    });
  }

  void _handleDisconnect(WebSocketChannel source, Object error) {
    if (!mounted || _channel != source) return;
    final wasReconnecting = _reconnecting;
    final keepGame = _phase == 'playing' || _phase == 'queue';
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _awaitingPong = false;
    _missedPongs = 0;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final sub = _subscription;
    _subscription = null;
    _channel = null;
    unawaited(sub?.cancel());
    try {
      source.sink.close();
    } catch (_) {
      // The socket may already be closed.
    }
    if (!keepGame) {
      _reconnecting = false;
      _connectionFailed(error);
      return;
    }
    setState(() {
      _reconnecting = true;
      if (!wasReconnecting) _reconnectAttempts = 0;
    });
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (!mounted || !_reconnecting) return;
    if (_reconnectAttempts >= _maxReconnectAttempts) return;
    const delays = [2, 3, 4, 5, 6, 8, 10, 12];
    final delay = Duration(
      seconds: delays[_reconnectAttempts.clamp(0, delays.length - 1)],
    );
    _reconnectTimer = Timer(delay, () {
      if (!mounted || !_reconnecting) return;
      _reconnectAttempts++;
      setState(() {});
      unawaited(_reconnectNow());
    });
  }

  /// Rejoins with the same clientId, so the server resumes the same seat
  /// (or puts the player back in the queue if the room is gone).
  Future<void> _reconnectNow() async {
    if (!mounted || !_reconnecting) return;
    final channel = WebSocketChannel.connect(_serverUri());
    _attach(channel);
    try {
      await channel.ready;
    } catch (error) {
      _handleDisconnect(channel, error);
      return;
    }
    if (!mounted || _channel != channel) return;
    _send({
      'type': 'join',
      'clientId': AccountService.clientId,
      'name': _nameController.text.trim().isEmpty
          ? PlayerProfile.instance.name
          : _nameController.text.trim(),
      'avatar': PlayerProfile.instance.avatarIndex,
      'frame': PlayerProfile.instance.frameAsset,
      if ((_authToken ?? AccountService.instance.token) != null)
        'token': _authToken ?? AccountService.instance.token,
    });
    _startHeartbeat();
  }

  Widget _connectionBanner() {
    final exhausted = _reconnectAttempts >= _maxReconnectAttempts;
    return Container(
      width: double.infinity,
      color: exhausted ? const Color(0xFF7F1D1D) : const Color(0xFF8A5A00),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          if (exhausted)
            const Icon(Icons.wifi_off, size: 18, color: Colors.white)
          else
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(Colors.white),
              ),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              exhausted ? tr('Connection lost.') : tr('Reconnecting...'),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
          if (exhausted)
            TextButton(
              onPressed: () {
                setState(() => _reconnectAttempts = 0);
                _scheduleReconnect();
              },
              child: Text(tr('RETRY')),
            ),
          TextButton(onPressed: _leave, child: Text(tr('LEAVE'))),
        ],
      ),
    );
  }

  Future<void> _ensureConnected() async {
    if (_channel != null) return;
    final channel = WebSocketChannel.connect(_serverUri());
    _attach(channel);
    await channel.ready;
    _startHeartbeat();
  }

  void _sendAuth(String type) {
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _authMessage = tr('Enter username and password.'));
      return;
    }
    _ensureConnected()
        .then((_) {
          _send({'type': type, 'username': username, 'password': password});
        })
        .catchError((error) {
          _connectionFailed(error);
        });
  }

  void _showLeaderboardDialog() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Leaderboard')),
        content: SizedBox(
          width: 320,
          height: 300,
          child: ListView.builder(
            itemCount: _leaderboardEntries.length,
            itemBuilder: (context, index) {
              final e = _leaderboardEntries[index];
              return ListTile(
                leading: Text('${index + 1}'),
                title: Text(e['username']?.toString() ?? ''),
                subtitle: Text(
                  '${tr('W')} ${e['wins']}  ${tr('L')} ${e['losses']}  ${tr('Score')} ${e['totalScore']}',
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Close')),
          ),
        ],
      ),
    );
  }

  Offset? _centreOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(box.size.center(Offset.zero));
  }

  Offset _sidePoint(int side, Rect table, Rect? rack) {
    switch (side) {
      case 0:
        return rack?.center ?? Offset(table.center.dx, table.bottom - 14);
      case 2:
        return Offset(table.center.dx, table.top + 44);
      case 1:
        return Offset(table.left + 28, table.center.dy);
      default:
        return Offset(table.right - 28, table.center.dy);
    }
  }

  void _playRemoteEmote(String emote, int seat) {
    final table = _rectOf(_tableKey);
    if (table == null) return;
    final rack = _rectOf(_rackKey);
    final my = _seat < 0 ? 0 : _seat;
    final side = ((seat - my) % 4 + 4) % 4;
    final from = _sidePoint(side, table, rack);
    final to = _sidePoint((side + 2) % 4, table, rack);
    if (emote == 'brick') {
      _brickRun?.dispose();
      _brickRun = BrickThrow.play(
        context: context,
        vsync: this,
        from: from,
        to: to,
      );
    } else {
      _playBurst(tr(emote == 'laugh' ? 'HA HA HA' : 'GG WP'), from);
    }
  }

  Future<void> _openEmotes() async {
    final origin = _centreOf(_rackAvatarKey) ?? _rectOf(_rackKey)?.center;
    if (origin == null) return;
    final choice = await showEmoteWheel(context, origin: origin);
    if (!mounted || choice == null) return;
    if (choice == 'brick') {
      _throwBrick();
    } else {
      final text = tr(choice == 'laugh' ? 'HA HA HA' : 'GG WP');
      _playBurst(text, origin);
      _send({'type': 'emote', 'emote': choice});
    }
  }

  void _playBurst(String text, Offset at) {
    _emoteBurst?.dispose();
    _emoteBurst = EmoteBurst.play(
      context: context,
      vsync: this,
      at: at,
      text: text,
    );
  }

  void _throwBrick() {
    final rack = _rectOf(_rackKey);
    final table = _rectOf(_tableKey);
    if (rack == null || table == null) return;
    final from =
        _centreOf(_rackAvatarKey) ?? Offset(rack.left + 28, rack.top + 26);
    final to =
        _centreOf(_topAvatarKey) ?? Offset(table.center.dx, table.top + 60);
    _brickRun?.dispose();
    _brickRun = BrickThrow.play(
      context: context,
      vsync: this,
      from: from,
      to: to,
    );
    _send({'type': 'emote', 'emote': 'brick'});
  }

  Future<void> _confirmLeave() async {
    if (_state == null) {
      _leave();
      return;
    }
    final action = await showLeaveGameDialog(context, online: true);
    if (!mounted || action == null || action == 'stay') return;
    if (action == 'quit') {
      _send({'type': 'quit'});
      setState(() => _state = null);
    }
    _leave();
  }

  void _leave() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnecting = false;
    _reconnectAttempts = 0;
    Navigator.of(context).pop();
  }

  void _send(Map<String, Object?> message) {
    final channel = _channel;
    if (channel == null) return;
    try {
      channel.sink.add(jsonEncode(message));
    } catch (error) {
      _handleDisconnect(channel, error);
    }
  }

  List<DominoTile> get _hand {
    final raw = _state?['hand'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is List && item.length == 2)
          DominoTile((item[0] as num).toInt(), (item[1] as num).toInt()),
    ];
  }

  List<PlacedTile> get _board {
    final raw = _state?['board'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map)
          PlacedTile(
            DominoTile((item['a'] as num).toInt(), (item['b'] as num).toInt()),
            item['side']?.toString() ?? 'right',
            (item['conn'] as num?)?.toInt() ?? 0,
          ),
    ];
  }

  int get _left => (_state?['left'] as num?)?.toInt() ?? -1;
  int get _right => (_state?['right'] as num?)?.toInt() ?? -1;
  int get _turn => (_state?['turn'] as num?)?.toInt() ?? -1;
  bool get _myTurn => _state?['status'] == 'playing' && _turn == _seat;

  /// True when the opener won the previous hand and may lead with any tile.
  /// False on the first hand and after a draw, when the 6-6 must open.
  bool get _freeOpening => _state?['freeOpening'] == true;

  DominoTile? _highestDouble() {
    DominoTile? best;
    for (final tile in _hand) {
      if (!tile.isDouble) continue;
      if (best == null || tile.top > best.top) best = tile;
    }
    return best;
  }

  Set<DominoTile> get _playable {
    if (!_myTurn) return const {};
    if (_board.isEmpty) {
      if (_freeOpening) return _hand.toSet();
      // Forced opening: only the highest double (the 6-6) is legal.
      final forced = _highestDouble();
      return forced == null ? _hand.toSet() : {forced};
    }
    return _hand
        .where((tile) => tile.matches(_left) || tile.matches(_right))
        .toSet();
  }

  void _onTileTap(DominoTile tile, Rect? fromRect) {
    if (_animating || _state?['status'] != 'playing') return;
    if (!_myTurn) {
      final next = _stagedTile == tile ? null : tile;
      setState(() => _stagedTile = next);
      _send({'type': 'stage', 'ready': next != null});
      return;
    }
    if (!_playable.contains(tile)) return;
    if (_board.isEmpty) {
      _play(tile, 'right', fromRect: fromRect);
      return;
    }
    setState(() {
      _selected = _selected == tile ? null : tile;
      _selectedFromRect = _selected == null ? null : fromRect;
    });
  }

  bool _fitsEnd(DominoTile tile, String side) =>
      tile.matches(side == 'left' ? _left : _right);

  /// Where [tile] lands after playing it on [side]. Board-local by default,
  /// global (screen) coordinates when [local] is false.
  ({Rect rect, bool horizontal, bool flipped})? _placementFor(
    DominoTile tile,
    String side, {
    required bool local,
  }) {
    final ctx = _boardKey.currentContext;
    final box = ctx?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final size = box.size;
    final origin = local ? Offset.zero : box.localToGlobal(Offset.zero);
    final connected = side == 'left' ? _left : _right;
    final layout = computeLayout(
      [..._board, PlacedTile(tile, side, connected)],
      maxWidth: size.width,
      maxHeight: size.height,
      rotated: size.width > size.height,
      maxScale: _scaleCeiling,
    );
    final placement = layout.positions.firstWhere((p) => p.tile == tile);
    final bounds = layout.bounds;
    final scale = layout.scale;
    final w = (placement.horizontal ? 130.0 : 60.0) * scale;
    final h = (placement.horizontal ? 60.0 : 130.0) * scale;
    final anchor = boardOrigin(size, bounds);
    return (
      rect: Rect.fromLTWH(
        origin.dx + anchor.dx + placement.offset.dx - w / 2,
        origin.dy + anchor.dy + placement.offset.dy - h / 2,
        w,
        h,
      ),
      horizontal: placement.horizontal,
      flipped: placement.isFlipped,
    );
  }

  Rect? _targetRect(DominoTile tile, String side) =>
      _previewRectFor(tile, side);

  /// Where the tile goes, drawn against the board as it is right now (the
  /// board re-centres when the tile is placed, so the raw placement slot
  /// would overlap the tile it attaches to).
  Rect? _previewRectFor(DominoTile tile, String side) {
    final box = _boardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final size = box.size;

    final connected = side == 'left' ? _left : _right;
    final sim = [..._board, PlacedTile(tile, side, connected)];

    final cur = computeLayout(
      _board,
      maxWidth: size.width,
      maxHeight: size.height,
      smart: true,
      topRun: _topRun,
      bottomRun: _bottomRun,
      rotated: size.width > size.height,
      maxScale: _scaleCeiling,
    );
    final next = computeLayout(
      sim,
      maxWidth: size.width,
      maxHeight: size.height,
      smart: true,
      topRun: _topRun,
      bottomRun: _bottomRun,
      rotated: size.width > size.height,
      maxScale: _scaleCeiling,
    );

    // The tile the new one attaches to: the last tile on that side, or the
    // centre tile when the side is still empty.
    var end = _board.first;
    for (final p in _board) {
      if (p.side == side) end = p;
    }

    TilePlacement? curEnd;
    for (final p in cur.positions) {
      if (p.tile.top == end.tile.top && p.tile.bottom == end.tile.bottom) {
        curEnd = p;
        break;
      }
    }
    TilePlacement? nextEnd;
    TilePlacement? nextNew;
    for (final p in next.positions) {
      if (p.tile.top == end.tile.top && p.tile.bottom == end.tile.bottom) {
        nextEnd = p;
      }
      if (p.tile.top == tile.top && p.tile.bottom == tile.bottom) {
        nextNew = p;
      }
    }
    if (curEnd == null || nextEnd == null || nextNew == null) {
      return _placementFor(tile, side, local: true)?.rect;
    }

    final ratio = cur.scale / next.scale;
    final delta = (nextNew.offset - nextEnd.offset) * ratio;
    final center = curEnd.offset + delta;

    final anchor = boardOrigin(size, cur.bounds);
    final localCenter = Offset(anchor.dx + center.dx, anchor.dy + center.dy);

    final horizontal = nextNew.horizontal;
    final w = (horizontal ? 130.0 : 60.0) * cur.scale;
    final h = (horizontal ? 60.0 : 130.0) * cur.scale;
    return Rect.fromCenter(center: localCenter, width: w, height: h);
  }

  void _flyTile(
    DominoTile tile,
    Rect from,
    ({Rect rect, bool horizontal, bool flipped}) target,
    VoidCallback onDone,
  ) {
    final overlay = Overlay.of(context);
    final horizontal = target.horizontal;
    final flipped = target.flipped;
    final to = target.rect;
    final fromScale = (from.height / 130).clamp(0.2, 1.0).toDouble();
    final toScale = ((to.height / (horizontal ? 60 : 130)) * 0.98)
        .clamp(0.2, 1.0)
        .toDouble();
    final targetTurns = (horizontal ? 1 : 0) + (flipped ? 2 : 0);
    var targetAngle = targetTurns * math.pi / 2;
    if (targetAngle > math.pi) targetAngle -= math.pi * 2;
    var angleDelta = targetAngle;
    if (angleDelta > math.pi) angleDelta -= math.pi * 2;
    if (angleDelta < -math.pi) angleDelta += math.pi * 2;

    final hi = math.max(tile.top, tile.bottom);
    final lo = math.min(tile.top, tile.bottom);
    final face = 'assets/tiles/t1d$hi$lo.png';

    _flyEntry?.remove();
    _flyEntry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _flyController,
          builder: (context, _) {
            final t = Curves.easeInOutCubic.transform(_flyController.value);
            final center =
                Offset.lerp(from.center, to.center, t)! +
                Offset(0, -42 * math.sin(math.pi * t));
            final scale = fromScale + (toScale - fromScale) * t;
            final angle = angleDelta * t;
            final imageWidth = 60 * scale;
            final imageHeight = 130 * scale;
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  left: center.dx - imageWidth / 2,
                  top: center.dy - imageHeight / 2,
                  width: imageWidth,
                  height: imageHeight,
                  child: Transform.rotate(
                    angle: angle,
                    child: Image.asset(
                      face,
                      width: imageWidth,
                      height: imageHeight,
                      fit: BoxFit.fill,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    overlay.insert(_flyEntry!);
    _flyController.forward(from: 0).whenCompleteOrCancel(() {
      _flyEntry?.remove();
      _flyEntry = null;
      if (!mounted) return;
      onDone();
    });
  }

  List<Widget> _endTargets() {
    final tile = _dragTile ?? _selected;
    if (tile == null) return const [];
    if (!_myTurn || _animating) return const [];

    return [
      for (final side in const ['left', 'right'])
        if (_fitsEnd(tile, side))
          if (_targetRect(tile, side) case final rect?)
            _endTarget(tile, side, rect),
    ];
  }

  /// Converts a board-local rect to the table layer, where the targets live
  /// so the part hanging over the board edge stays clickable.
  Rect _tableRect(Rect rect) {
    final board = _boardKey.currentContext?.findRenderObject() as RenderBox?;
    final table = _tableKey.currentContext?.findRenderObject() as RenderBox?;
    if (board == null || table == null) return rect;
    final delta =
        board.localToGlobal(Offset.zero) - table.localToGlobal(Offset.zero);
    return rect.shift(delta);
  }

  Widget _endTarget(DominoTile tile, String side, Rect boardRect) {
    final rect = _tableRect(boardRect);
    const touch = 16.0; // bigger tap area, the marker itself stays in the slot
    final short = rect.shortestSide;
    final inset =
        short * 0.02; // proportional so it matches the tile at any zoom
    return Positioned.fromRect(
      rect: rect.inflate(touch),
      child: DragTarget<DominoTile>(
        onWillAcceptWithDetails: (details) => _fitsEnd(details.data, side),
        onAcceptWithDetails: (details) => _play(
          details.data,
          side,
          fromRect: Rect.fromLTWH(details.offset.dx, details.offset.dy, 40, 88),
        ),
        builder: (context, candidate, rejected) {
          final hover = candidate.isNotEmpty;
          return GestureDetector(
            onTap: () => _play(tile, side, fromRect: _selectedFromRect),
            child: Padding(
              padding: const EdgeInsets.all(touch),
              child: Padding(
                padding: EdgeInsets.all(inset),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  decoration: BoxDecoration(
                    color: hover
                        ? const Color(0xFFFFD700).withValues(alpha: 0.35)
                        : const Color(0xFF0A2518).withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(
                      (short * 0.18).clamp(3.0, 10.0),
                    ),
                    border: Border.all(
                      color: const Color(0xFFFFD700).withValues(alpha: 0.85),
                      width: (short * 0.04).clamp(1.2, 2.0),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(
                          0xFFFFD700,
                        ).withValues(alpha: hover ? 0.35 : 0.18),
                        blurRadius: (short * 0.14).clamp(2.0, 8.0),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Icon(
                      Icons.add_rounded,
                      color: const Color(0xFFFFD700),
                      size: (short * 0.42).clamp(7.0, 24.0),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _play(DominoTile tile, String side, {Rect? fromRect}) {
    if (_animating) return;
    final target = fromRect == null
        ? null
        : _placementFor(tile, side, local: false);
    if (fromRect == null || target == null) {
      _sendPlay(tile, side);
      return;
    }
    setState(() {
      _selected = null;
      _selectedFromRect = null;
      _animating = true;
      // Hide it from the hand while it is in the air.
      _localHand = [...(_localHand ?? _hand)]..remove(tile);
    });
    _flyTile(tile, fromRect, target, () {
      if (!mounted) return;
      setState(() => _animating = false);
      _sendPlay(tile, side);
    });
  }

  void _sendPlay(DominoTile tile, String side) {
    _send({
      'type': 'play',
      'tile': [tile.top, tile.bottom],
      'side': side,
    });
    setState(() {
      _selected = null;
      _stagedTile = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_state != null) return _buildGame();
    // Fade + rise the lobby card in once; later rebuilds (countdown, players
    // joining) do not replay it.
    return _LobbyEntrance(child: _buildMatchmaking());
  }

  /// Four 2v2 seats in join order (even = green, odd = red).
  List<MatchmakingSeatData> _lobbySeats() {
    final seats = <MatchmakingSeatData>[];
    for (var i = 0; i < 4; i++) {
      if (i < _queuePlayers.length) {
        final p = _queuePlayers[i];
        seats.add(
          MatchmakingSeatData(
            name: (p['name'] ?? 'Player').toString(),
            you: p['you'] == true,
            bot: p['bot'] == true,
            level: (p['level'] as num?)?.toInt() ?? -1,
            avatarIndex: (p['avatar'] as num?)?.toInt() ?? -1,
            frameAsset: (p['frame'] ?? '').toString(),
          ),
        );
      } else if (_queuePlayers.isEmpty && i == 0) {
        seats.add(MatchmakingSeatData(name: _lobbyName, you: true));
      } else {
        seats.add(const MatchmakingSeatData());
      }
    }
    return seats;
  }

  String get _lobbyName {
    final typed = _nameController.text.trim();
    if (typed.isNotEmpty) return typed;
    final saved = PlayerProfile.instance.name.trim();
    return saved.isEmpty ? tr('YOU') : saved;
  }

  Widget _buildMatchmaking() {
    final joining =
        _phase == 'connecting' || _phase == 'queue' || _phase == 'playing';
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              ArcadeColors.skyTop,
              ArcadeColors.skyMid,
              ArcadeColors.navy,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: ArcadePanel(
                  radius: 28,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const _LobbyHeader(),
                      if (_reconnecting) ...[
                        const SizedBox(height: 12),
                        _connectionBanner(),
                      ],
                      const SizedBox(height: 16),
                      MatchmakingTeamBoard(seats: _lobbySeats()),
                      const SizedBox(height: 12),
                      const _MatchmakingHint(),
                      const SizedBox(height: 18),
                      if (!widget.autoJoin && !joining) ...[
                        TextField(
                          controller: _nameController,
                          maxLength: 16,
                          decoration: InputDecoration(
                            labelText: tr('Player name'),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _serverController,
                          decoration: InputDecoration(
                            labelText: tr('Game server host'),
                            hintText: 'domino.sahla4eco.com',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _usernameController,
                          decoration: InputDecoration(
                            labelText: tr('Account username'),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _passwordController,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: tr('Account password'),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                        if (_authMessage != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _authMessage!,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _MiniButton(
                                'REGISTER',
                                () => _sendAuth('register'),
                                const [
                                  ArcadeColors.skyTop,
                                  ArcadeColors.skyMid,
                                ],
                                ArcadeColors.skyDeep,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _MiniButton(
                                'LOGIN',
                                () => _sendAuth('login'),
                                const [
                                  ArcadeColors.green,
                                  ArcadeColors.greenDeep,
                                ],
                                ArcadeColors.greenEdge,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _MiniButton(
                                'RANKS',
                                () {
                                  _ensureConnected()
                                      .then((_) {
                                        _send({'type': 'leaderboard'});
                                      })
                                      .catchError((error) {
                                        _connectionFailed(error);
                                      });
                                },
                                const [
                                  ArcadeColors.gold,
                                  ArcadeColors.goldDeep,
                                ],
                                ArcadeColors.goldEdge,
                                textColor: ArcadeColors.navy,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${tr('Coins:')} $_coins   ${tr('Gems:')} $_gems',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: ArcadeButton(
                            onTap: _joinQueue,
                            faceColors: const [
                              ArcadeColors.green,
                              ArcadeColors.greenDeep,
                            ],
                            edgeColor: ArcadeColors.greenEdge,
                            child: Center(
                              child: Text(
                                tr('JOIN MATCHMAKING'),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ] else ...[
                        _QueueStatus(
                          phase: _phase,
                          secondsRemaining: _secondsRemaining,
                          waiting: _waiting,
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: ArcadeButton(
                            onTap: _leave,
                            height: 44,
                            depth: 5,
                            radius: 14,
                            faceColors: const [
                              Colors.white,
                              ArcadeColors.frost,
                            ],
                            edgeColor: ArcadeColors.frostEdge,
                            child: Text(
                              tr('CANCEL'),
                              style: TextStyle(
                                color: ArcadeColors.navy,
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.4,
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 14),
                        Text(
                          tr(_error!),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ],
                      if (!widget.autoJoin)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: TextButton(
                            onPressed: _leave,
                            child: Text(tr('BACK')),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGame() {
    final scores = (_state?['scores'] as List?) ?? const [0, 0];
    final players = (_state?['players'] as List?) ?? const [];
    final counts = (_state?['counts'] as List?) ?? const [0, 0, 0, 0];
    final gameOver = _state?['status'] == 'gameover';
    final selected = _selected;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (_reconnecting) _connectionBanner(),
            ValueListenableBuilder<double>(
              valueListenable: _turnProgress,
              builder: (context, progress, _) => ScoreHeader(
                team1Score: (scores[0] as num).toInt(),
                team2Score: (scores[1] as num).toInt(),
                targetScore: 100,
                turnFraction: progress,
                onMenu: _confirmLeave,
                team1Key: _team1Key,
                team2Key: _team2Key,
              ),
            ),
            Expanded(
              child: ClipRect(
                child: Stack(
                  key: _tableKey,
                  clipBehavior: Clip.hardEdge,
                  children: [
                    const Positioned.fill(child: _FeltBackground()),
                    Positioned.fill(
                      child: DragTarget<DominoTile>(
                        onWillAcceptWithDetails: (details) {
                          if (!_myTurn || _animating) return false;
                          final left = _fitsEnd(details.data, 'left');
                          final right = _fitsEnd(details.data, 'right');
                          return left != right;
                        },
                        onAcceptWithDetails: (details) {
                          final left = _fitsEnd(details.data, 'left');
                          _play(
                            details.data,
                            left ? 'left' : 'right',
                            fromRect: Rect.fromLTWH(
                              details.offset.dx,
                              details.offset.dy,
                              40,
                              88,
                            ),
                          );
                        },
                        builder: (context, candidate, rejected) =>
                            const SizedBox.expand(),
                      ),
                    ),
                    if (_seat >= 0 && players.length == 4) ...[
                      Positioned(
                        top: 4,
                        left: 0,
                        right: 0,
                        child: _opponent(
                          (_seat + 2) % 4,
                          players,
                          counts,
                          Axis.horizontal,
                          layoutIndex: 2,
                          avatarKey: _topAvatarKey,
                        ),
                      ),
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: _opponent(
                            (_seat + 1) % 4,
                            players,
                            counts,
                            Axis.vertical,
                            layoutIndex: 1,
                          ),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: _opponent(
                            (_seat + 3) % 4,
                            players,
                            counts,
                            Axis.vertical,
                            layoutIndex: 3,
                          ),
                        ),
                      ),
                    ],
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(42, 39, 42, 11),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Opacity(
                              opacity: _revealing ? 0 : 1,
                              child: GameBoard(
                                key: _boardKey,
                                board: _board,
                                // Same snake layout as practice.
                                smart: true,
                                topRun: _topRun,
                                bottomRun: _bottomRun,
                                maxScale: _scaleCeiling,
                                onScale: _noteScale,
                                tileBuilder:
                                    (
                                      tile, {
                                      required bool horizontal,
                                      required bool isFlipped,
                                      required double scale,
                                    }) {
                                      // A little air keeps the sprite's
                                      // shadow and side off the neighbour.
                                      return SpriteDominoTile(
                                        tile: tile,
                                        horizontal: horizontal,
                                        isFlipped: isFlipped,
                                        scale: scale * 0.98,
                                      );
                                    },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ..._endTargets(),
                  ],
                ),
              ),
            ),
            ValueListenableBuilder<double>(
              valueListenable: _turnProgress,
              builder: (context, progress, _) => PlayerRack(
                key: _rackKey,
                hand: _localHand ?? _hand,
                playable: _playable,
                isMyTurn: _myTurn,
                turnFraction: progress,
                hideTiles: _revealing,
                onTileTap: _onTileTap,
                onSort: _sortHand,
                onReorder: _reorderHand,
                onPlayDragChanged: (tile) {
                  if (_dragTile != tile) {
                    setState(() => _dragTile = tile);
                  }
                },
                onAvatarTap: _openEmotes,
                avatarKey: _rackAvatarKey,
                playerName: _playerName(_seat, players),
                team: (_seat < 0 ? 0 : _seat) % 2,
                level: PlayerProfile.instance.level,
                stagedTile: _stagedTile,
                frameAsset: PlayerProfile.instance.frameAsset,
                avatarIndex: PlayerProfile.instance.avatarIndex,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _opponent(
    int seat,
    List<dynamic> players,
    List<dynamic> counts,
    Axis direction, {
    int layoutIndex = -1,
    Key? avatarKey,
  }) {
    final data = players[seat] as Map;
    final handCount = (counts[seat] as num).toInt();
    final seatLevel = (data['level'] as num?)?.toInt() ?? 0;
    final seatAvatar = (data['avatar'] as num?)?.toInt() ?? -1;
    final seatFrame = (data['frame'] ?? '').toString();
    final player = Player(
      name: data['name']?.toString() ?? 'Player ${seat + 1}',
      team: seat % 2,
      hand: List.generate(handCount, (_) => const DominoTile(0, 0)),
    );
    return ValueListenableBuilder<double>(
      valueListenable: _turnProgress,
      builder: (context, progress, _) => OpponentSeat(
        player: player,
        playerIndex: seat,
        layoutIndex: layoutIndex,
        isCurrentTurn: _turn == seat,
        turnProgress: _turn == seat ? progress : 1,
        avatarIndex: seatAvatar,
        frameAsset: seatFrame,
        direction: direction,
        hideTiles: _revealing,
        avatarKey: avatarKey,
        level: seatLevel,
        hasStagedTile: seat < _stagedSeats.length && _stagedSeats[seat],
        onAvatarTap: () => _requestPlayerStats(seat),
      ),
    );
  }

  void _requestPlayerStats(int seat) {
    _send({'type': 'player_stats', 'seat': seat});
  }

  void _showStatsFromServer(Map<String, dynamic> message) {
    if (!mounted) return;
    final seat = (message['seat'] as num?)?.toInt() ?? 0;
    final data = PlayerStatsData.fromMap(message, team: seat % 2);
    showPlayerStats(context, data);
  }

  String _playerName(int seat, List<dynamic> players) {
    if (seat < 0 || seat >= players.length) return tr('PLAYER');
    return ((players[seat] as Map)['name'] ?? tr('PLAYER'))
        .toString()
        .toUpperCase();
  }
}

class _FeltBackground extends StatelessWidget {
  const _FeltBackground();

  @override
  Widget build(BuildContext context) {
    return const FeltTable();
  }
}

/// Raised 3D title plate for the lobby card.
class _LobbyHeader extends StatelessWidget {
  const _LobbyHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 82,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(21),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF173F7A), ArcadeColors.navy, ArcadeColors.navyDeep],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.32),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: ArcadeColors.navyDeep.withValues(alpha: 0.38),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -14,
            top: -25,
            child: Icon(
              Icons.sports_esports_rounded,
              size: 118,
              color: Colors.white.withValues(alpha: 0.045),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  _HeaderIcon(),
                  SizedBox(width: 13),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('ONLINE  •  2V2'),
                        style: TextStyle(
                          color: ArcadeColors.gold,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.8,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        tr('FIND A MATCH'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.3,
                        ),
                      ),
                    ],
                  ),
                  Spacer(),
                  Icon(
                    Icons.wifi_tethering_rounded,
                    color: Color(0xFF65E6A7),
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: const Icon(Icons.groups_rounded, color: Colors.white, size: 26),
    );
  }
}

class _MatchmakingHint extends StatelessWidget {
  const _MatchmakingHint();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: ArcadeColors.navy.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: ArcadeColors.navy.withValues(alpha: 0.07)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.timer_outlined,
            size: 15,
            color: ArcadeColors.skyDeep,
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              tr('20 seconds to find players · bots fill open seats'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ArcadeColors.navy.withValues(alpha: 0.72),
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Queue status strip: countdown + filled seats.
class _QueueStatus extends StatelessWidget {
  final String phase;
  final int secondsRemaining;
  final int waiting;

  const _QueueStatus({
    required this.phase,
    required this.secondsRemaining,
    required this.waiting,
  });

  @override
  Widget build(BuildContext context) {
    final connecting = phase == 'connecting';
    final starting = phase == 'playing';
    final title = connecting
        ? tr('CONNECTING')
        : starting
        ? tr('MATCH FOUND')
        : tr('SEARCHING FOR PLAYERS');
    final detail = connecting
        ? tr('Reaching the game server…')
        : starting
        ? tr('Preparing your table…')
        : '${tr('Bots fill open seats in')} ${secondsRemaining}${tr('s')}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF173F7A), ArcadeColors.navyDeep],
        ),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: ArcadeColors.navy.withValues(alpha: 0.2),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 38,
            height: 38,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (connecting || starting)
                  const SizedBox(
                    width: 30,
                    height: 30,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation(ArcadeColors.gold),
                      backgroundColor: Color(0x33FFFFFF),
                    ),
                  )
                else
                  _CountdownRing(fraction: secondsRemaining / 20),
                if (!connecting && !starting)
                  Text(
                    '$waiting',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Text(
              '$waiting/4',
              style: const TextStyle(
                color: ArcadeColors.gold,
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small 3D button for the account/leaderboard row.
class _MiniButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final List<Color> faceColors;
  final Color edgeColor;
  final Color textColor;

  const _MiniButton(
    this.label,
    this.onTap,
    this.faceColors,
    this.edgeColor, {
    this.textColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return ArcadeButton(
      onTap: onTap,
      height: 38,
      depth: 4,
      radius: 12,
      faceColors: faceColors,
      edgeColor: edgeColor,
      child: Text(
        tr(label),
        style: TextStyle(
          color: textColor,
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

/// One-shot fade + rise + slight scale when the lobby opens.
class _LobbyEntrance extends StatelessWidget {
  final Widget child;

  const _LobbyEntrance({required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, t, child) {
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - t)),
            child: Transform.scale(scale: 0.97 + 0.03 * t, child: child),
          ),
        );
      },
    );
  }
}

/// Seat slot that pops its card in when a player joins the queue.
/// 20-second ring that drains smoothly, amber then red near the end.
class _CountdownRing extends StatelessWidget {
  final double fraction;

  const _CountdownRing({required this.fraction});

  @override
  Widget build(BuildContext context) {
    final f = fraction.clamp(0.0, 1.0);
    final color = f > 0.45
        ? ArcadeColors.aquaDeep
        : f > 0.2
        ? ArcadeColors.goldDeep
        : const Color(0xFFD32F2F);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: f),
      duration: const Duration(milliseconds: 850),
      curve: Curves.linear,
      builder: (context, value, _) => SizedBox(
        width: 26,
        height: 26,
        child: CircularProgressIndicator(
          value: value,
          strokeWidth: 3.4,
          backgroundColor: const Color(0x1A0B2A5B),
          valueColor: AlwaysStoppedAnimation(color),
        ),
      ),
    );
  }
}
