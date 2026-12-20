import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/camera/camera_video_channel.dart';
import '../../../data/datasources/watch_socket_datasource.dart';
import '../../../domain/repositories/watch_repository.dart';
import 'camera_state.dart';

/// Room cameras on this phone: my camera (preview + H.264 through the video
/// chip, sent over the socket) and everybody else's (decoded into textures).
///
/// The camera is separate from the voice: it never opens the microphone.
/// It turns off when the app goes to the background.
class CameraCubit extends Cubit<CameraState> with WidgetsBindingObserver {
  CameraCubit(this._repo, this._video) : super(const CameraState()) {
    _sub = _repo.camera.listen(_onEvent);
    _encodedSub = _video.encoded.listen(_onEncoded, onError: (_) => _failed());
    WidgetsBinding.instance.addObserver(this);
  }

  final WatchRepository _repo;
  final CameraVideoChannel _video;
  StreamSubscription<CameraEvent>? _sub;
  StreamSubscription<EncodedPiece>? _encodedSub;

  static const _fps = 15;
  static const _bitrate = 200000;

  CameraController? _controller;

  /// My camera's preview, while it is on.
  CameraController? get controller => _controller;

  final _clock = Stopwatch()..start();
  int _lastFrameUs = 0;
  bool _encoderReady = false;
  bool _encoderStarting = false;
  int _width = 0;
  int _height = 0;
  int _rotation = 0;
  int _sensor = 0;
  bool _lensFront = true;

  /// Decodes in flight per camera (more are dropped, then a key frame is asked).
  final Map<String, int> _inFlight = {};
  final Map<String, int> _keyAskedAt = {};

  // ---- my camera ------------------------------------------------------------

  Future<void> toggleMine() => state.myOn || state.starting ? stopMine() : startMine();

  Future<void> startMine() async {
    if (!state.allowed || state.myOn || state.starting) {
      if (!state.allowed) _notice(CameraNotice.off);
      return;
    }
    emit(state.copyWith(starting: true));
    try {
      final all = await availableCameras();
      if (all.isEmpty) throw CameraException('no_camera', null);
      final want = state.front ? CameraLensDirection.front : CameraLensDirection.back;
      final cam = all.firstWhere((c) => c.lensDirection == want, orElse: () => all.first);
      final c = CameraController(
        cam,
        ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      await c.initialize();
      if (isClosed || !state.starting) {
        await c.dispose();
        return;
      }
      _controller = c;
      _sensor = cam.sensorOrientation;
      _lensFront = cam.lensDirection == CameraLensDirection.front;
      _encoderReady = false;
      _encoderStarting = false;
      _lastFrameUs = 0;
      await c.startImageStream(_onFrame);
      emit(state.copyWith(myOn: true, starting: false, previewVersion: state.previewVersion + 1));
    } on CameraException catch (e) {
      await _releaseCamera();
      if (isClosed) return;
      final denied = e.code.startsWith('CameraAccess');
      emit(state.copyWith(starting: false, myOn: false));
      _notice(denied ? CameraNotice.permission : CameraNotice.failed);
    } catch (_) {
      await _releaseCamera();
      if (!isClosed) {
        emit(state.copyWith(starting: false, myOn: false));
        _notice(CameraNotice.failed);
      }
    }
  }

  Future<void> stopMine() async {
    final wasOn = state.myOn;
    if (!isClosed) {
      emit(state.copyWith(myOn: false, starting: false, clearBig: state.big == 'me'));
    }
    await _releaseCamera();
    if (wasOn) _repo.camEnd();
  }

  /// Front ↔ back camera.
  Future<void> switchLens() async {
    final on = state.myOn;
    emit(state.copyWith(front: !state.front));
    if (on) {
      await _releaseCamera();
      emit(state.copyWith(myOn: false));
      await startMine();
    }
  }

  Future<void> _releaseCamera() async {
    final c = _controller;
    _controller = null;
    _encoderReady = false;
    try {
      if (c != null && c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    try {
      await c?.dispose();
    } catch (_) {}
    await _video.stopEncoder();
  }

  void _onFrame(CameraImage image) {
    final now = _clock.elapsedMicroseconds;
    if (now - _lastFrameUs < 1000000 ~/ _fps - 5000) return;
    _lastFrameUs = now;
    if (!_encoderReady) {
      if (_encoderStarting) return;
      _encoderStarting = true;
      _width = image.width;
      _height = image.height;
      _video
          .startEncoder(width: _width, height: _height, fps: _fps, bitrate: _bitrate)
          .then((_) {
            _encoderStarting = false;
            if (_controller == null) return;
            _encoderReady = true;
            _rotation = _uprightRotation();
            _sendStart();
          })
          .catchError((Object _) {
            _encoderStarting = false;
            _failed();
          });
      return;
    }
    final rotation = _uprightRotation();
    if (rotation != _rotation) {
      _rotation = rotation;
      _sendStart();
    }
    if (image.planes.isEmpty) return;
    _video.encode(image.planes.first.bytes, now);
  }

  /// Clockwise degrees that turn the camera's picture upright for viewers.
  int _uprightRotation() {
    final device = switch (_controller?.value.deviceOrientation) {
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
      _ => 0,
    };
    return _lensFront ? (_sensor + device) % 360 : (_sensor - device + 360) % 360;
  }

  void _sendStart() {
    if (_encoderReady) _repo.camStart(width: _width, height: _height, rotation: _rotation);
  }

  void _onEncoded(EncodedPiece piece) {
    if (_encoderReady && _controller != null) _repo.camFrame(piece.key, piece.data);
  }

  void _failed() {
    unawaited(stopMine());
    _notice(CameraNotice.failed);
  }

  void _notice(CameraNotice n) {
    if (!isClosed) emit(state.copyWith(notice: n));
  }

  // ---- other cameras ---------------------------------------------------------

  void _onEvent(CameraEvent e) {
    if (isClosed) return;
    switch (e.phase) {
      case CamPhase.list:
        final me = _repo.mySocketId;
        final items = [for (final c in e.cameras ?? const <RemoteCamera>[]) if (c.id != me && c.id.isNotEmpty) c];
        final ids = {for (final c in items) c.id};
        for (final old in state.cameras) {
          if (!ids.contains(old.id)) _drop(old.id);
        }
        final kept = {for (final c in state.cameras) c.id: c};
        emit(
          state.copyWith(
            allowed: e.enabled,
            max: e.max,
            cameras: [for (final c in items) kept[c.id] ?? _tile(c)],
            hidden: state.hidden.intersection(ids),
            floating: {
              for (final f in state.floating.entries)
                if (ids.contains(f.key)) f.key: f.value,
            },
          ),
        );
        for (final c in state.visible) {
          unawaited(_ensureDecoder(c.id));
        }
        _watch();
        if (!e.enabled && (state.myOn || state.starting)) {
          unawaited(stopMine());
        } else if (state.myOn) {
          // After a reconnect the server forgot my camera.
          _sendStart();
        }
      case CamPhase.start:
        final cam = e.camera;
        if (cam == null || cam.id.isEmpty || cam.id == _repo.mySocketId) return;
        final i = state.cameras.indexWhere((c) => c.id == cam.id);
        if (i < 0) {
          emit(state.copyWith(cameras: [...state.cameras, _tile(cam)]));
        } else {
          final old = state.cameras[i];
          final resized = old.width != cam.width || old.height != cam.height;
          if (resized) _drop(cam.id);
          final list = [...state.cameras];
          list[i] = old.copyWith(
            name: cam.name,
            width: cam.width,
            height: cam.height,
            rotation: cam.rotation,
            clearTexture: resized,
          );
          emit(state.copyWith(cameras: list));
        }
        if (!state.hidden.contains(cam.id)) unawaited(_ensureDecoder(cam.id));
        _watch();
      case CamPhase.end:
        _drop(e.id);
        emit(
          state.copyWith(
            cameras: [for (final c in state.cameras) if (c.id != e.id) c],
            hidden: {...state.hidden}..remove(e.id),
            floating: {...state.floating}..remove(e.id),
            clearBig: state.big == e.id,
          ),
        );
        _watch();
      case CamPhase.frame:
        final data = e.data;
        if (data != null) unawaited(_decode(e.id, data, e.key));
      case CamPhase.key:
        _video.requestKey();
      case CamPhase.full:
        unawaited(stopMine());
        _notice(CameraNotice.full);
      case CamPhase.off:
        unawaited(stopMine());
        _notice(CameraNotice.off);
    }
  }

  /// Native decoder name: unique per room screen, so two open rooms never
  /// share (and break) one decoder.
  String _nid(String id) => '${identityHashCode(this)}:$id';

  CameraTile _tile(RemoteCamera c) =>
      CameraTile(id: c.id, name: c.name, width: c.width, height: c.height, rotation: c.rotation);

  void _watch() => _repo.camWatch([for (final c in state.visible) c.id]);

  Future<void> _ensureDecoder(String id) async {
    final tile = state.cameras.where((c) => c.id == id).firstOrNull;
    if (tile == null || tile.textureId != null) return;
    final texture = await _video.createDecoder(_nid(id), width: tile.width, height: tile.height);
    if (isClosed || texture == null) return;
    final now = state.cameras.where((c) => c.id == id).firstOrNull;
    if (now == null || state.hidden.contains(id)) {
      await _video.disposeDecoder(_nid(id));
      return;
    }
    emit(
      state.copyWith(cameras: [for (final c in state.cameras) c.id == id ? c.copyWith(textureId: texture) : c]),
    );
    _askKey(id);
  }

  Future<void> _decode(String id, Uint8List data, bool key) async {
    final tile = state.cameras.where((c) => c.id == id).firstOrNull;
    if (tile?.textureId == null) return;
    final busy = _inFlight[id] ?? 0;
    if (busy >= 3 && !key) {
      _askKey(id);
      return;
    }
    _inFlight[id] = busy + 1;
    final needKey = await _video.decode(_nid(id), data, key);
    _inFlight[id] = (_inFlight[id] ?? 1) - 1;
    if (needKey) _askKey(id);
  }

  /// Asks a camera for a key frame, at most once a second.
  void _askKey(String id) {
    final now = _clock.elapsedMilliseconds;
    if (now - (_keyAskedAt[id] ?? -100000) < 1000) return;
    _keyAskedAt[id] = now;
    _repo.camKey(id);
  }

  void _drop(String id) {
    _inFlight.remove(id);
    _keyAskedAt.remove(id);
    unawaited(_video.disposeDecoder(_nid(id)));
  }

  // ---- what I see ------------------------------------------------------------

  /// Hide a camera on my phone only; it stops sending to me.
  void hide(String id) {
    _drop(id);
    emit(
      state.copyWith(
        hidden: {...state.hidden, id},
        cameras: [for (final c in state.cameras) c.id == id ? c.copyWith(clearTexture: true) : c],
        floating: {...state.floating}..remove(id),
        clearBig: state.big == id,
      ),
    );
    _watch();
  }

  /// Show every hidden camera again.
  void showHidden() {
    final ids = state.hidden;
    emit(state.copyWith(hidden: const {}));
    for (final id in ids) {
      unawaited(_ensureDecoder(id));
    }
    _watch();
  }

  /// Double tap: show this camera big, or back to normal.
  void toggleBig(String id) => state.big == id ? emit(state.copyWith(clearBig: true)) : emit(state.copyWith(big: id));

  /// Dragged out of the group to [at] (fractions of the screen, 0..1).
  void float(String id, Offset at) => emit(
    state.copyWith(
      floating: {...state.floating, id: Offset(at.dx.clamp(0.0, 1.0), at.dy.clamp(0.0, 1.0))},
      clearBig: state.big == id,
    ),
  );

  /// Back into the group.
  void dock(String id) => emit(state.copyWith(floating: {...state.floating}..remove(id)));

  // ---- lifecycle -------------------------------------------------------------

  /// My camera was on when the screen locked / the app left the front.
  bool _resumeMine = false;

  /// Android closes the camera with the screen off, so mine stops then (voice
  /// keeps going) and turns back on by itself when the app is in front again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if ((lifecycle == AppLifecycleState.paused || lifecycle == AppLifecycleState.hidden) &&
        (state.myOn || state.starting)) {
      _resumeMine = true;
      unawaited(stopMine());
    } else if (lifecycle == AppLifecycleState.resumed && _resumeMine) {
      _resumeMine = false;
      if (!isClosed) unawaited(startMine());
    }
  }

  @override
  Future<void> close() async {
    WidgetsBinding.instance.removeObserver(this);
    await _sub?.cancel();
    await _encodedSub?.cancel();
    if (state.myOn) _repo.camEnd();
    await _releaseCamera();
    for (final c in state.cameras) {
      await _video.disposeDecoder(_nid(c.id));
    }
    return super.close();
  }
}
