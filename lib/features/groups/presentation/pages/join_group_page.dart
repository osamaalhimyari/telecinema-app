import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/status_view.dart';
import '/injections/injection.dart';
import '/routes/routes_names.dart';
import '../bloc/groups_cubit.dart';

/// Opened from an invite link (`/join/<code>`): joins the group, then replaces
/// itself with the group page. Shows the error when the code is invalid.
class JoinGroupPage extends StatefulWidget {
  const JoinGroupPage({super.key, required this.code});

  final String code;

  @override
  State<JoinGroupPage> createState() => _JoinGroupPageState();
}

class _JoinGroupPageState extends State<JoinGroupPage> {
  String? _errorKey;

  @override
  void initState() {
    super.initState();
    _join();
  }

  Future<void> _join() async {
    setState(() => _errorKey = null);
    try {
      final id = await sl<GroupsCubit>().join(widget.code);
      if (!mounted) return;
      context.pushReplacementNamed(RoutesNames.group, pathParameters: {'id': '$id'});
    } on ServerException catch (e) {
      if (mounted) setState(() => _errorKey = e.message);
    } catch (_) {
      if (mounted) setState(() => _errorKey = TranslationKeys.errorUnknown);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _errorKey;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(TranslationKeys.joinGroup))),
      body: error == null
          ? const Center(child: CircularProgressIndicator())
          : StatusView(
              icon: Icons.link_off_rounded,
              title: context.tr(error),
              actionLabel: context.tr(TranslationKeys.retry),
              onAction: _join,
            ),
    );
  }
}
