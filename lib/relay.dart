import 'dart:async';
import 'dart:convert';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

/// İnternet (mobil veri) üzerinden oyuncuları buluşturan genel röle.
/// Herkese açık bir MQTT sunucusu kullanılır; oda kodu konu (topic) adıdır.
/// Kendi sunucumuz yok: ağ yoksa [connect] false döner.
class Relay {
  Relay(this.onMessage, {this.onLost});

  final void Function(String topic, Map<String, dynamic> m) onMessage;
  final void Function()? onLost;

  MqttServerClient? _c;
  bool closed = false;

  static const List<List<Object>> _servers = <List<Object>>[
    <Object>['broker.hivemq.com', 1883, false],
    <Object>['broker.emqx.io', 1883, false],
    <Object>['ws://broker.hivemq.com/mqtt', 8000, true],
  ];

  bool get connected => _c?.connectionStatus?.state == MqttConnectionState.connected;

  Future<bool> connect(List<String> topics) async {
    final id = 'bs${DateTime.now().microsecondsSinceEpoch}';
    for (final s in _servers) {
      if (closed) return false;
      final c = MqttServerClient.withPort(s[0] as String, id, s[1] as int);
      c.useWebSocket = s[2] as bool;
      c.keepAlivePeriod = 20;
      c.connectTimeoutPeriod = 5000;
      c.logging(on: false);
      c.setProtocolV311();
      c.connectionMessage = MqttConnectMessage().withClientIdentifier(id).startClean();
      c.onDisconnected = () {
        if (!closed) onLost?.call();
      };
      try {
        await c.connect();
      } catch (_) {
        try {
          c.disconnect();
        } catch (_) {}
        continue;
      }
      if (c.connectionStatus?.state != MqttConnectionState.connected) continue;
      _c = c;
      c.updates?.listen((List<MqttReceivedMessage<MqttMessage>> events) {
        for (final e in events) {
          try {
            final p = e.payload as MqttPublishMessage;
            final txt = MqttPublishPayload.bytesToStringAsString(p.payload.message);
            final d = jsonDecode(txt);
            if (d is Map) onMessage(e.topic, Map<String, dynamic>.from(d));
          } catch (_) {}
        }
      });
      for (final t in topics) {
        c.subscribe(t, MqttQos.atMostOnce);
      }
      return true;
    }
    return false;
  }

  void publish(String topic, Map<String, dynamic> m) {
    final c = _c;
    if (c == null || !connected) return;
    try {
      final b = MqttClientPayloadBuilder()..addString(jsonEncode(m));
      c.publishMessage(topic, MqttQos.atMostOnce, b.payload!);
    } catch (_) {}
  }

  void close() {
    closed = true;
    try {
      _c?.disconnect();
    } catch (_) {}
    _c = null;
  }
}
