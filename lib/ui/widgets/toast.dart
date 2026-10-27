import 'package:flutter/material.dart';

/// Height of the chat composer currently on screen (0 when none), so
/// snackbars float above it instead of covering the message box.
final composerInset = ValueNotifier<double>(0);

void showToast(
  BuildContext context,
  String message, {
  SnackBarAction? action,
  Duration duration = const Duration(seconds: 3),
}) {
  final bottom = composerInset.value;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: action,
        duration: duration,
        margin: EdgeInsets.fromLTRB(16, 0, 16, bottom > 0 ? bottom + 8 : 16),
      ),
    );
}
