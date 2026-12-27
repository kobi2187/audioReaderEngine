import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'ports.dart';
export 'ports.dart' show DeviceStatus;

class Device implements DeviceInfo {
  static const _ch = MethodChannel('pe/device');
  final _conn = Connectivity();

  Stream<List<ConnectivityResult>> get connectivityChanges => _conn.onConnectivityChanged;

  @override
  Future<DeviceStatus> status() async {
    final b = Map<String, dynamic>.from(await _ch.invokeMethod('battery') as Map);
    final c = await _conn.checkConnectivity();
    final wifi = c.contains(ConnectivityResult.wifi) || c.contains(ConnectivityResult.ethernet);
    final online = wifi || c.contains(ConnectivityResult.mobile);
    return DeviceStatus(
      b['level'] as int,
      (b['tempC'] as num).toDouble(),
      b['charging'] as bool,
      wifi,
      online,
      powerSave: b['powerSave'] as bool? ?? false, // apps whose channel doesn't say: off
    );
  }
}
