/// Whether this phone can answer with its own built-in AI model.
enum OnDeviceAiStatus {
  /// Switched off in the admin settings (the default).
  off,

  /// This phone has no such model (most phones): the online model is used.
  unsupported,

  /// The phone can, and is getting the model (on Wi-Fi only).
  preparing,

  /// The model is on the phone: Moby answers with it first.
  ready,
}

/// The AI model built into some newer phones (Gemini Nano, through Google ML
/// Kit). Moby asks it first; when it has no usable answer the online model is
/// asked as before. Tests use a fake.
abstract class OnDeviceAi {
  Future<OnDeviceAiStatus> status();

  /// The model's answer, or null when it is off, not on this phone, failed,
  /// took too long, or did not answer in the form asked for ([json]). Never
  /// throws.
  Future<String?> tryGenerate({required String system, required String prompt, bool json = false});
}
