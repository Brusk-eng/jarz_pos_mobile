import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

enum LocationFailure { denied, deniedForever, serviceOff, timeout, unavailable }

class StaffPosition {
  const StaffPosition(this.latitude, this.longitude, this.accuracy);
  final double latitude;
  final double longitude;
  final double? accuracy;
}

class LocationResult {
  const LocationResult.ok(StaffPosition this.position) : failure = null;
  const LocationResult.fail(LocationFailure this.failure) : position = null;
  final StaffPosition? position;
  final LocationFailure? failure;
}

/// Overridable in tests.
abstract class StaffLocationService {
  Future<LocationResult> current();
  Future<void> openSettings(LocationFailure why);
}

class GeolocatorLocationService implements StaffLocationService {
  @override
  Future<LocationResult> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationResult.fail(LocationFailure.serviceOff);
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever) {
        return const LocationResult.fail(LocationFailure.deniedForever);
      }
      if (perm == LocationPermission.denied) {
        return const LocationResult.fail(LocationFailure.denied);
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 25),
        ),
      );
      return LocationResult.ok(StaffPosition(p.latitude, p.longitude, p.accuracy));
    } on Exception catch (e) {
      final s = e.toString().toLowerCase();
      if (s.contains('timeout') || s.contains('time limit')) {
        return const LocationResult.fail(LocationFailure.timeout);
      }
      return const LocationResult.fail(LocationFailure.unavailable);
    }
  }

  @override
  Future<void> openSettings(LocationFailure why) async {
    try {
      if (why == LocationFailure.serviceOff) {
        await Geolocator.openLocationSettings();
      } else {
        await Geolocator.openAppSettings();
      }
    } catch (_) {}
  }
}

final staffLocationServiceProvider = Provider<StaffLocationService>(
  (ref) => GeolocatorLocationService(),
);

/// Tests turn the OSM map off (no tile requests).
final staffMapEnabledProvider = Provider<bool>((ref) => true);
