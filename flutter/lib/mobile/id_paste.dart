import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Marks people cannot see. Copied text (chat, contacts, web pages) often carries
// them, and one is enough to make an address unreachable.
final _invisible = RegExp(
    '[\u0000-\u0008\u000e-\u001f\u007f\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]');
final _spaces = RegExp(r'\s+');
final _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}(:\d{1,5})?$');

/// Turns copied text into what belongs in the remote ID field, or '' when
/// nothing usable was copied.
///
/// - only the first line that has text is used
/// - full-width letters and digits become half-width
/// - an IPv4 address next to other words ("MINI3 100.64.0.1") is picked out
String idFromCopiedText(String? text) {
  if (text == null) return '';
  for (final raw in text.split(RegExp(r'[\r\n]+'))) {
    final line = String.fromCharCodes(raw.runes.map((c) =>
            // U+FF01..U+FF5E are the full-width forms of '!'..'~'.
            c >= 0xff01 && c <= 0xff5e ? c - 0xfee0 : c))
        .replaceAll(_invisible, '')
        .trim();
    if (line.isEmpty) continue;
    final words = line.split(_spaces);
    if (words.length > 1) {
      for (final word in words) {
        if (_ipv4.hasMatch(word)) return word;
      }
    }
    return line;
  }
  return '';
}

/// The paste button of the remote ID field.
class IdPasteButton extends StatelessWidget {
  final String tooltip;
  final Color color;
  final ValueChanged<String> onPaste;
  final VoidCallback onEmpty;

  const IdPasteButton({
    Key? key,
    required this.tooltip,
    required this.color,
    required this.onPaste,
    required this.onEmpty,
  }) : super(key: key);

  Future<void> _paste() async {
    String id = '';
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      id = idFromCopiedText(data?.text);
    } catch (e) {
      debugPrint('Failed to read the clipboard: $e');
    }
    id.isEmpty ? onEmpty() : onPaste(id);
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        // 44 is the smallest comfortable touch target on iPhone; the default
        // 48 would take more width from the address.
        constraints: const BoxConstraints.tightFor(width: 44, height: 48),
        padding: EdgeInsets.zero,
        icon: Icon(Icons.content_paste, color: color),
        onPressed: _paste,
      );
}
