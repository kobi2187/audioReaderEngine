import 'dart:io';
import 'engine_config.dart';

/// Seams between the app's logic and the hardware/native world, so tests can swap in fakes.

abstract class Synthesizer {
  /// Speaks [text] into a WAV file at [wavPath].
  Future<void> synthesizeToWav(String text, String wavPath);
}

/// A synthesizer that can stop the paragraph it is speaking (between sentences): the listener
/// moved to another chapter or book. The stopped [Synthesizer.synthesizeToWav] throws
/// [SynthesisCancelled].
abstract class CancellableSynthesizer implements Synthesizer {
  void cancelCurrent();
}

class SynthesisCancelled implements Exception {
  @override
  String toString() => 'synthesis stopped';
}

abstract class AudioEncoder {
  /// WAV -> MP3 (128 kbit/s).
  Future<void> encode(File wav, File mp3);
}

abstract class DeviceInfo {
  Future<DeviceStatus> status();
}

/// Plays one file at a time.
abstract class AudioOut {
  /// Plays [path] (from [from]); completes `true` when it reaches the end, `false` if [stop]ped
  /// first. [pause]/[resume] do not complete it. [onPosition]: where in the file it is, a few
  /// times a second (long recordings follow the text with it).
  Future<bool> playToEnd(String path, {Duration from = Duration.zero, void Function(Duration)? onPosition});
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> setRate(double rate);

  /// -1 = left only, 0 = centre, 1 = right only.
  Future<void> setBalance(double balance);
}

class DeviceStatus {
  DeviceStatus(this.batteryPercent, this.tempC, this.charging, this.wifi, this.online);
  final int batteryPercent;
  final double tempC;
  final bool charging;
  final bool wifi;
  final bool online;

  bool get hot => tempC >= EngineConfig.maxBatteryTempC;
  bool get batteryOk => batteryPercent >= EngineConfig.minBatteryPercent;

  /// May we do optional background synthesis (other books, platform jobs)?
  bool allowsBackground({bool onlyWhileCharging = false}) => batteryOk && !hot && (!onlyWhileCharging || charging);

  /// Why background work is paused, or null if it isn't.
  String? pauseReason({bool onlyWhileCharging = false}) {
    if (hot) return 'phone is warm (${tempC.toStringAsFixed(0)}°C)';
    if (!batteryOk) return 'battery $batteryPercent% (needs ${EngineConfig.minBatteryPercent}%)';
    if (onlyWhileCharging && !charging) return 'waiting for charger';
    return null;
  }
}
