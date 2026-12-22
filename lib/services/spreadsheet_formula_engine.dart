import 'dart:math' as math;

/// Pure-Dart Excel-compatible formula engine supporting cell references,
/// ranges, arithmetic, and common classroom functions:
/// SUM, AVERAGE/AVG, MIN, MAX, COUNT, IF, ROUND, ABS, SQRT, UPPER, LOWER, LEN.
class SpreadsheetFormulaEngine {
  SpreadsheetFormulaEngine._();

  static String colLabel(int index) {
    int n = index;
    final buf = StringBuffer();
    while (n >= 0) {
      buf.writeCharCode(65 + (n % 26));
      n = (n ~/ 26) - 1;
    }
    return buf.toString().split('').reversed.join();
  }

  static int colIndexFromLetters(String letters) {
    int result = 0;
    for (final code in letters.toUpperCase().codeUnits) {
      if (code < 65 || code > 90) return -1;
      result = result * 26 + (code - 64);
    }
    return result - 1;
  }

  static (int row, int col)? parseCellRef(String ref) {
    final m = RegExp(r'^\$?([A-Za-z]+)\$?(\d+)$').firstMatch(ref.trim());
    if (m == null) return null;
    final col = colIndexFromLetters(m.group(1)!);
    final row = int.tryParse(m.group(2)!) ?? 0;
    if (col < 0 || row < 1) return null;
    return (row - 1, col);
  }

  static String evaluateCell(
    List<List<String>> rows,
    int row,
    int col, {
    int depth = 0,
  }) {
    if (row < 0 || row >= rows.length || col < 0 || col >= rows[row].length) {
      return '';
    }
    final raw = rows[row][col];
    if (!raw.startsWith('=') || raw.length == 1) return raw;
    if (depth > 12) return '#REF!';
    try {
      final result = _evalExpr(rows, raw.substring(1).trim(), depth + 1);
      if (result is num) {
        if (result.isNaN || result.isInfinite) return '#DIV/0!';
        if (result == result.roundToDouble()) return result.round().toString();
        return double.parse(result.toStringAsFixed(4)).toString();
      }
      return result.toString();
    } catch (_) {
      return '#ERR!';
    }
  }

  static double? _toNum(dynamic v) {
    if (v is num) return v.toDouble();
    final s = v.toString().trim().replaceAll(',', '');
    if (s.isEmpty) return null;
    return double.tryParse(s);
  }

  static List<dynamic> _expandArgList(
    List<List<String>> rows,
    String argStr,
    int depth,
  ) {
    final out = <dynamic>[];
    for (final part in _splitTopLevelArgs(argStr)) {
      final p = part.trim();
      if (p.isEmpty) continue;
      if (p.contains(':') && !p.startsWith('"') && !p.contains('(')) {
        final pair = p.split(':');
        if (pair.length == 2) {
          final a = parseCellRef(pair[0]);
          final b = parseCellRef(pair[1]);
          if (a != null && b != null) {
            final r0 = math.min(a.$1, b.$1);
            final r1 = math.max(a.$1, b.$1);
            final c0 = math.min(a.$2, b.$2);
            final c1 = math.max(a.$2, b.$2);
            for (int r = r0; r <= r1; r++) {
              for (int c = c0; c <= c1; c++) {
                out.add(evaluateCell(rows, r, c, depth: depth));
              }
            }
            continue;
          }
        }
      }
      out.add(_evalExpr(rows, p, depth));
    }
    return out;
  }

  static List<String> _splitTopLevelArgs(String s) {
    final out = <String>[];
    final buf = StringBuffer();
    int paren = 0;
    bool inStr = false;
    for (int i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '"') {
        inStr = !inStr;
        buf.write(ch);
      } else if (!inStr && ch == '(') {
        paren++;
        buf.write(ch);
      } else if (!inStr && ch == ')') {
        paren--;
        buf.write(ch);
      } else if (!inStr && paren == 0 && ch == ',') {
        out.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    out.add(buf.toString());
    return out;
  }

  static dynamic _evalExpr(List<List<String>> rows, String expr, int depth) {
    final s = expr.trim();
    if (s.isEmpty) return '';

    // String literal
    if (s.startsWith('"') && s.endsWith('"') && s.length >= 2) {
      return s.substring(1, s.length - 1);
    }

    // Function call e.g. SUM(A1:A5)
    final fnMatch = RegExp(r'^([A-Za-z]+)\((.*)\)$').firstMatch(s);
    if (fnMatch != null && _isBalancedParens(fnMatch.group(2)!)) {
      final fn = fnMatch.group(1)!.toUpperCase();
      final argsRaw = fnMatch.group(2)!;
      final splitRaw = _splitTopLevelArgs(argsRaw);
      switch (fn) {
        case 'SUM':
          final vals = _expandArgList(rows, argsRaw, depth)
              .map(_toNum)
              .whereType<double>();
          return vals.fold<double>(0.0, (a, b) => a + b);
        case 'AVERAGE':
        case 'AVG':
          final vals = _expandArgList(rows, argsRaw, depth)
              .map(_toNum)
              .whereType<double>()
              .toList();
          if (vals.isEmpty) return 0.0;
          return vals.reduce((a, b) => a + b) / vals.length;
        case 'MIN':
          final vals = _expandArgList(rows, argsRaw, depth)
              .map(_toNum)
              .whereType<double>()
              .toList();
          return vals.isEmpty ? 0.0 : vals.reduce(math.min);
        case 'MAX':
          final vals = _expandArgList(rows, argsRaw, depth)
              .map(_toNum)
              .whereType<double>()
              .toList();
          return vals.isEmpty ? 0.0 : vals.reduce(math.max);
        case 'COUNT':
          return _expandArgList(rows, argsRaw, depth)
              .map(_toNum)
              .whereType<double>()
              .length
              .toDouble();
        case 'IF':
          if (splitRaw.length >= 3) {
            final cond = _evalCondition(rows, splitRaw[0], depth);
            return _evalExpr(rows, cond ? splitRaw[1] : splitRaw[2], depth);
          }
          return '#ERR!';
        case 'ROUND':
          if (splitRaw.isNotEmpty) {
            final n = _toNum(_evalExpr(rows, splitRaw[0], depth)) ?? 0.0;
            final digits = splitRaw.length > 1
                ? (_toNum(_evalExpr(rows, splitRaw[1], depth)) ?? 0).round()
                : 0;
            final factor = math.pow(10, digits.clamp(0, 8)).toDouble();
            return (n * factor).roundToDouble() / factor;
          }
          return 0.0;
        case 'ABS':
          return (_toNum(_evalExpr(rows, argsRaw, depth)) ?? 0.0).abs();
        case 'SQRT':
          final v = _toNum(_evalExpr(rows, argsRaw, depth)) ?? 0.0;
          return v < 0 ? double.nan : math.sqrt(v);
        case 'UPPER':
          return _evalExpr(rows, argsRaw, depth).toString().toUpperCase();
        case 'LOWER':
          return _evalExpr(rows, argsRaw, depth).toString().toLowerCase();
        case 'LEN':
          return _evalExpr(rows, argsRaw, depth).toString().length.toDouble();
      }
    }

    // Comparison operators handled at top level
    for (final op in ['>=', '<=', '<>', '!=', '>', '<', '=']) {
      final idx = _findTopLevelOp(s, op);
      if (idx > 0) {
        return _evalCondition(rows, s, depth) ? 'TRUE' : 'FALSE';
      }
    }

    // Single cell reference
    final ref = parseCellRef(s);
    if (ref != null) {
      return evaluateCell(rows, ref.$1, ref.$2, depth: depth);
    }

    // Numeric literal
    final numLit = double.tryParse(s);
    if (numLit != null) return numLit;

    // Arithmetic recursive descent
    final parser = _ArithParser(s, rows, depth);
    final res = parser.parseExpression();
    return res;
  }

  static bool _isBalancedParens(String s) {
    int d = 0;
    bool inStr = false;
    for (final ch in s.split('')) {
      if (ch == '"') inStr = !inStr;
      if (!inStr) {
        if (ch == '(') d++;
        if (ch == ')') {
          d--;
          if (d < 0) return false;
        }
      }
    }
    return d == 0;
  }

  static int _findTopLevelOp(String s, String op) {
    int paren = 0;
    bool inStr = false;
    for (int i = 0; i <= s.length - op.length; i++) {
      final ch = s[i];
      if (ch == '"') inStr = !inStr;
      if (inStr) continue;
      if (ch == '(') paren++;
      if (ch == ')') paren--;
      if (paren == 0 && s.startsWith(op, i)) return i;
    }
    return -1;
  }

  static bool _evalCondition(List<List<String>> rows, String raw, int depth) {
    for (final op in ['>=', '<=', '<>', '!=', '>', '<', '=']) {
      final idx = _findTopLevelOp(raw, op);
      if (idx > 0) {
        final left = _evalExpr(rows, raw.substring(0, idx), depth);
        final right = _evalExpr(rows, raw.substring(idx + op.length), depth);
        final ln = _toNum(left);
        final rn = _toNum(right);
        if (ln != null && rn != null) {
          switch (op) {
            case '>=':
              return ln >= rn;
            case '<=':
              return ln <= rn;
            case '>':
              return ln > rn;
            case '<':
              return ln < rn;
            case '=':
              return ln == rn;
            case '<>':
            case '!=':
              return ln != rn;
          }
        }
        final ls = left.toString().toLowerCase();
        final rs = right.toString().toLowerCase();
        switch (op) {
          case '=':
            return ls == rs;
          case '<>':
          case '!=':
            return ls != rs;
          case '>':
            return ls.compareTo(rs) > 0;
          case '<':
            return ls.compareTo(rs) < 0;
          case '>=':
            return ls.compareTo(rs) >= 0;
          case '<=':
            return ls.compareTo(rs) <= 0;
        }
      }
    }
    final v = _evalExpr(rows, raw, depth);
    final n = _toNum(v);
    if (n != null) return n != 0;
    return v.toString().toLowerCase() == 'true';
  }
}

class _ArithParser {
  final String input;
  final List<List<String>> rows;
  final int depth;
  int pos = 0;

  _ArithParser(this.input, this.rows, this.depth);

  void _skipWs() {
    while (pos < input.length && input[pos].trim().isEmpty) {
      pos++;
    }
  }

  double parseExpression() {
    double val = _parseTerm();
    while (true) {
      _skipWs();
      if (pos >= input.length) break;
      final ch = input[pos];
      if (ch == '+') {
        pos++;
        val += _parseTerm();
      } else if (ch == '-') {
        pos++;
        val -= _parseTerm();
      } else {
        break;
      }
    }
    return val;
  }

  double _parseTerm() {
    double val = _parsePower();
    while (true) {
      _skipWs();
      if (pos >= input.length) break;
      final ch = input[pos];
      if (ch == '*') {
        pos++;
        val *= _parsePower();
      } else if (ch == '/') {
        pos++;
        final rhs = _parsePower();
        val = rhs == 0 ? double.nan : val / rhs;
      } else {
        break;
      }
    }
    return val;
  }

  double _parsePower() {
    double val = _parsePrimary();
    _skipWs();
    if (pos < input.length && input[pos] == '^') {
      pos++;
      val = math.pow(val, _parsePower()).toDouble();
    }
    return val;
  }

  double _parsePrimary() {
    _skipWs();
    if (pos >= input.length) return 0;
    if (input[pos] == '-') {
      pos++;
      return -_parsePrimary();
    }
    if (input[pos] == '+') {
      pos++;
      return _parsePrimary();
    }
    if (input[pos] == '(') {
      pos++;
      final v = parseExpression();
      _skipWs();
      if (pos < input.length && input[pos] == ')') pos++;
      return v;
    }

    final start = pos;
    while (pos < input.length &&
        !'+-*/^() '.contains(input[pos])) {
      pos++;
    }
    final tok = input.substring(start, pos);
    if (tok.isEmpty) return 0;
    final ref = SpreadsheetFormulaEngine.parseCellRef(tok);
    if (ref != null) {
      final ev = SpreadsheetFormulaEngine.evaluateCell(
        rows,
        ref.$1,
        ref.$2,
        depth: depth,
      );
      return double.tryParse(ev.replaceAll(',', '')) ?? 0;
    }
    return double.tryParse(tok) ?? 0;
  }
}
