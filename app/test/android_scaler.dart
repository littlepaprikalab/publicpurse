// Android (14 and up) doesn't scale text by one factor: small type grows the most, and big
// type grows much less, so at its 200% setting a 14 pt label nearly doubles while 100 pt
// text isn't scaled at all. Flutter passes that curve straight through (SystemTextScaler).
// This one follows Android's own table for 200%, so tests can lay screens out the way an
// Android phone at its largest font setting would.
import 'package:flutter/painting.dart';

class AndroidLikeScaler extends TextScaler {
  const AndroidLikeScaler();

  // Font size -> size on screen, between the points it's a straight line.
  static const _from = [8.0, 10.0, 12.0, 14.0, 18.0, 20.0, 24.0, 30.0, 100.0];
  static const _to = [16.0, 20.0, 24.0, 26.0, 30.0, 34.0, 36.0, 38.0, 100.0];

  @override
  double scale(double fontSize) {
    if (fontSize <= _from.first) return fontSize * _to.first / _from.first;
    if (fontSize >= _from.last) return fontSize;
    var i = 1;
    while (_from[i] < fontSize) {
      i++;
    }
    final f = (fontSize - _from[i - 1]) / (_from[i] - _from[i - 1]);
    return _to[i - 1] + (_to[i] - _to[i - 1]) * f;
  }

  @override
  double get textScaleFactor => 2;

  @override
  bool operator ==(Object other) => other is AndroidLikeScaler;

  @override
  int get hashCode => (AndroidLikeScaler).hashCode;
}
