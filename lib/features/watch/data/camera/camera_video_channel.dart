import 'dart:async';

import 'package:flutter/services.dart';

/// One compressed piece of my camera's video (H.264, Annex-B). A key frame
/// carries the stream's SPS/PPS in front.
class EncodedPiece {
  const EncodedPiece(this.key, this.data);
  final bool key;
  final Uint8List data;
}

/// The phone's video chip (see `android/.../CameraVideo.kt`): encodes my
/// camera, and decodes each other camera straight into a Flutter texture.
class CameraVideoChannel {
  static const _calls = MethodChannel('telecinema/cam_video');
  static const _out = EventChannel('telecinema/cam_video/out');

  /// One native listener for the whole app: a second `receiveBroadcastStream`
  /// on the same channel would replace the first one's sink.
  static Stream<EncodedPiece>? _encoded;

  /// What the encoder makes, while it runs.
  Stream<EncodedPiece> get encoded => _encoded ??= _out.receiveBroadcastStream().where((e) => e is Map).map((e) {
    final m = e as Map;
    return EncodedPiece(m['key'] == true, m['data'] as Uint8List);
  }).asBroadcastStream();

  /// Throws a [PlatformException] when the chip refuses this size.
  Future<void> startEncoder({required int width, required int height, int fps = 15, int bitrate = 200000}) =>
      _calls.invokeMethod('encoderStart', {'width': width, 'height': height, 'fps': fps, 'bitrate': bitrate});

  /// One NV21 frame; dropped by the chip side when it is busy.
  void encode(Uint8List nv21, int timestampMicros) =>
      unawaited(_calls.invokeMethod('encode', {'data': nv21, 'ts': timestampMicros}).catchError((_) {}));

  void requestKey() => unawaited(_calls.invokeMethod('requestKey').catchError((_) {}));

  Future<void> stopEncoder() => _calls.invokeMethod('encoderStop').catchError((_) {});

  /// A decoder drawing into a new texture; returns the texture id.
  Future<int?> createDecoder(String id, {required int width, required int height}) =>
      _calls.invokeMethod<int>('decoderCreate', {'id': id, 'width': width, 'height': height});

  /// Shows one piece; true when the decoder needs a key frame first.
  Future<bool> decode(String id, Uint8List data, bool key) async =>
      await _calls.invokeMethod<bool>('decode', {'id': id, 'data': data, 'key': key}).catchError((_) => true) ?? true;

  Future<void> disposeDecoder(String id) => _calls.invokeMethod('decoderDispose', {'id': id}).catchError((_) {});
}
