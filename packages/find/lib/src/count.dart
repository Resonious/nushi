part of '../find.dart';

/// The find bar's count: nothing when nothing is [typed] (or nothing is
/// counted yet: the caller says so as not typed), "None" with no hits,
/// else the current hit's [number] (from 1) of the [total]; past a
/// ceiling ([more]) the total is a floor, its thousands set apart and a
/// "+" after it ("3 of 10,000+", "10001 of 20,000+"). [tail] follows any
/// count, "None" too (", file 2 of 5").
String countWords({
  required bool typed,
  required int number,
  required int total,
  bool more = false,
  String tail = '',
}) {
  if (!typed) return '';
  if (total == 0) return 'None$tail';
  return more
      ? '$number of ${_grouped(total)}+$tail'
      : '$number of $total$tail';
}

/// [n] with its thousands set apart, as the ceiling's words have it.
String _grouped(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
