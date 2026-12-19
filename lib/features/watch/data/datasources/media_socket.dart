import 'package:socket_io_client/socket_io_client.dart' as io;

/// The connection to a media helper: a small separate server that passes a
/// room's cameras and live voice between its members, so those bytes do not
/// go through the main server. The main server names the helper and signs a
/// short-lived [ticket] (`media_server`); the events here are the same
/// `cam_*` / `live_*` ones the main socket carries when no helper is used.
///
/// It never reconnects by itself: a ticket only opens one connection, so a
/// drop is reported through [onLost] and the main server answers with a new
/// ticket (for this helper or another one).
class MediaSocket {
  MediaSocket({
    required this.url,
    required String ticket,
    required void Function(String event, dynamic data) onEvent,
    required void Function() onLost,
    void Function()? onConnected,
  }) {
    _socket = io.io(
      url,
      io.OptionBuilder()
          .setTransports(const ['websocket'])
          .disableAutoConnect()
          .disableReconnection()
          .enableForceNew()
          .setAuth({'ticket': ticket})
          .build(),
    );
    for (final event in events) {
      _socket.on(event, (data) {
        if (!_closed) onEvent(event, data);
      });
    }
    _socket
      ..onConnect((_) {
        if (!_closed) onConnected?.call();
      })
      ..onConnectError((_) {
        if (!_closed) onLost();
      })
      ..onDisconnect((_) {
        if (!_closed) onLost();
      })
      ..connect();
  }

  /// Everything a media helper sends.
  static const events = [
    'live_start',
    'live_frame',
    'live_end',
    'live_talkers',
    'cam_list',
    'cam_start',
    'cam_end',
    'cam_frame',
    'cam_key',
    'cam_full',
    'cam_off',
  ];

  final String url;
  late final io.Socket _socket;
  bool _closed = false;

  bool get isConnected => !_closed && _socket.connected;

  /// Sends only while connected: nothing is kept for later, so a stale burst
  /// of audio or video never goes out after a drop.
  void emit(String event, [dynamic data]) {
    if (isConnected) _socket.emit(event, data);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _socket.dispose();
  }
}
