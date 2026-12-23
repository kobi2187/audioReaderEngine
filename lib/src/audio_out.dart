import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'ports.dart';

/// [AudioOut] on audioplayers (Android MediaPlayer): supports playback rate and stereo balance.
class AudioplayersOut implements AudioOut {
  AudioplayersOut() {
    _p.onPlayerComplete.listen((_) => _finish(true));
    _p.onPositionChanged.listen((d) => _onPosition?.call(d));
  }

  final _p = AudioPlayer();
  Completer<bool>? _done;
  void Function(Duration)? _onPosition;
  double _rate = 1, _balance = 0;

  void _finish(bool reachedEnd) {
    final c = _done;
    _done = null;
    _onPosition = null;
    if (c != null && !c.isCompleted) c.complete(reachedEnd);
  }

  @override
  Future<bool> playToEnd(String path, {Duration from = Duration.zero, void Function(Duration)? onPosition}) async {
    _finish(false);
    final c = _done = Completer<bool>();
    _onPosition = onPosition;
    await _p.setBalance(_balance);
    await _p.play(DeviceFileSource(path), position: from > Duration.zero ? from : null);
    if (_rate != 1) await _p.setPlaybackRate(_rate); // after start: MediaPlayer applies rate on a playing source
    return c.future;
  }

  @override
  Future<void> pause() => _p.pause();

  @override
  Future<void> resume() async {
    await _p.resume();
    if (_rate != 1) await _p.setPlaybackRate(_rate);
  }

  @override
  Future<void> stop() async {
    _finish(false);
    await _p.stop();
  }

  @override
  Future<void> setRate(double rate) async {
    _rate = rate;
    if (_p.state == PlayerState.playing) await _p.setPlaybackRate(rate);
  }

  @override
  Future<void> setBalance(double balance) async {
    _balance = balance;
    await _p.setBalance(balance);
  }
}
