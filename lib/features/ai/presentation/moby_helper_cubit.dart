import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/localization/translation_keys.dart';
import '../domain/moby.dart';
import '../domain/moby_actions.dart';

enum MobyHelperStatus { idle, asking, answered, failed }

class MobyHelperState {
  const MobyHelperState({this.status = MobyHelperStatus.idle, this.text, this.action, this.errorKey});

  final MobyHelperStatus status;

  /// Moby's answer.
  final String? text;

  /// An action Moby offers with the answer. Nothing runs until the user taps it.
  final MobyAction? action;

  final String? errorKey;
}

/// The helper sheet: one question to Moby, one answer, and at most one
/// offered action. It never runs an action itself.
class MobyHelperCubit extends Cubit<MobyHelperState> {
  MobyHelperCubit(this._moby, {MobyContext Function()? context})
    : _context = context,
      super(const MobyHelperState());

  final Moby _moby;

  /// Reads the page the user is on, at the moment they ask.
  final MobyContext Function()? _context;

  Future<void> ask(String question) async {
    final q = question.trim();
    if (q.isEmpty || state.status == MobyHelperStatus.asking) return;
    emit(const MobyHelperState(status: MobyHelperStatus.asking));
    try {
      final help = await _moby.help(q, context: _context?.call());
      if (isClosed) return;
      emit(MobyHelperState(status: MobyHelperStatus.answered, text: help.text, action: help.action));
    } on MobyFailure catch (f) {
      if (isClosed) return;
      emit(
        MobyHelperState(
          status: MobyHelperStatus.failed,
          errorKey: switch (f.kind) {
            MobyFailureKind.notSetUp => TranslationKeys.aiNotSetUp,
            MobyFailureKind.busy => TranslationKeys.aiBusy,
            MobyFailureKind.failed => TranslationKeys.aiFailed,
          },
        ),
      );
    }
  }
}
