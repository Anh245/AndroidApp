import 'package:flutter/services.dart';

Future<bool> saveExport(String filename, String content) async {
  return await const MethodChannel('expense_manager/files').invokeMethod<bool>(
        'saveCsv',
        {'filename': filename, 'content': content},
      ) ??
      false;
}
