import 'dart:async';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../domain/moby.dart';

/// Gemini through Firebase AI Logic (the free Gemini Developer API). The phone
/// calls Google directly — nothing runs on the app's own server.
///
/// It works once Firebase AI Logic is switched on for the Firebase project
/// (console → AI Logic → Get started → Gemini Developer API). Until then every
/// call fails with [MobyFailureKind.notSetUp].
class FirebaseAiTextClient implements AiTextClient {
  FirebaseAiTextClient({this.model = defaultModel});

  /// The model used when the build does not name one. Override without a code
  /// change: `--dart-define=TC_AI_MODEL=<model name>`.
  static const defaultModel = String.fromEnvironment('TC_AI_MODEL', defaultValue: 'gemini-3.5-flash-lite');

  final String model;

  static const _timeout = Duration(seconds: 30);

  @override
  Future<String> generate({required String system, required String prompt, bool json = false}) async {
    try {
      if (Firebase.apps.isEmpty) throw const MobyFailure(MobyFailureKind.notSetUp, 'Firebase did not start');
      final ai = FirebaseAI.googleAI().generativeModel(
        model: model,
        systemInstruction: Content.system(system),
        // Google's own filters on top of Moby's rules. Medium: a plot about
        // crime or violence can still be talked about.
        safetySettings: [
          for (final category in const [
            HarmCategory.harassment,
            HarmCategory.hateSpeech,
            HarmCategory.sexuallyExplicit,
            HarmCategory.dangerousContent,
          ])
            SafetySetting(category, HarmBlockThreshold.medium, null),
        ],
        generationConfig: GenerationConfig(
          temperature: json ? 0.2 : 0.6,
          maxOutputTokens: json ? 600 : 300,
          responseMimeType: json ? 'application/json' : null,
        ),
      );
      final response = await ai.generateContent([Content.text(prompt)]).timeout(_timeout);
      final text = response.text?.trim() ?? '';
      if (text.isEmpty) throw const MobyFailure(MobyFailureKind.failed, 'empty answer');
      return text;
    } on MobyFailure {
      rethrow;
    } on QuotaExceeded catch (e) {
      if (kDebugMode) debugPrint('Moby: the AI call failed (QuotaExceeded): ${e.message}');
      throw MobyFailure(MobyFailureKind.busy, e.message);
    } on ServiceApiNotEnabled catch (e) {
      if (kDebugMode) debugPrint('Moby: the AI call failed (ServiceApiNotEnabled): ${e.message}');
      throw MobyFailure(MobyFailureKind.notSetUp, e.message);
    } on InvalidApiKey catch (e) {
      if (kDebugMode) debugPrint('Moby: the AI call failed (InvalidApiKey): ${e.message}');
      throw MobyFailure(MobyFailureKind.notSetUp, e.message);
    } on TimeoutException {
      throw const MobyFailure(MobyFailureKind.failed, 'timed out');
    } catch (e) {
      final text = '$e';
      if (kDebugMode) debugPrint('Moby: the AI call failed (${e.runtimeType}): $text');
      throw MobyFailure(classify(text), text);
    }
  }

  /// Reads Google's own words for a failed call: not switched on / no access /
  /// unknown model, over the free limit, or anything else.
  static MobyFailureKind classify(String error) {
    final quota = RegExp(r'quota|resource[ _]exhausted|rate limit|\b429\b', caseSensitive: false);
    final setUp = RegExp(
      r'permission[ _]denied|not (been )?(enabled|found|supported)|is disabled|API key|unauthenticated|\b40[134]\b',
      caseSensitive: false,
    );
    if (quota.hasMatch(error)) return MobyFailureKind.busy;
    if (setUp.hasMatch(error)) return MobyFailureKind.notSetUp;
    return MobyFailureKind.failed;
  }
}
