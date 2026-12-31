import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/format/money.dart';
import 'package:lee_shop/features/notifications/data/models/notification_model.dart';
import 'package:lee_shop/features/notifications/data/repositories/notification_repository.dart';
import 'package:lee_shop/features/notifications/presentation/notification_list_screen.dart';
import 'package:lee_shop/features/notifications/presentation/providers/notification_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/admin/presentation/work_hire_admin_booking_detail_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/booking_detail_screen.dart';

import '../worker_hiring/fake_worker_hiring_repository.dart';
import '../worker_hiring/phase3_test_support.dart';

class _FakeNotificationRepository implements NotificationRepository {
  _FakeNotificationRepository(this._items);

  List<NotificationModel> _items;
  final List<String> markedReadIds = <String>[];
  int markAllReadCalls = 0;

  @override
  Future<List<NotificationModel>> getNotifications({int limit = 50}) async =>
      List<NotificationModel>.unmodifiable(_items);

  @override
  Future<void> markRead(String notificationId) async {
    markedReadIds.add(notificationId);
    _items = _items
        .map(
          (NotificationModel n) => n.id == notificationId
              ? NotificationModel(
                  id: n.id,
                  userId: n.userId,
                  title: n.title,
                  body: n.body,
                  type: n.type,
                  payload: n.payload,
                  isRead: true,
                  createdAt: n.createdAt,
                )
              : n,
        )
        .toList();
  }

  @override
  Future<void> markAllRead() async {
    markAllReadCalls++;
    _items = _items
        .map(
          (NotificationModel n) => n.isRead
              ? n
              : NotificationModel(
                  id: n.id,
                  userId: n.userId,
                  title: n.title,
                  body: n.body,
                  type: n.type,
                  payload: n.payload,
                  isRead: true,
                  createdAt: n.createdAt,
                ),
        )
        .toList();
  }

  @override
  Future<void> createNotification({
    required String userId,
    required String title,
    required String body,
    required String type,
    required Map<String, dynamic> payload,
  }) async {}
}

NotificationModel _workHireNotification({
  required String id,
  String type = 'work_hire_booking',
  Map<String, dynamic> payload = const <String, dynamic>{},
  bool isRead = false,
}) {
  return NotificationModel(
    id: id,
    userId: 'u1',
    title: 'Work Hire update',
    body: 'Your booking status changed. Open Work Hire for details.',
    type: type,
    payload: payload,
    isRead: isRead,
    createdAt: DateTime.utc(2026, 12, 20, 10),
  );
}

Future<void> _pumpNotifications(
  WidgetTester tester,
  _FakeNotificationRepository notifications,
  FakeWorkerHiringRepository workerRepo,
) async {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(notifications),
        notificationsProvider.overrideWith(
          (ref) => notifications.getNotifications(),
        ),
        workerHiringRepositoryProvider.overrideWithValue(workerRepo),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const NotificationListScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Phase 5 Work Hire notification model', () {
    test('exposes only whitelisted safe Work Hire payload fields', () {
      expect(NotificationModel.workHireTypes, <String>{
        'work_hire_booking',
        'work_hire_payment',
        'work_hire_dispute',
        'work_hire_support',
      });

      final NotificationModel parsed = NotificationModel.fromJson(
        <String, dynamic>{
          'id': 'n1',
          'user_id': 'u1',
          'title': 'Work Hire update',
          'body': 'Status changed.',
          'type': 'work_hire_booking',
          'payload': <String, dynamic>{
            'work_hire_booking_id': 'booking-1',
            'booking_reference': 'WH-1001',
            'template_key': 'booking_confirmed',
            'work_hire_dedup_key': 'dedup-1',
            'status': 'CONFIRMED',
            'reason_code': 'WORKER_ACCEPTED',
            'outcome': 'CANCEL',
            'dispute_id': 'dispute-1',
            'refund_status': 'REQUESTED',
            'service_address': kP3Address,
          },
          'is_read': false,
          'created_at': '2026-12-20T10:00:00.000Z',
        },
      );
      expect(parsed.isWorkHire, isTrue);
      expect(parsed.isWorkHireSupport, isFalse);
      expect(parsed.workHireBookingId, 'booking-1');
      expect(parsed.bookingReference, 'WH-1001');
      expect(parsed.templateKey, 'booking_confirmed');
      expect(parsed.workHireDedupKey, 'dedup-1');
      expect(parsed.workHireStatus, 'CONFIRMED');
      expect(parsed.reasonCode, 'WORKER_ACCEPTED');
      expect(parsed.outcome, 'CANCEL');
      expect(parsed.disputeId, 'dispute-1');
      expect(parsed.refundStatus, 'REQUESTED');

      final NotificationModel support = NotificationModel.fromJson(
        <String, dynamic>{
          'id': 'n2',
          'user_id': 'admin1',
          'title': 'Support review required',
          'body': 'A booking needs review.',
          'type': 'work_hire_support',
          'payload': <String, dynamic>{
            'work_hire_booking_id': 123,
            'booking_reference': false,
            'status': null,
          },
          'is_read': true,
          'created_at': '2026-12-20T10:00:00.000Z',
        },
      );
      expect(support.isWorkHire, isTrue);
      expect(support.isWorkHireSupport, isTrue);
      expect(support.workHireBookingId, isEmpty);
      expect(support.bookingReference, isEmpty);
      expect(support.workHireStatus, isEmpty);

      final NotificationModel order = NotificationModel.fromJson(
        <String, dynamic>{
          'id': 'n3',
          'user_id': 'u1',
          'title': 'Order placed',
          'body': 'Thanks.',
          'type': 'order_placed',
          'payload': <String, dynamic>{'order_id': 'o1'},
          'is_read': false,
          'created_at': '2026-12-20T10:00:00.000Z',
        },
      );
      expect(order.isWorkHire, isFalse);
      expect(order.isWorkHireSupport, isFalse);
    });
  });

  group('Phase 5 Work Hire notification screen', () {
    testWidgets('Work Hire tile stays generic and hides private fields', (
      WidgetTester tester,
    ) async {
      final _FakeNotificationRepository notifications =
          _FakeNotificationRepository(<NotificationModel>[
            _workHireNotification(
              id: 'n1',
              payload: <String, dynamic>{
                'work_hire_booking_id': 'booking-1',
                'booking_reference': 'WH-1001',
                'status': 'CONFIRMED',
                'total_paise': 50000,
                'service_address': kP3Address,
                'contact_number': kP3Contact,
                'task_notes': kP3Notes,
                'customer_name': 'Private Customer',
                'customer_email': 'private@example.com',
              },
            ),
          ]);
      await _pumpNotifications(
        tester,
        notifications,
        FakeWorkerHiringRepository(currentUserId: 'u1'),
      );

      expect(find.byKey(const Key('notification_tile_n1')), findsOneWidget);
      expect(find.text('Work Hire update'), findsOneWidget);
      expect(
        find.text('Your booking status changed. Open Work Hire for details.'),
        findsOneWidget,
      );
      expect(find.text('Booking WH-1001'), findsOneWidget);
      expect(find.textContaining(kP3Address), findsNothing);
      expect(find.textContaining(kP3Contact), findsNothing);
      expect(find.textContaining(kP3Notes), findsNothing);
      expect(find.textContaining('Private Customer'), findsNothing);
      expect(find.textContaining('private@example.com'), findsNothing);
      expect(find.textContaining(Money.formatPaise(50000)), findsNothing);
      expect(find.textContaining('Delivery'), findsNothing);
      expect(find.textContaining('Pickup'), findsNothing);
      expect(find.textContaining('COD'), findsNothing);
      expect(find.textContaining('UPI'), findsNothing);
      expect(notifications.markedReadIds, isEmpty);
    });

    testWidgets('tapping Work Hire notifications opens scoped detail screens', (
      WidgetTester tester,
    ) async {
      final _FakeNotificationRepository notifications =
          _FakeNotificationRepository(<NotificationModel>[
            _workHireNotification(
              id: 'n_participant',
              payload: <String, dynamic>{
                'work_hire_booking_id': 'missing-booking',
                'booking_reference': 'WH-2001',
              },
            ),
            _workHireNotification(
              id: 'n_support',
              type: 'work_hire_support',
              payload: <String, dynamic>{
                'work_hire_booking_id': 'missing-booking',
                'booking_reference': 'WH-2002',
              },
            ),
          ]);
      await _pumpNotifications(
        tester,
        notifications,
        FakeWorkerHiringRepository(currentUserId: 'u1'),
      );

      await tester.tap(
        find.byKey(const Key('notification_tile_n_participant')),
      );
      await tester.pumpAndSettle();
      expect(notifications.markedReadIds, <String>['n_participant']);
      expect(find.byType(BookingDetailScreen), findsOneWidget);
      expect(find.text('Booking Details'), findsOneWidget);
      expect(find.byKey(const Key('booking_not_found')), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NotificationListScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('notification_tile_n_support')));
      await tester.pumpAndSettle();
      expect(notifications.markedReadIds, <String>[
        'n_participant',
        'n_support',
      ]);
      expect(find.byType(WorkHireAdminBookingDetailScreen), findsOneWidget);
      expect(
        find.byKey(const Key('admin_booking_detail_screen')),
        findsOneWidget,
      );
    });

    testWidgets('Work Hire notification without a booking id stays safely', (
      WidgetTester tester,
    ) async {
      final _FakeNotificationRepository notifications =
          _FakeNotificationRepository(<NotificationModel>[
            _workHireNotification(
              id: 'n_missing',
              type: 'work_hire_payment',
              payload: const <String, dynamic>{'booking_reference': 'WH-3001'},
            ),
          ]);
      await _pumpNotifications(
        tester,
        notifications,
        FakeWorkerHiringRepository(currentUserId: 'u1'),
      );

      await tester.tap(find.byKey(const Key('notification_tile_n_missing')));
      await tester.pumpAndSettle();
      expect(notifications.markedReadIds, <String>['n_missing']);
      expect(
        find.text('Open the Work Hire section for details.'),
        findsOneWidget,
      );
      expect(find.byType(NotificationListScreen), findsOneWidget);
    });

    testWidgets('order notifications keep their existing tile and flow', (
      WidgetTester tester,
    ) async {
      final _FakeNotificationRepository notifications =
          _FakeNotificationRepository(<NotificationModel>[
            NotificationModel(
              id: 'n_order',
              userId: 'u1',
              title: 'Order placed',
              body: 'We received your order.',
              type: 'order_placed',
              payload: <String, dynamic>{
                'order_id': 'o1',
                'order_number': 'ORD-1',
                'customer_name': 'Meena',
                'customer_email': 'meena@example.com',
                'fulfillment': 'pickup',
                'payment_method': 'cod',
                'total_paise': 12345,
                'items': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'product_name': 'Rice',
                    'quantity': 2,
                    'unit': 'kg',
                    'line_total_paise': 12345,
                  },
                ],
              },
              isRead: false,
              createdAt: DateTime.utc(2026, 12, 20, 10),
            ),
          ]);
      await _pumpNotifications(
        tester,
        notifications,
        FakeWorkerHiringRepository(currentUserId: 'u1'),
      );

      expect(find.text('Order placed'), findsOneWidget);
      expect(find.textContaining('Meena'), findsOneWidget);
      expect(find.textContaining('Rice'), findsOneWidget);
      expect(find.textContaining('Pickup'), findsOneWidget);
      expect(find.textContaining('COD'), findsOneWidget);
      expect(find.text(Money.formatPaise(12345)), findsOneWidget);
      expect(find.textContaining('Work Hire'), findsNothing);

      await tester.tap(find.byKey(const Key('notification_tile_n_order')));
      await tester.pumpAndSettle();
      expect(notifications.markedReadIds, <String>['n_order']);
      expect(find.text('That order could not be found.'), findsOneWidget);
    });
  });
}
