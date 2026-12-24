import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/ios_soft_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

final filler = '1' * 1024;

SoftKeyboardEdit? edit(String sent, String text,
        {int? caret, TextRange composing = TextRange.empty, bool hotkey = false}) =>
    iosSoftKeyboardEdit(
        sent,
        TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: caret ?? text.length),
            composing: composing),
        hotkey: hotkey);

/// 相手の PC の代わり。送られた変更を文字にする。
class Remote {
  String sent = filler;
  String screen = '';
  void onValue(TextEditingValue v) {
    if (v.text == sent) return;
    final e = iosSoftKeyboardEdit(sent, v);
    if (e == null) return;
    sent = v.text;
    final c = screen.characters;
    screen = c.take(c.length - e.backspaces).toString() + e.text;
  }
}

/// 公式 1.5.5 の処理の写し（不具合を再現するため）。
class OldRemote {
  String value = filler;
  String screen = '';
  void onChanged(TextEditingValue v) {
    final newValue = v.text;
    final oldValue = value;
    value = newValue;
    var i = newValue.lastIndexOf('1');
    var j = oldValue.lastIndexOf('1');
    if (i < j) j = i;
    final n = newValue.substring(j + 1), o = oldValue.substring(j + 1);
    var common = 0;
    while (common < o.length && common < n.length && n[common] == o[common]) {
      ++common;
    }
    final s = n.substring(common);
    if (v.isComposingRangeValid &&
        v.composing.end - v.composing.start > s.length) {
      value = oldValue;
      return;
    }
    screen = screen.substring(0, screen.length - (o.length - common)) + s;
  }
}

/// 本物の TextFormField に、iPhone と同じ形の通知（確定前の範囲つき）を流す。
Future<void> play(WidgetTester tester, List<(String, int)> steps,
    {Remote? remote, OldRemote? old}) async {
  final c = TextEditingController(text: filler);
  if (remote != null) c.addListener(() => remote.onValue(c.value));
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: TextFormField(
              controller: c,
              autofocus: true,
              maxLines: null,
              onChanged: old == null ? null : (_) => old.onChanged(c.value)))));
  await tester.pump();
  for (final (typed, composing) in steps) {
    final text = filler + typed;
    tester.testTextInput.updateEditingValue(TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
        composing: composing == 0
            ? TextRange.empty
            : TextRange(start: text.length - composing, end: text.length)));
    await tester.pump();
  }
}

void main() {
  // (打ったあとの全体, うち確定前の文字数)
  testWidgets('公式の不具合: 1 文字目だけ届き、確定しても残りが届かない', (t) async {
    final old = OldRemote();
    await play(t, [('２', 1), ('２３', 2), ('２３４', 3), ('２３４', 0)], old: old);
    expect(old.screen, '２');
  });

  final cases = <String, (List<(String, int)>, String)>{
    '全角の数字をそのまま確定': ([('２', 1), ('２３', 2), ('２３４', 3), ('２３４', 0)], '２３４'),
    '半角の数字をそのまま確定': ([('1', 1), ('11', 2), ('112', 3), ('112', 0)], '112'),
    '確定しなくても数字は届く': ([('1', 1), ('12', 2), ('120', 3)], '120'),
    '全角で打って半角の候補を選ぶ': ([('１', 1), ('１２', 2), ('12', 0)], '12'),
    '数字を漢数字の候補に変える': ([('1', 1), ('12', 2), ('十二', 0)], '十二'),
    '確定前に 1 文字消す': ([('1', 1), ('12', 2), ('1', 1), ('13', 2), ('13', 0)], '13'),
    '確定前に全部消す': ([('1', 1), ('', 0)], ''),
    '小数・桁区切り・時刻': ([('1', 1), ('1,', 2), ('1,2', 3), ('1,2.5', 5)], '1,2.5'),
    '確定した文字のあとに数字': ([('a', 0), ('a1', 1), ('a11', 2), ('a11', 0)], 'a11'),
    '数字と文字のまざり': ([('3', 1), ('3が', 2), ('3がつ', 3), ('3月', 0)], '3月'),
    'かなをそのまま確定': ([('か', 1), ('かん', 2), ('かん', 0)], 'かん'),
    'かなを漢字に変える': ([('か', 1), ('かん', 2), ('漢', 0)], '漢'),
    'かなは確定まで送らない': ([('か', 1), ('かん', 2)], ''),
    '英語の数字キー': ([('1', 0), ('11', 0), ('112', 0), ('11', 0), ('1', 0)], '1'),
    '前の文字の置き換え': ([('a', 0), ('a1', 0), ('1', 0)], '1'),
    '先に相手の文字を消してから数字を変換': ([('x', 0), ('', 0), ('１', 1), ('１２', 2), ('12', 0)], '12'),
    '絵文字を入れて消す': ([('😀', 0), ('😀😁', 0), ('😀', 0)], '😀'),
  };
  cases.forEach((name, c) => testWidgets(name, (t) async {
        final r = Remote();
        await play(t, c.$1, remote: r);
        expect(r.screen, c.$2);
      }));

  test('打つ前の文字がなくても、消すと Backspace が 1 回届く', () {
    final e = edit(filler, filler.substring(1))!;
    expect((e.backspaces, e.text), (1, ''));
  });

  test('詰めものが減ったあとでも、変換した数字が届く', () {
    final f = filler.substring(3);
    var e = edit('$f１２', '${f}12')!;
    expect((e.backspaces, e.text), (2, '12'));
    e = edit('${f}1', '$f一')!;
    expect((e.backspaces, e.text), (1, '一'));
  });

  test('Ctrl がオンなら、確定前の文字もすぐ送る', () {
    const range = TextRange(start: 1024, end: 1025);
    expect(edit(filler, '${filler}c', composing: range), isNull);
    final e = edit(filler, '${filler}c', composing: range, hotkey: true)!;
    expect((e.backspaces, e.text), (0, 'c'));
  });

  test('カーソルが詰めものの中にあっても、相手の文字を消さない', () {
    final at = filler.substring(24), rest = '1' * 24;
    var e = edit(filler, '${at}x$rest', caret: 1001)!;
    expect((e.backspaces, e.text), (0, 'x'));
    e = edit('${at}２３$rest', '${at}23$rest', caret: 1002)!;
    expect((e.backspaces, e.text), (2, '23'));
    e = edit(filler, filler.substring(1), caret: 999)!;
    expect((e.backspaces, e.text), (1, ''));
  });

  test('2 つ組の漢字は、半分ずつ消えても Backspace 1 回', () {
    final sent = '$filler𠮷';
    expect(edit(sent, sent.substring(0, sent.length - 1)), isNull);
    final e = edit(sent, filler)!;
    expect((e.backspaces, e.text), (1, ''));
  });
}
