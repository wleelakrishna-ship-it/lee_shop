import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Counts the top-level arguments of every `jsonb_build_object(...)` call in a
/// SQL script, respecting nested parentheses, quoted strings and line comments.
List<_SqlCall> _jsonbBuildObjectCalls(String sql) {
  final RegExp pattern = RegExp(r'jsonb_build_object\s*\(');
  final List<_SqlCall> calls = <_SqlCall>[];
  for (final RegExpMatch match in pattern.allMatches(sql)) {
    int index = match.end;
    int depth = 1;
    int commas = 0;
    bool inString = false;
    while (index < sql.length && depth > 0) {
      final String char = sql[index];
      if (inString) {
        if (char == "'" && index + 1 < sql.length && sql[index + 1] == "'") {
          index += 2;
          continue;
        }
        if (char == "'") inString = false;
        index++;
        continue;
      }
      if (char == "'") {
        inString = true;
      } else if (char == '-' &&
          index + 1 < sql.length &&
          sql[index + 1] == '-') {
        while (index < sql.length && sql[index] != '\n') {
          index++;
        }
        continue;
      } else if (char == '(') {
        depth++;
      } else if (char == ')') {
        depth--;
      } else if (char == ',' && depth == 1) {
        commas++;
      }
      index++;
    }
    final int line = '\n'.allMatches(sql.substring(0, match.start)).length + 1;
    calls.add(_SqlCall(line: line, arguments: commas + 1));
  }
  return calls;
}

class _SqlCall {
  const _SqlCall({required this.line, required this.arguments});

  final int line;
  final int arguments;
}

String _normalizeNewlines(String value) =>
    value.replaceAll('\r\n', '\n').trim();

void main() {
  final List<String> scripts =
      Directory('supabase/manual')
          .listSync()
          .whereType<File>()
          .map((File file) => file.path.replaceAll('\\', '/'))
          .where((String path) => path.endsWith('.sql'))
          .toList()
        ..sort();

  test('manual SQL scripts are discoverable', () {
    expect(scripts, isNotEmpty);
  });

  for (final String path in scripts) {
    test('$path keeps jsonb_build_object within PostgreSQL argument limit', () {
      final String sql = File(path).readAsStringSync();
      final List<_SqlCall> calls = _jsonbBuildObjectCalls(sql);
      for (final _SqlCall call in calls) {
        expect(
          call.arguments,
          lessThanOrEqualTo(100),
          reason: '$path:${call.line} passes ${call.arguments} arguments',
        );
      }
    });
  }

  test('booking projection hotfix matches the Phase 3 setup function', () {
    final String phase3 = _normalizeNewlines(
      File('supabase/manual/work_hire_phase3_setup.sql').readAsStringSync(),
    );
    final String hotfix = _normalizeNewlines(
      File('supabase/manual/work_hire_booking_json_hotfix.sql')
          .readAsStringSync(),
    );
    final int functionStart = hotfix.indexOf(
      'create or replace function public._work_hire_booking_json',
    );
    expect(functionStart, greaterThanOrEqualTo(0));
    final String functionBody = hotfix.substring(functionStart).trim();
    expect(phase3, contains(functionBody));
    expect(functionBody, endsWith('from public, anon, authenticated;'));
  });
}
