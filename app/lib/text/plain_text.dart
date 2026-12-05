/// [name] as plain text for a line of its own: control and bidirectional
/// characters dropped (a name is anyone's text, and shouldn't reorder or
/// hide what's around it), line breaks and tabs as spaces.
String plainName(String name) => String.fromCharCodes([
  for (final r in name.trim().runes)
    if (r == 0x0A || r == 0x09 || r == 0x2028 || r == 0x2029)
      0x20
    else if (!(r < 0x20 ||
        (r >= 0x7F && r <= 0x9F) ||
        (r >= 0x200B && r <= 0x200F) ||
        (r >= 0x202A && r <= 0x202E) ||
        (r >= 0x2060 && r <= 0x2069) ||
        r == 0x061C ||
        r == 0xFEFF))
      r,
]);

/// [all] joined as a sentence lists them: "a", "a and b", "a, b and c".
String andList(Iterable<String> all) {
  final l = all.toList();
  if (l.length < 2) return l.join();
  return '${l.take(l.length - 1).join(', ')} and ${l.last}';
}

/// [n] and [word], the word plural but for one: "1 file", "3 files".
String counted(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

/// [s] with its first letter a capital: "idle" as "Idle".
String capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
