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
  DeviceStatus(this.batteryPercent, this.tempC, this.charging, this.wifi, this.online, {this.powerSave = false});
  final int batteryPercent;
  final double tempC;
  final bool charging;
  final bool wifi;
  final bool online;

  /// Android's Battery Saver is on.
  final bool powerSave;

  bool get hot => tempC >= EngineConfig.maxBatteryTempC;
  bool get batteryOk => batteryPercent >= EngineConfig.minBatteryPercent;
  bool get batteryLow => !charging && batteryPercent < EngineConfig.lowBatteryPercent;

  /// May we prepare the next minutes of what is being listened to? Not on a warm phone, in
  /// Battery Saver or on a low battery: then only playing makes what it needs, as it plays.
  bool get allowsListening => listeningPauseReason == null;

  /// Why preparing ahead for the listener waits, or null if it doesn't.
  String? get listeningPauseReason {
    if (hot) return 'phone is warm (${tempC.toStringAsFixed(0)}°C)';
    if (powerSave) return 'Battery Saver is on';
    if (batteryLow) return 'battery $batteryPercent%';
    return null;
  }

  /// May we do optional background synthesis (other books, the rest of this one, platform jobs)?
  bool allowsBackground({bool onlyWhileCharging = false}) => pauseReason(onlyWhileCharging: onlyWhileCharging) == null;

  /// Why background work is paused, or null if it isn't: it needs a cool phone, Battery Saver
  /// off, and a charger or a nearly full battery (always a charger with [onlyWhileCharging]).
  String? pauseReason({bool onlyWhileCharging = false}) {
    if (hot) return 'phone is warm (${tempC.toStringAsFixed(0)}°C)';
    if (powerSave) return 'Battery Saver is on';
    if (charging) return null;
    if (onlyWhileCharging) return 'waiting for charger';
    if (!batteryOk) return 'battery $batteryPercent% (needs ${EngineConfig.minBatteryPercent}% or a charger)';
    return null;
  }
}
