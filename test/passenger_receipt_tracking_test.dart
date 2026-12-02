import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shilota_flutter/src/core/services/realtime_service.dart';
import 'package:shilota_flutter/src/features/account/data/account_repository.dart';
import 'package:shilota_flutter/src/features/account/domain/account_models.dart';
import 'package:shilota_flutter/src/features/account/presentation/ride_detail_page.dart';
import 'package:shilota_flutter/src/features/home/domain/ride_models.dart';

class _ReceiptRepository extends Fake implements AccountRepository {
  _ReceiptRepository({this.uncertain = false});
  final bool uncertain;
  @override
  Future<RideDetailData> getCompletedRideDetails(
          {required String onRideId}) async =>
      RideDetailData(status: 'true', message: null, values: {
        'username': 'Sample Passenger',
        'driver_name': 'Sample Driver',
        'license_plate': 'T 123 ABC',
        'pickup_location': 'Pickup',
        'drop_location': 'Destination',
        'basefare': '10000',
        'booking_fee': '500',
        'toll_fee': uncertain ? '' : '300',
        'toll_status': uncertain ? 'crossing_unverified' : 'calculated',
        'latra_levy': '50',
        'ride_total': '10800',
        'payment_type': 'cash',
        'isreview': 'true',
      });
}

void main() {
  test('explicit registration plate takes precedence over legacy vehicle value',
      () {
    final ride = ConfirmRideResponse.fromJson({
      'status': 'true',
      'driver_registration_plate': 'T 123 ABC',
      'driver_vehicleno': '123456'
    });
    expect(ride.driverVehicleNo, 'T 123 ABC');
  });
  test('active trip retains booking fee, confirmed toll and passenger total', () {
    final ride = ConfirmRideResponse.fromJson({
      'status': 'true', 'booking_fee': 500, 'toll_fee': 300,
      'customer_total': 10800, 'toll_status': 'confirmed',
    });
    expect(ride.bookingFee, '500');
    expect(ride.tollFee, '300');
    expect(ride.customerTotal, '10800');
    expect(ride.tollStatus, 'confirmed');
  });
  test('driver location rejects invalid coordinates', () {
    expect(
        DriverLocationUpdate.fromJson(
            {'ride_id': 'ride', 'lat': '-6.8', 'lng': '39.2'})?.latitude,
        -6.8);
    expect(
        DriverLocationUpdate.fromJson(
            {'ride_id': 'ride', 'lat': '91', 'lng': '39'}),
        isNull);
    expect(
        DriverLocationUpdate.fromJson(
            {'ride_id': 'ride', 'lat': 'NaN', 'lng': '39'}),
        isNull);
  });

  testWidgets('receipt flags an unverified toll rather than presenting it as final', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [accountRepositoryProvider.overrideWithValue(_ReceiptRepository(uncertain: true))],
      child: const MaterialApp(home: RideDetailPage(args: RideDetailArgs(onRideId: 'TEST', from: 'completed'))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Toll unavailable; total excludes toll.'), findsOneWidget);
  });

  testWidgets('receipt shows recorded fields and sends an image for sharing',
      (tester) async {
    MethodCall? captured;
    const channel = MethodChannel('shilota/receipt');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      captured = call;
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        accountRepositoryProvider.overrideWithValue(_ReceiptRepository())
      ],
      child: const MaterialApp(
          home: RideDetailPage(
              args: RideDetailArgs(onRideId: 'TEST', from: 'completed'))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sample Driver'), findsOneWidget);
    expect(find.text('T 123 ABC'), findsOneWidget);
    expect(find.text('TSh 300'), findsOneWidget);
    expect(find.text('TSh 500'), findsOneWidget);
    expect(find.text('TSh 10800'), findsOneWidget);
    expect(find.text('Not recorded'), findsWidgets);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      for (var i = 0; i < 50 && captured == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    expect(captured?.method, 'share');
    expect((captured?.arguments as Map)['image'], isA<Uint8List>());
  });
}
