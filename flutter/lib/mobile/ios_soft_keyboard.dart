import 'package:flutter/widgets.dart';

/// 相手の PC に送る変更: [backspaces] 回消してから [text] を入れる。
class SoftKeyboardEdit {
  final int backspaces;
  final String text;
  const SoftKeyboardEdit(this.backspaces, this.text);
}

// 数字で始まる、数字と区切りだけの並び（1,234.5 / 12:30 / 2026-12-24 など。全角も）。
final _numeric = RegExp(r'^[0-9０-９][0-9０-９.,:/+\-．，：／＋－]*$');

bool _isLowSurrogate(int c) => (c & 0xFC00) == 0xDC00;

/// RustDeskKai: iPhone のソフトキーボードの入力を、相手に送る変更に直す。
///
/// [sent] は相手にもう送った文字。確定前の文字（変換中）は送らずに待ち、null を返す。
/// 数字だけは変換が要らないので、確定前でも打つそばから送る。
/// 確定で別の文字に変わったときは、送った分を消して入れ直す。
SoftKeyboardEdit? iosSoftKeyboardEdit(String sent, TextEditingValue value) {
  if (value.isComposingRangeValid &&
      !value.composing.isCollapsed &&
      !_numeric.hasMatch(value.composing.textInside(value.text))) {
    return null;
  }
  final text = value.text;
  var common = 0;
  while (common < sent.length &&
      common < text.length &&
      sent.codeUnitAt(common) == text.codeUnitAt(common)) {
    ++common;
  }
  // 絵文字などの 2 つ組の途中で切らない。
  if (common > 0 &&
      ((common < sent.length && _isLowSurrogate(sent.codeUnitAt(common))) ||
          (common < text.length && _isLowSurrogate(text.codeUnitAt(common))))) {
    --common;
  }
  return SoftKeyboardEdit(
      sent.substring(common).characters.length, text.substring(common));
}
