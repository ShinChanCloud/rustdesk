import 'package:flutter_hbb/mobile/phone_paste.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('typed text is not taken for a paste', () {
    for (final t in ['', 'a', '\n', '今日は', '234', '𠮷野家', 'あ' * 40]) {
      expect(looksPasted(t), false, reason: t);
    }
  });
  test('long text and text with line breaks is a paste', () {
    for (final t in ['a\nb', '\n\n', 'あ' * 41]) {
      expect(looksPasted(t), true, reason: t);
    }
  });
  test('line breaks fit the PC', () {
    expect(toPeerLineBreaks('a\nb\r\nc\rd', windows: true), 'a\r\nb\r\nc\r\nd');
    expect(toPeerLineBreaks('a\nb\r\nc\rd', windows: false), 'a\nb\nc\nd');
  });

  late List<String> log;
  late bool allowed, alive;
  // Built inside each test, so its timers run on the clock of that test.
  PhonePaste make() => PhonePaste(
        clipboardAllowed: () => allowed,
        sendClipboard: (t) =>
            t == 'bad' ? throw StateError(t) : log.add('clip $t'),
        pressPaste: () => log.add('ctrl+v'),
        typeText: (t) => log.add('type $t'),
        alive: () => alive,
      );
  setUp(() {
    log = [];
    allowed = alive = true;
  });

  testWidgets('the text is sent before the paste key', (tester) async {
    final paste = make();
    paste.paste('こんにちは', windows: true);
    await tester.pump();
    expect(log, ['clip こんにちは']);
    await tester.pump(kPhonePasteDelay);
    expect(log, ['clip こんにちは', 'ctrl+v']);
    await tester.pump(kPhonePasteDelay);
  });
  testWidgets('two quick pastes do not overwrite each other', (tester) async {
    final paste = make();
    paste.paste('1', windows: true);
    paste.paste('2', windows: true);
    for (var i = 0; i < 6; i++) {
      await tester.pump(kPhonePasteDelay);
    }
    expect(log, ['clip 1', 'ctrl+v', 'clip 2', 'ctrl+v']);
  });
  testWidgets('types when the PC refuses the clipboard', (tester) async {
    final paste = make();
    allowed = false;
    await paste.paste('abc', windows: true);
    expect(log, ['type abc']);
  });
  testWidgets('no paste key after the session is closed', (tester) async {
    final paste = make();
    paste.paste('abc', windows: true);
    await tester.pump();
    alive = false;
    await tester.pump(kPhonePasteDelay);
    expect(log, ['clip abc']);
  });
  testWidgets('empty text does nothing', (tester) async {
    final paste = make();
    await paste.paste('', windows: true);
    expect(log, isEmpty);
  });
  testWidgets('a failed paste does not block the next one', (tester) async {
    final paste = make();
    paste.paste('bad', windows: true);
    paste.paste('ok', windows: true);
    for (var i = 0; i < 4; i++) {
      await tester.pump(kPhonePasteDelay);
    }
    expect(log, ['clip ok', 'ctrl+v']);
  });
}
