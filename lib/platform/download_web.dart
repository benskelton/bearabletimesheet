import 'dart:convert';

import 'package:web/web.dart' as web;

void downloadCsv(String csv, String name) {
  final content = base64Encode(utf8.encode(csv));
  final a = web.document.createElement('a') as web.HTMLAnchorElement;
  a.href = 'data:text/csv;base64,$content';
  a.download = name;
  a.click();
}
