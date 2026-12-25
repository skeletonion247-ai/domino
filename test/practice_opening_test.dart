import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:domino/models/domino_tile.dart';
import 'package:domino/models/player.dart';
import 'package:domino/screens/game_screen.dart';
import 'package:domino/services/practice_session.dart';

void main() {
  PracticeSession prepareSession({
    required bool lastHandBlocked,
    required int lastWinnerSeat,
  }) {
    final s = PracticeSession.instance..clear();
    s.active = true;
    s.hand = <DominoTile>[];
    s.board = [];
    s.players = [
      Player(name: 'You', team: 0),
      Player(name: 'Bot 1', team: 1),
      Player(name: 'Bot 2', team: 0),
      Player(name: 'Bot 3', team: 1),
    ];
    s.team1Score = 10;
    s.team2Score = 10;
    s.handOver = true;
    s.lastHandBlocked = lastHandBlocked;
    s.lastWinnerSeat = lastWinnerSeat;
    return s;
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    PracticeSession.instance.clear();
  }

  testWidgets('first hand: the 6-6 owner opens by hand', (tester) async {
    PracticeSession.instance.clear();

    await tester.pumpWidget(const MaterialApp(home: GameScreen()));
    await tester.pump();

    final session = PracticeSession.instance;
    // Nothing is played automatically: the board is empty, the 6-6 is still
    // in its owner's hand and that seat holds the turn.
    expect(session.board, isEmpty);
    final dealt =
        session.hand.length +
        session.players.fold<int>(0, (sum, p) => sum + p.hand.length);
    expect(dealt, 28);

    final hands = <List<DominoTile>>[
      session.hand,
      session.players[1].hand,
      session.players[2].hand,
      session.players[3].hand,
    ];
    final owner = hands.indexWhere(
      (hand) => hand.any((t) => t == const DominoTile(6, 6)),
    );
    expect(owner, isNonNegative);

    await unmount(tester);
  });

  testWidgets('after a normal win: winner opens with any tile (empty board)', (
    tester,
  ) async {
    final session = prepareSession(lastHandBlocked: false, lastWinnerSeat: 2);

    await tester.pumpWidget(const MaterialApp(home: GameScreen()));
    await tester.pump();

    // No tile is pre-placed; everybody still holds their full 7 tiles.
    expect(session.board, isEmpty);
    expect(session.hand.length, 7);
    for (var i = 1; i < session.players.length; i++) {
      expect(session.players[i].hand.length, 7);
    }

    await unmount(tester);
  });

  testWidgets('after a blocked hand: the winning player opens any tile', (
    tester,
  ) async {
    final session = prepareSession(lastHandBlocked: true, lastWinnerSeat: 3);

    await tester.pumpWidget(const MaterialApp(home: GameScreen()));
    await tester.pump();

    // No 6-6 is auto-played: the winning-team opener chooses any tile.
    expect(session.board, isEmpty);
    expect(session.hand.length, 7);
    for (var i = 1; i < session.players.length; i++) {
      expect(session.players[i].hand.length, 7);
    }

    await unmount(tester);
  });
}
