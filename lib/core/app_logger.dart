import 'dart:convert';
import 'package:flutter/foundation.dart';

/// Structured, release-safe logger that emits JSON-formatted events only in debug/profile builds.
class AppLogger {
  static void log(String tag, String message, {Object? error}) {
    if (!kDebugMode) return;
    final payload = <String, dynamic>{
      'tag': tag,
      'msg': message,
      if (error != null) 'err': error.toString(),
    };
    debugPrint(jsonEncode(payload));
  }
}
