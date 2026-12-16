import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Firebase Cloud Messaging, as a placeholder until Firebase is configured.
///
/// Setup (once per app): `dart pub global activate flutterfire_cli`, then in the
/// app folder run `flutterfire configure`. That adds google-services.json,
/// GoogleService-Info.plist and lib/firebase_options.dart; pass
/// `DefaultFirebaseOptions.currentPlatform` as [options].
///
/// Until then [init] returns false and the apps rely on the WebSocket alone.
class PushService {
  bool _ready = false;

  bool get isReady => _ready;

  /// Initialises Firebase and registers this device with FCM.
  /// [onTarget] receives the device's push target ID (and any later change of it);
  /// send it to the backend with `AuthController.registerPushToken`.
  Future<bool> init({FirebaseOptions? options, required void Function(String target) onTarget}) async {
    try {
      await Firebase.initializeApp(options: options);
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      messaging.onRegistered.listen(onTarget);
      await messaging.register();
      _ready = true;
    } catch (e) {
      debugPrint('push: Firebase not configured, skipping ($e)');
    }
    return _ready;
  }

  /// Messages received while the app is in the foreground.
  Stream<RemoteMessage> get foregroundMessages => _ready ? FirebaseMessaging.onMessage : const Stream.empty();
}
