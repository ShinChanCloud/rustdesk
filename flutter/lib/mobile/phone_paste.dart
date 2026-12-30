import 'dart:async';

import 'package:flutter/foundation.dart';

/// How long the controlled PC gets to store the text before it is told to paste.
/// It stores the text on another thread, so a paste sent right behind it could
/// still insert what was copied there before.
const kPhonePasteDelay = Duration(milliseconds: 400);

/// Longest text one keyboard conversion is expected to commit at once.
const _maxTyped = 40;

/// Whether text that arrived in one piece from the phone keyboard was pasted
/// rather than typed. Typed line breaks arrive alone.
bool looksPasted(String text) =>
    text.runes.length > _maxTyped || (text.length > 1 && text.contains('\n'));

/// The line breaks the controlled PC expects.
String toPeerLineBreaks(String text, {required bool windows}) {
  final lf = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  return windows ? lf.replaceAll('\n', '\r\n') : lf;
}

/// Pastes text copied on the phone into the controlled PC.
///
/// The text goes to the clipboard of the PC first and is then pasted there in
/// one step. Typing it instead loses line breaks, and some apps drop characters.
/// Typing is kept for a PC that does not accept the clipboard.
class PhonePaste {
  final bool Function() clipboardAllowed;
  final void Function(String text) sendClipboard;
  final void Function() pressPaste;
  final void Function(String text) typeText;
  final bool Function() alive;

  PhonePaste({
    required this.clipboardAllowed,
    required this.sendClipboard,
    required this.pressPaste,
    required this.typeText,
    required this.alive,
  });

  Future<void> _last = Future.value();

  /// Pastes run one after another: a second text sent during the wait would
  /// replace the first one before it was pasted.
  Future<void> paste(String text, {required bool windows}) {
    if (text.isEmpty) return _last;
    return _last = _last.then((_) async {
      if (!alive()) return;
      if (!clipboardAllowed()) {
        typeText(text);
        return;
      }
      sendClipboard(toPeerLineBreaks(text, windows: windows));
      await Future.delayed(kPhonePasteDelay);
      if (!alive()) return;
      pressPaste();
      // The app on the PC reads its clipboard after the key press.
      await Future.delayed(kPhonePasteDelay);
    }).catchError((Object e) {
      // One failure must not block the pastes that follow.
      debugPrint('Failed to paste: $e');
    });
  }
}
