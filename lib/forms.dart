import 'package:material_ui/material_ui.dart';

import 'invalid_data.dart';
import 'l10n/app_localizations.dart';
import 'l10n/texts.dart';

/// Returns why [create] fails, in words for the user, or null if it doesn't.
///
/// The rules are only in the models: each field tries to create one with its own
/// value and valid ones for the rest.
String? errorOf(BuildContext context, void Function() create) {
  try {
    create();
    return null;
  } on InvalidDataException catch (e) {
    return AppLocalizations.of(context).invalidData(e);
  }
}

/// Closes the form of [context], unless it is already closing: after a second
/// tap or the back button, another pop would close the list behind it.
void closeForm(BuildContext context) {
  if (context.mounted && ModalRoute.of(context)!.isCurrent) {
    Navigator.pop(context);
  }
}

/// Asks [question], with some [details] if needed, and returns whether the user
/// chose [action].
Future<bool> confirm(
  BuildContext context, {
  required String question,
  String? details,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(question),
        content: details == null ? null : Text(details),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(AppLocalizations.of(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
