import 'package:audioplayers/audioplayers.dart';
import 'package:domino/services/player_profile.dart';

class AudioService {
  AudioService._();
  static final AudioService instance = AudioService._();

  final AudioPlayer _sfx = AudioPlayer();

  Future<void> init() async {
    await _sfx.setVolume(0.8);
  }

  Future<void> playClick() async {
    if (!PlayerProfile.instance.sound) return;
    try {
      await _sfx.play(AssetSource('audio/click.wav'));
    } catch (_) {}
  }

  Future<void> playWhoosh() async {
    if (!PlayerProfile.instance.sound) return;
    try {
      await _sfx.play(AssetSource('audio/whoosh.wav'));
    } catch (_) {}
  }

  Future<void> playTonk() async {
    if (!PlayerProfile.instance.sound) return;
    try {
      await _sfx.play(AssetSource('audio/tonk.wav'));
    } catch (_) {}
  }
}
