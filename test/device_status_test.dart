import 'package:audio_reader_engine/core.dart';
import 'package:flutter_test/flutter_test.dart';

DeviceStatus at(int battery, {double temp = 30, bool charging = false, bool powerSave = false}) =>
    DeviceStatus(battery, temp, charging, true, true, powerSave: powerSave);

void main() {
  group('background work (other books, the rest of this one)', () {
    test('a nearly full battery or a charger', () {
      expect(at(95).allowsBackground(), isTrue);
      expect(at(89).pauseReason(), 'battery 89% (needs 90% or a charger)');
      expect(at(40, charging: true).allowsBackground(), isTrue);
    });
    test('"only while charging" waits for one, however full', () {
      expect(at(100).pauseReason(onlyWhileCharging: true), 'waiting for charger');
      expect(at(40, charging: true).allowsBackground(onlyWhileCharging: true), isTrue);
    });
    test('never on a warm phone or in Battery Saver, charger or not', () {
      expect(at(100, temp: 39, charging: true).pauseReason(), startsWith('phone is warm'));
      expect(at(100, charging: true, powerSave: true).pauseReason(), 'Battery Saver is on');
    });
  });

  group('the next minutes of what is being listened to', () {
    test('on any battery but a low one', () {
      expect(at(21).allowsListening, isTrue);
      expect(at(19).listeningPauseReason, 'battery 19%');
      expect(at(5, charging: true).allowsListening, isTrue);
    });
    test('not on a warm phone or in Battery Saver', () {
      expect(at(80, temp: 40).listeningPauseReason, startsWith('phone is warm'));
      expect(at(80, powerSave: true).listeningPauseReason, 'Battery Saver is on');
    });
  });
}
