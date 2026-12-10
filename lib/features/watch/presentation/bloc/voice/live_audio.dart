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

  /// True when [frame] should be sent.
  bool pass(Uint8List frame) {
    if (pcmRms(frame) >= threshold) {
      _quietMs = 0;
      return true;
    }
    _quietMs += kLiveFrameMs;
    return _quietMs <= hangoverMs;
  }

  void reset() => _quietMs = 0;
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

/// Per-speaker jitter buffer. Playback starts once [primeSamples] (~100 ms)
/// are queued; if the backlog grows past [maxSamples] (~300 ms) the oldest
/// audio is dropped back down to the prime level, so the talk stays live. An
/// underrun (gap) plays silence and re-primes.
class JitterBuffer {
  JitterBuffer({
    this.primeSamples = kLiveSampleRate * 100 ~/ 1000,
    this.maxSamples = kLiveSampleRate * 300 ~/ 1000,
  });

  final int primeSamples;
  final int maxSamples;

  final ListQueue<Int16List> _chunks = ListQueue<Int16List>();
  int _headOffset = 0;
  int _buffered = 0;
  bool _primed = false;

  int get buffered => _buffered;
  bool get primed => _primed;

  void push(Int16List samples) {
    if (samples.isEmpty) return;
    _chunks.add(samples);
    _buffered += samples.length;
    if (_buffered > maxSamples) _drop(_buffered - primeSamples);
    if (!_primed && _buffered >= primeSamples) _primed = true;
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
  /// nothing) while not primed. Running short mid-frame leaves the rest
  /// silent and re-primes.
  bool mixInto(Int32List mix) {
    if (!_primed) return false;
    var i = 0;
    while (i < mix.length && _chunks.isNotEmpty) {
      final head = _chunks.first;
      final take = math.min(head.length - _headOffset, mix.length - i);
      for (var k = 0; k < take; k++) {
        mix[i + k] += head[_headOffset + k];
      }
      i += take;
      _headOffset += take;
      _buffered -= take;
      if (_headOffset >= head.length) {
        _chunks.removeFirst();
        _headOffset = 0;
      }
    }
    if (i < mix.length) _primed = false; // underrun → re-prime
    return true;
  }

  void clear() {
    _chunks.clear();
    _headOffset = 0;
    _buffered = 0;
    _primed = false;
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

  /// Next mixed frame; silence when no speaker is primed.
  Int16List mixFrame() {
    _acc.fillRange(0, _acc.length, 0);
    for (final b in _buffers.values) {
      b.mixInto(_acc);
    }
    final out = Int16List(kLiveFrameSamples);
    for (var i = 0; i < out.length; i++) {
      final v = _acc[i];
      out[i] = v > 32767 ? 32767 : (v < -32768 ? -32768 : v);
    }
    return out;
  }
}
