import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../domain/usecases/create_share_link_usecase.dart';
import 'share_copy_state.dart';

/// The room menu's "Share a copy" sheet: creates the copy link for [slug].
class ShareCopyCubit extends Cubit<ShareCopyState> {
  ShareCopyCubit(this._createLink, {required this.slug}) : super(const ShareCopyState());

  final CreateShareLinkUseCase _createLink;
  final String slug;

  Future<void> load() async {
    emit(const ShareCopyState());
    final result = await _createLink(slug);
    if (isClosed) return;
    result.fold(
      (f) => emit(ShareCopyState(status: ShareCopyStatus.failure, errorKey: f.message)),
      (link) => emit(ShareCopyState(status: ShareCopyStatus.ready, link: link)),
    );
  }
}
