import 'dart:async';
import 'package:flutter/services.dart';

import '../constants/storage_keys.dart';

/// Lightweight wrapper around the Android classic printer method channel.
class ClassicPrinterChannel {
  ClassicPrinterChannel._();
  static final ClassicPrinterChannel instance = ClassicPrinterChannel._();

  static const _channel = MethodChannel(MethodChannels.classicPrinter);

  /// Called with the printer's MAC when Android reports its link dropped
  /// (printer switched off, out of range, battery died).
  void setDisconnectHandler(void Function(String mac)? onDisconnected) {
    if (onDisconnected == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDisconnected') {
        final args = call.arguments;
        final mac = args is Map ? (args['mac']?.toString() ?? '') : '';
        onDisconnected(mac);
      }
      return null;
    });
  }

  Future<List<ClassicBondedDevice>> getBondedDevices() async {
    final list = await _channel.invokeListMethod<dynamic>('getBondedDevices');
    if (list == null) return [];
    return list.map((e) {
      final map = Map<String, dynamic>.from(e as Map);
      return ClassicBondedDevice(name: map['name'] ?? '', mac: map['mac'] ?? '');
    }).toList();
  }

  Future<bool> connect(String mac) async {
    final ok = await _channel.invokeMethod<bool>('connect', {'mac': mac});
    return ok == true;
  }

  Future<void> disconnect() async {
    await _channel.invokeMethod('disconnect');
  }

  Future<bool> isConnected() async {
    final ok = await _channel.invokeMethod<bool>('isConnected');
    return ok == true;
  }

  Future<bool> write(Uint8List data) async {
    final ok = await _channel.invokeMethod<bool>('write', {'data': data});
    return ok == true;
  }

  Future<bool> writeJob(
    Uint8List data, {
    int chunkSize = 192,
    int chunkDelayMs = 18,
    int tailDelayMs = 1200,
  }) async {
    final ok = await _channel.invokeMethod<bool>('writeJob', {
      'data': data,
      'chunkSize': chunkSize,
      'chunkDelayMs': chunkDelayMs,
      'tailDelayMs': tailDelayMs,
    });
    return ok == true;
  }
}

class ClassicBondedDevice {
  final String name;
  final String mac;
  const ClassicBondedDevice({required this.name, required this.mac});
}
