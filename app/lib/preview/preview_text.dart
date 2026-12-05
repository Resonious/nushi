import 'dart:convert';

export 'package:nushi/preview/csv_cells.dart' show parseCsv;
export 'package:nushi/preview/csv_table.dart' show CsvTable;

/// [text] indented two spaces a level, when it is JSON; else as it is.
String prettyJson(String text) {
  try {
    return const JsonEncoder.withIndent('  ').convert(jsonDecode(text));
  } on FormatException {
    return text;
  }
}
