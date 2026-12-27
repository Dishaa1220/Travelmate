
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'notification_service.dart';

/// Registers this phone for push notifications.
class PushService {
  PushService._();

  static final PushService instance = PushService._();

  /// Refreshes the notification badge when a push arrives in foreground.
  static final ValueNotifier<int> incoming = ValueNotifier<int>(0);

  bool _started = false;

  Future<void> register() async {
    if (_started) return;

    _started = true;

    try {
      final messaging = FirebaseMessaging.instance;

      // Request notification permission.
      final settings = await messaging.requestPermission();

      if (settings.authorizationStatus ==
          AuthorizationStatus.denied) {
        debugPrint('Notification permission denied.');
        _started = false;
        return;
      }

      // Listen for Firebase Installation ID registration.
      // Subscribe BEFORE calling register().
      messaging.onRegistered.listen((installationId) {
        NotificationService()
            .registerToken(installationId)
            .catchError((error) {
          debugPrint('Unable to save installation ID: $error');
        });
      }).onError((error) {
        debugPrint('Firebase registration error: $error');
      });

      // Register the app with Firebase.
      await messaging.register();

      // Listen for messages while the app is open.
      FirebaseMessaging.onMessage.listen((message) {
        incoming.value++;
      });
    } catch (e) {
      debugPrint('Push notifications not available: $e');
      _started = false;
    }
  }
}
