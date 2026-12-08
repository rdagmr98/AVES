/// Stub di `web_notification_service.dart` fuori dal web (test su VM):
/// nessuna notifica di sistema. Solo i metodi usati da notification_service.
class WebNotificationService {
  static Future<bool> requestPermission() async => false;

  static Future<Map<String, dynamic>?> subscribe(String vapidPublicKey) async =>
      null;

  static void showNotification(String title, String body) {}
}
