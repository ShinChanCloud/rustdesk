import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/id_paste.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cases = <String?, String>{
    null: '',
    '': '',
    ' \n\t\r\n\u3000': '',
    '\u200b\ufeff': '',
    '100.64.0.1': '100.64.0.1',
    '  100.64.0.1\r\n': '100.64.0.1',
    '\n\n100.64.0.1\nsecond line': '100.64.0.1',
    '\u202a100.64.0.1\u202c': '100.64.0.1',
    '100.64\u200b.0.1': '100.64.0.1',
    '１００．６４．０．１': '100.64.0.1',
    'MINI3 100.64.0.1': '100.64.0.1',
    'MINI3\u3000100.64.0.1:21118 home': '100.64.0.1:21118',
    '123 456 789': '123 456 789',
    'ss-mini': 'ss-mini',
    '123456789@example.com?key=aB+c/D=': '123456789@example.com?key=aB+c/D=',
  };
  cases.forEach((text, id) {
    test('copied ${text?.runes.map((c) => c.toRadixString(16)).join(' ')}',
        () => expect(idFromCopiedText(text), id));
  });

  Future<List<String>> tap(WidgetTester tester, Object? clipboard) async {
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.getData') return null;
      if (clipboard is Exception) throw clipboard;
      return clipboard == null ? null : {'text': clipboard};
    });
    final log = <String>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: IdPasteButton(
                tooltip: 'Paste',
                color: Colors.grey,
                onPaste: (id) => log.add('paste $id'),
                onEmpty: () => log.add('empty')))));
    await tester.tap(find.byType(IdPasteButton));
    await tester.pumpAndSettle();
    return log;
  }

  testWidgets('pastes the copied address', (tester) async {
    expect(await tap(tester, ' 100.64.0.1\n'), ['paste 100.64.0.1']);
  });
  testWidgets('says so when nothing was copied', (tester) async {
    expect(await tap(tester, null), ['empty']);
  });
  testWidgets('a refused clipboard does not crash', (tester) async {
    expect(await tap(tester, PlatformException(code: 'denied')), ['empty']);
  });
}
