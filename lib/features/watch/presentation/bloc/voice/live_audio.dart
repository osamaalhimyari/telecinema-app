import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

/// Pure-Dart building blocks of live talk (no Flutter / plugin imports, so
/// they can be exercised in a plain Dart script).
///
/// Wire format (same as the website): PCM signed 16-bit little-endian, mono,
/// 16 kHz; one frame = 640 samples = 1280 bytes = 40 ms.
const int kLiveSampleRate = 16000;
const int kLiveFrameSamples = 640;
const int kLiveFrameBytes = kLiveFrameSamples * 2;
const int kLiveFrameMs = 40;

/// Re-chunks an arbitrary PCM byte stream (the recorder's chunk sizes are
/// platform-defined) into exact 1280-byte frames. Each returned frame is a
/// fresh [Uint8List] (safe to hand to the socket).
class LiveFrameChunker {
  final Uint8List _carry = Uint8List(kLiveFrameBytes);
  int _carryLen = 0;

  List<Uint8List> add(List<int> chunk) {
    final out = <Uint8List>[];
    var i = 0;
    while (i < chunk.length) {
      final take = math.min(kLiveFrameBytes - _carryLen, chunk.length - i);
      _carry.setRange(_carryLen, _carryLen + take, chunk, i);
      _carryLen += take;
      i += take;
      if (_carryLen == kLiveFrameBytes) {
        out.add(Uint8List.fromList(_carry));
        _carryLen = 0;
      }
    }
    return out;
  }

  void reset() => _carryLen = 0;
}

/// Root-mean-square level of a PCM16LE frame, in sample units (0..32768).
double pcmRms(Uint8List frame) {
  final bd = ByteData.sublistView(frame);
  final n = frame.lengthInBytes ~/ 2;
  if (n == 0) return 0;
  var sum = 0.0;
  for (var i = 0; i < n; i++) {
    final v = bd.getInt16(i * 2, Endian.little);
    sum += v * v;
  }
  return math.sqrt(sum / n);
}

/// Silence gate: frames keep flowing while the level is above [threshold];
/// once it stays below it for longer than [hangoverMs], frames stop (the mic
/// stays open). The first frame back above the threshold is sent immediately.
class SilenceGate {
  SilenceGate({this.threshold = 350, this.hangoverMs = 400});

  /// RMS in sample units. ~350 ≈ -40 dBFS: above the noise-suppressed floor,
  /// well below normal speech (AGC keeps speech at a few thousand).
  final double threshold;
  final int hangoverMs;

  int _quietMs = 0;
  Uint8List? _lastQuiet;

  /// True when [frame] should be sent.
  bool pass(Uint8List frame) {
    if (pcmRms(frame) >= threshold) {
      _quietMs = 0;
      return true;
    }
    _quietMs += kLiveFrameMs;
    return _quietMs <= hangoverMs;
  }

  /// The frames to send for [frame]: none while quiet; when voice returns,
  /// the quiet frame just before it too (so the first syllable is not cut).
  List<Uint8List> filter(Uint8List frame) {
    final wasClosed = _quietMs > hangoverMs;
    if (pass(frame)) {
      final lead = wasClosed ? _lastQuiet : null;
      _lastQuiet = null;
      return [if (lead != null) lead, frame];
    }
    _lastQuiet = frame;
    return const [];
  }

  void reset() {
    _quietMs = 0;
    _lastQuiet = null;
  }
}

/// Decodes PCM16LE bytes (any offset / alignment) into samples. A trailing odd
/// byte is ignored.
Int16List pcmFromBytes(List<int> bytes) {
  final u8 = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final bd = ByteData.sublistView(u8);
  final n = u8.lengthInBytes ~/ 2;
  final out = Int16List(n);
  for (var i = 0; i < n; i++) {
    out[i] = bd.getInt16(i * 2, Endian.little);
  }
  return out;
}

/// Per-speaker jitter buffer (same rules as the website's mixer).
///  - Playback starts once the cushion is buffered (180 ms at first), or
///    after waiting 250 ms so a short word still plays.
///  - Each time it runs dry the cushion grows by 60 ms (up to 400 ms); 8 s
///    without a gap shrinks it by 20 ms (down to 120 ms): low delay on a good
///    network, smooth voice on a jittery one.
///  - A backlog far over the cushion (a stall then a burst) drops the oldest
///    audio, keeping 100 ms above the cushion, so the talk stays live.
///  - 6 ms fades at every start and before running dry: no clicks.
class JitterBuffer {
  static const int _ms = kLiveSampleRate ~/ 1000;
  static const int minPrime = 120 * _ms;
  static const int maxPrime = 400 * _ms;
  static const int _fade = 6 * _ms;

  final ListQueue<Int16List> _chunks = ListQueue<Int16List>();
  int _headOffset = 0;
  int _buffered = 0;
  bool _primed = false;
  int _prime = 180 * _ms;
  int _waited = 0;
  int _calm = 0;
  int _fadeIn = _fade;

  int get buffered => _buffered;
  bool get primed => _primed;

  /// Current cushion, in samples.
  int get prime => _prime;

  void push(Int16List samples) {
    if (samples.isEmpty) return;
    _chunks.add(samples);
    _buffered += samples.length;
    if (_buffered > _prime + 450 * _ms) _drop(_buffered - (_prime + 100 * _ms));
  }

  void _drop(int count) {
    var left = count;
    while (left > 0 && _chunks.isNotEmpty) {
      final head = _chunks.first;
      final avail = head.length - _headOffset;
      if (avail <= left) {
        _chunks.removeFirst();
        _headOffset = 0;
        _buffered -= avail;
        left -= avail;
      } else {
        _headOffset += left;
        _buffered -= left;
        left = 0;
      }
    }
  }

  /// Adds up to `mix.length` samples into [mix]. Returns false (and adds
  /// nothing) while buffering. Running short mid-frame leaves the rest
  /// silent, grows the cushion and buffers up again.
  bool mixInto(Int32List mix) {
    if (!_primed) {
      if (_buffered == 0) {
        _waited = 0;
        return false;
      }
      _waited += mix.length;
      if (_buffered < _prime && _waited < 250 * _ms) return false;
      _primed = true;
      _waited = 0;
      _fadeIn = 0;
    }
    _calm += mix.length;
    if (_calm > 8000 * _ms && _prime > minPrime) {
      _prime -= 20 * _ms;
      _calm = 0;
    }
    var i = 0;
    while (i < mix.length && _chunks.isNotEmpty) {
      final head = _chunks.first;
      final take = math.min(head.length - _headOffset, mix.length - i);
      for (var k = 0; k < take; k++) {
        var g = 1.0;
        if (_fadeIn < _fade) g = ++_fadeIn / _fade;
        final left = _buffered - k;
        if (left < _fade) g = math.min(g, left / _fade);
        final v = head[_headOffset + k];
        mix[i + k] += g == 1.0 ? v : (v * g).round();
      }
      i += take;
      _headOffset += take;
      _buffered -= take;
      if (_headOffset >= head.length) {
        _chunks.removeFirst();
        _headOffset = 0;
      }
    }
    if (i < mix.length) {
      // Ran dry: a bigger cushion next time.
      _primed = false;
      _calm = 0;
      if (_prime < maxPrime) _prime = math.min(maxPrime, _prime + 60 * _ms);
    }
    return true;
  }

  void clear() {
    _chunks.clear();
    _headOffset = 0;
    _buffered = 0;
    _primed = false;
    _waited = 0;
  }
}

/// Mixes every live speaker (sum + clamp) into one mono stream, one 40 ms
/// frame at a time.
class LiveMixer {
  final Map<String, JitterBuffer> _buffers = {};

  bool get isEmpty => _buffers.isEmpty;
  bool get isNotEmpty => _buffers.isNotEmpty;
  Iterable<String> get ids => _buffers.keys;

  /// Registers a speaker (idempotent).
  void ensure(String id) => _buffers.putIfAbsent(id, JitterBuffer.new);

  void push(String id, Int16List samples) =>
      _buffers.putIfAbsent(id, JitterBuffer.new).push(samples);

  void remove(String id) => _buffers.remove(id);

  void retain(Set<String> keep) => _buffers.removeWhere((id, _) => !keep.contains(id));

  void clear() => _buffers.clear();

  final Int32List _acc = Int32List(kLiveFrameSamples);

  /// Voice volume (0..2), applied before the clamp.
  double gain = 1.0;

  /// Next mixed frame; silence when no speaker is primed.
  Int16List mixFrame() {
    _acc.fillRange(0, _acc.length, 0);
    for (final b in _buffers.values) {
      b.mixInto(_acc);
    }
    final out = Int16List(kLiveFrameSamples);
    final g = gain;
    for (var i = 0; i < out.length; i++) {
      final v = g == 1.0 ? _acc[i] : (_acc[i] * g).round();
      out[i] = v > 32767 ? 32767 : (v < -32768 ? -32768 : v);
    }
    return out;
  }
}
