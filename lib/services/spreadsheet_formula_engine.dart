import 'dart:math' as math;

/// Pure-Dart Excel-compatible formula engine supporting 40+ functions,
/// cross-sheet references (`Sheet2!A1`, `'Sales Q1'!A1:C5`), ranges,
/// comparisons, arithmetic precedence, string concatenation (`&`), and
/// number-format rendering.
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

  /// Parses `A1`, `$A$1`, or `Sheet2!$B$3`. Returns `(sheetName?, row0, col0)`.
  static ({String? sheet, int row, int col})? parseQualifiedRef(String ref) {
    final trimmed = ref.trim();
    String? sheet;
    String cellPart = trimmed;
    final bang = _findBangOutsideQuotes(trimmed);
    if (bang > 0) {
      sheet = trimmed.substring(0, bang).trim();
      if (sheet.startsWith("'") && sheet.endsWith("'") && sheet.length >= 2) {
        sheet = sheet.substring(1, sheet.length - 1).replaceAll("''", "'");
      }
      cellPart = trimmed.substring(bang + 1).trim();
    }
    final m = RegExp(r'^\$?([A-Za-z]+)\$?(\d+)$').firstMatch(cellPart);
    if (m == null) return null;
    final col = colIndexFromLetters(m.group(1)!);
    final row = int.tryParse(m.group(2)!) ?? 0;
    if (col < 0 || row < 1) return null;
    return (sheet: sheet, row: row - 1, col: col);
  }

  static (int row, int col)? parseCellRef(String ref) {
    final q = parseQualifiedRef(ref);
    if (q == null || q.sheet != null) return null;
    return (q.row, q.col);
  }

  static int _findBangOutsideQuotes(String s) {
    bool inQ = false;
    for (int i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == "'") inQ = !inQ;
      if (!inQ && ch == '!') return i;
    }
    return -1;
  }

  /// Backward-compatible single-sheet cell evaluation.
  static String evaluateCell(
    List<List<String>> rows,
    int row,
    int col, {
    int depth = 0,
  }) {
    return evaluateWorkbookCell(
      const {},
      '',
      rows,
      row,
      col,
      depth: depth,
    );
  }

  /// Full workbook-aware evaluation supporting cross-sheet references.
  static String evaluateWorkbookCell(
    Map<String, List<List<String>>> sheetsByName,
    String currentSheet,
    List<List<String>> currentRows,
    int row,
    int col, {
    int depth = 0,
  }) {
    if (row < 0 || row >= currentRows.length || col < 0 || col >= currentRows[row].length) {
      return '';
    }
    final raw = currentRows[row][col];
    if (!raw.startsWith('=') || raw.length == 1) return raw;
    if (depth > 14) return '#REF!';
    try {
      final ctx = _EvalCtx(sheetsByName, currentSheet, currentRows, depth + 1);
      final result = _evalExpr(ctx, raw.substring(1).trim());
      return _stringifyResult(result);
    } on _FormulaError catch (e) {
      return e.code;
    } catch (_) {
      return '#VALUE!';
    }
  }

  static String _stringifyResult(dynamic result) {
    if (result == null) return '';
    if (result is bool) return result ? 'TRUE' : 'FALSE';
    if (result is num) {
      if (result.isNaN || result.isInfinite) return '#DIV/0!';
      if (result == result.roundToDouble() && result.abs() < 1e15) {
        return result.round().toString();
      }
      return double.parse(result.toStringAsFixed(6)).toString();
    }
    return result.toString();
  }

  /// Formats a numeric value using common Excel number-format codes.
  static String formatWithNumFmt(String evaluated, String numFmtCode) {
    final code = numFmtCode.trim();
    if (code.isEmpty || code == 'General' || code == '@') return evaluated;
    final numVal = _toNum(evaluated);
    if (numVal == null) return evaluated;

    final lower = code.toLowerCase();
    // Percentage e.g. 0%, 0.00%
    if (code.contains('%')) {
      final dec = RegExp(r'\.(0+)').firstMatch(code)?.group(1)?.length ?? 0;
      return '${(numVal * 100).toStringAsFixed(dec)}%';
    }
    // Date formats (Excel serial date epoch 1899-12-30)
    if ((lower.contains('yy') || lower.contains('mm') || lower.contains('dd')) &&
        !lower.contains('#') &&
        numVal > 1 &&
        numVal < 100000) {
      final dt = DateTime(1899, 12, 30).add(Duration(days: numVal.round()));
      final y = dt.year.toString();
      final m = dt.month.toString().padLeft(2, '0');
      final d = dt.day.toString().padLeft(2, '0');
      if (lower.startsWith('dd')) return '$d/$m/$y';
      if (lower.startsWith('mm')) return '$m/$d/$y';
      return '$y-$m-$d';
    }
    // Currency symbols
    String prefix = '';
    if (code.contains('₹')) {
      prefix = '₹';
    } else if (code.contains('\$')) {
      prefix = '\$';
    } else if (code.contains('€')) {
      prefix = '€';
    } else if (code.contains('£')) {
      prefix = '£';
    }
    final dec = RegExp(r'\.([0#]+)').firstMatch(code)?.group(1)?.length ??
        (code.contains('.') ? 2 : 0);
    final useComma = code.contains(',');
    final fixed = numVal.abs().toStringAsFixed(dec);
    String body = fixed;
    if (useComma) {
      final parts = fixed.split('.');
      final intPart = parts[0].replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
        (m) => '${m[1]},',
      );
      body = parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
    }
    final sign = numVal < 0 ? '-' : '';
    return '$sign$prefix$body';
  }

  static double? _toNum(dynamic v) {
    if (v is num) return v.toDouble();
    if (v is bool) return v ? 1.0 : 0.0;
    final s = v.toString().trim().replaceAll(',', '');
    if (s.isEmpty) return null;
    if (s.endsWith('%')) {
      final n = double.tryParse(s.substring(0, s.length - 1).trim());
      return n == null ? null : n / 100.0;
    }
    final cleaned = s.replaceAll(RegExp(r'^[₹$€£]\s*'), '');
    return double.tryParse(cleaned);
  }

  static List<List<String>> _resolveSheetRows(_EvalCtx ctx, String? sheetName) {
    if (sheetName == null || sheetName.isEmpty) return ctx.currentRows;
    final exact = ctx.sheetsByName[sheetName];
    if (exact != null) return exact;
    final lower = sheetName.toLowerCase();
    for (final entry in ctx.sheetsByName.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    throw _FormulaError('#REF!');
  }

  static List<dynamic> _expandRange(_EvalCtx ctx, String rangeStr) {
    final parts = rangeStr.split(':');
    if (parts.length != 2) return const [];
    final a = parseQualifiedRef(parts[0]);
    final b = parseQualifiedRef(parts[1]);
    if (a == null || b == null) return const [];
    final sheetName = a.sheet ?? b.sheet;
    final targetRows = _resolveSheetRows(ctx, sheetName);
    final effectiveSheet = sheetName ?? ctx.currentSheet;
    final r0 = math.min(a.row, b.row);
    final r1 = math.max(a.row, b.row);
    final c0 = math.min(a.col, b.col);
    final c1 = math.max(a.col, b.col);
    final out = <dynamic>[];
    for (int r = r0; r <= r1; r++) {
      for (int c = c0; c <= c1; c++) {
        out.add(
          evaluateWorkbookCell(
            ctx.sheetsByName,
            effectiveSheet,
            targetRows,
            r,
            c,
            depth: ctx.depth,
          ),
        );
      }
    }
    return out;
  }

  static List<List<dynamic>> _expandMatrix(_EvalCtx ctx, String rangeStr) {
    final parts = rangeStr.split(':');
    if (parts.length != 2) return const [];
    final a = parseQualifiedRef(parts[0]);
    final b = parseQualifiedRef(parts[1]);
    if (a == null || b == null) return const [];
    final sheetName = a.sheet ?? b.sheet;
    final targetRows = _resolveSheetRows(ctx, sheetName);
    final effectiveSheet = sheetName ?? ctx.currentSheet;
    final r0 = math.min(a.row, b.row);
    final r1 = math.max(a.row, b.row);
    final c0 = math.min(a.col, b.col);
    final c1 = math.max(a.col, b.col);
    final matrix = <List<dynamic>>[];
    for (int r = r0; r <= r1; r++) {
      final rowVals = <dynamic>[];
      for (int c = c0; c <= c1; c++) {
        rowVals.add(
          evaluateWorkbookCell(
            ctx.sheetsByName,
            effectiveSheet,
            targetRows,
            r,
            c,
            depth: ctx.depth,
          ),
        );
      }
      matrix.add(rowVals);
    }
    return matrix;
  }

  static List<dynamic> _expandArgList(_EvalCtx ctx, String argStr) {
    final out = <dynamic>[];
    for (final part in _splitTopLevelArgs(argStr)) {
      final p = part.trim();
      if (p.isEmpty) continue;
      if (_isRangeLiteral(p)) {
        out.addAll(_expandRange(ctx, p));
      } else {
        out.add(_evalExpr(ctx, p));
      }
    }
    return out;
  }

  static bool _isRangeLiteral(String p) {
    if (p.startsWith('"') || !p.contains(':') || p.contains('(')) return false;
    final parts = p.split(':');
    if (parts.length != 2) return false;
    return parseQualifiedRef(parts[0]) != null &&
        parseQualifiedRef(parts[1]) != null;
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

  static bool _matchesCriteria(dynamic cellVal, String criteriaRaw) {
    final crit = criteriaRaw.trim();
    final strVal = cellVal.toString().trim();
    for (final op in const ['>=', '<=', '<>', '!=', '>', '<', '=']) {
      if (crit.startsWith(op)) {
        final rhsStr = crit.substring(op.length).trim();
        final ln = _toNum(strVal);
        final rn = _toNum(rhsStr);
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
        final ls = strVal.toLowerCase();
        final rs = rhsStr.toLowerCase();
        if (op == '=') return ls == rs;
        if (op == '<>' || op == '!=') return ls != rs;
        return false;
      }
    }
    // Wildcard matching (* and ?)
    if (crit.contains('*') || crit.contains('?')) {
      final escaped = RegExp.escape(crit)
          .replaceAll(r'\*', '.*')
          .replaceAll(r'\?', '.');
      return RegExp('^$escaped\$', caseSensitive: false).hasMatch(strVal);
    }
    final ln = _toNum(strVal);
    final rn = _toNum(crit);
    if (ln != null && rn != null) return ln == rn;
    return strVal.toLowerCase() == crit.toLowerCase();
  }

  static dynamic _evalExpr(_EvalCtx ctx, String expr) {
    final s = expr.trim();
    if (s.isEmpty) return '';

    // String literal
    if (s.startsWith('"') && s.endsWith('"') && s.length >= 2 && _isSingleQuotedLiteral(s)) {
      return s.substring(1, s.length - 1).replaceAll('""', '"');
    }

    // Boolean literals
    final upper = s.toUpperCase();
    if (upper == 'TRUE') return true;
    if (upper == 'FALSE') return false;

    // String concatenation operator '&' at top level
    final ampIdx = _findTopLevelChar(s, '&');
    if (ampIdx > 0) {
      final left = _evalExpr(ctx, s.substring(0, ampIdx));
      final right = _evalExpr(ctx, s.substring(ampIdx + 1));
      return '${_stringifyResult(left)}${_stringifyResult(right)}';
    }

    // Comparison operators at top level
    for (final op in const ['>=', '<=', '<>', '!=', '>', '<', '=']) {
      final idx = _findTopLevelOp(s, op);
      if (idx > 0) {
        return _evalCondition(ctx, s);
      }
    }

    // Function call e.g. SUM(A1:A5)
    final fnMatch = RegExp(r'^([A-Za-z_][A-Za-z0-9_.]*)\((.*)\)$', dotAll: true).firstMatch(s);
    if (fnMatch != null && _isBalancedParens(fnMatch.group(2)!)) {
      return _evalFunction(ctx, fnMatch.group(1)!.toUpperCase(), fnMatch.group(2)!);
    }

    // Single (or sheet-qualified) cell reference
    final qRef = parseQualifiedRef(s);
    if (qRef != null) {
      final rows = _resolveSheetRows(ctx, qRef.sheet);
      return evaluateWorkbookCell(
        ctx.sheetsByName,
        qRef.sheet ?? ctx.currentSheet,
        rows,
        qRef.row,
        qRef.col,
        depth: ctx.depth,
      );
    }

    // Numeric literal
    final numLit = double.tryParse(s);
    if (numLit != null) return numLit;

    // Arithmetic recursive descent
    final parser = _ArithParser(s, ctx);
    return parser.parseExpression();
  }

  static bool _isSingleQuotedLiteral(String s) {
    bool inQ = false;
    for (int i = 0; i < s.length; i++) {
      if (s[i] == '"') {
        if (inQ && i + 1 < s.length && s[i + 1] == '"') {
          i++;
          continue;
        }
        inQ = !inQ;
        if (!inQ && i < s.length - 1) return false;
      }
    }
    return true;
  }

  static dynamic _evalFunction(_EvalCtx ctx, String fn, String argsRaw) {
    final splitRaw = _splitTopLevelArgs(argsRaw);
    List<double> numericArgs() =>
        _expandArgList(ctx, argsRaw).map(_toNum).whereType<double>().toList();

    switch (fn) {
      case 'SUM':
        return numericArgs().fold<double>(0.0, (a, b) => a + b);
      case 'AVERAGE':
      case 'AVG':
        final vals = numericArgs();
        if (vals.isEmpty) throw _FormulaError('#DIV/0!');
        return vals.reduce((a, b) => a + b) / vals.length;
      case 'MIN':
        final vals = numericArgs();
        return vals.isEmpty ? 0.0 : vals.reduce(math.min);
      case 'MAX':
        final vals = numericArgs();
        return vals.isEmpty ? 0.0 : vals.reduce(math.max);
      case 'MEDIAN':
        final vals = numericArgs()..sort();
        if (vals.isEmpty) return 0.0;
        final mid = vals.length ~/ 2;
        return vals.length.isOdd ? vals[mid] : (vals[mid - 1] + vals[mid]) / 2.0;
      case 'COUNT':
        return numericArgs().length.toDouble();
      case 'COUNTA':
        return _expandArgList(ctx, argsRaw)
            .where((v) => v.toString().trim().isNotEmpty)
            .length
            .toDouble();
      case 'COUNTIF':
        if (splitRaw.length >= 2) {
          final range = _isRangeLiteral(splitRaw[0].trim())
              ? _expandRange(ctx, splitRaw[0].trim())
              : [_evalExpr(ctx, splitRaw[0])];
          final crit = _stringifyResult(_evalExpr(ctx, splitRaw[1]));
          return range.where((v) => _matchesCriteria(v, crit)).length.toDouble();
        }
        return 0.0;
      case 'COUNTIFS':
        if (splitRaw.length >= 2 && splitRaw.length.isEven) {
          final firstRange = _expandRange(ctx, splitRaw[0].trim());
          int count = 0;
          for (int i = 0; i < firstRange.length; i++) {
            bool allMatch = true;
            for (int p = 0; p < splitRaw.length; p += 2) {
              final rVals = _expandRange(ctx, splitRaw[p].trim());
              final crit = _stringifyResult(_evalExpr(ctx, splitRaw[p + 1]));
              final v = i < rVals.length ? rVals[i] : '';
              if (!_matchesCriteria(v, crit)) {
                allMatch = false;
                break;
              }
            }
            if (allMatch) count++;
          }
          return count.toDouble();
        }
        return 0.0;
      case 'SUMIF':
        if (splitRaw.length >= 2) {
          final critRange = _expandRange(ctx, splitRaw[0].trim());
          final crit = _stringifyResult(_evalExpr(ctx, splitRaw[1]));
          final sumRange = splitRaw.length >= 3
              ? _expandRange(ctx, splitRaw[2].trim())
              : critRange;
          double total = 0.0;
          for (int i = 0; i < critRange.length; i++) {
            if (_matchesCriteria(critRange[i], crit) && i < sumRange.length) {
              total += _toNum(sumRange[i]) ?? 0.0;
            }
          }
          return total;
        }
        return 0.0;
      case 'SUMIFS':
        if (splitRaw.length >= 3 && (splitRaw.length - 1).isEven) {
          final sumRange = _expandRange(ctx, splitRaw[0].trim());
          double total = 0.0;
          for (int i = 0; i < sumRange.length; i++) {
            bool allMatch = true;
            for (int p = 1; p < splitRaw.length; p += 2) {
              final rVals = _expandRange(ctx, splitRaw[p].trim());
              final crit = _stringifyResult(_evalExpr(ctx, splitRaw[p + 1]));
              final v = i < rVals.length ? rVals[i] : '';
              if (!_matchesCriteria(v, crit)) {
                allMatch = false;
                break;
              }
            }
            if (allMatch) total += _toNum(sumRange[i]) ?? 0.0;
          }
          return total;
        }
        return 0.0;
      case 'IF':
        if (splitRaw.length >= 2) {
          final cond = _evalCondition(ctx, splitRaw[0]);
          if (cond) return _evalExpr(ctx, splitRaw[1]);
          return splitRaw.length >= 3 ? _evalExpr(ctx, splitRaw[2]) : false;
        }
        throw _FormulaError('#VALUE!');
      case 'IFS':
        for (int i = 0; i + 1 < splitRaw.length; i += 2) {
          if (_evalCondition(ctx, splitRaw[i])) {
            return _evalExpr(ctx, splitRaw[i + 1]);
          }
        }
        throw _FormulaError('#N/A');
      case 'IFERROR':
        if (splitRaw.length >= 2) {
          try {
            final v = _evalExpr(ctx, splitRaw[0]);
            final str = v.toString();
            if (str.startsWith('#')) return _evalExpr(ctx, splitRaw[1]);
            return v;
          } catch (_) {
            return _evalExpr(ctx, splitRaw[1]);
          }
        }
        throw _FormulaError('#VALUE!');
      case 'AND':
        return splitRaw.every((a) => _evalCondition(ctx, a));
      case 'OR':
        return splitRaw.any((a) => _evalCondition(ctx, a));
      case 'NOT':
        return !_evalCondition(ctx, argsRaw);
      case 'ROUND':
        if (splitRaw.isNotEmpty) {
          final n = _toNum(_evalExpr(ctx, splitRaw[0])) ?? 0.0;
          final digits = splitRaw.length > 1
              ? (_toNum(_evalExpr(ctx, splitRaw[1])) ?? 0).round()
              : 0;
          final factor = math.pow(10, digits.clamp(0, 8)).toDouble();
          return (n * factor).roundToDouble() / factor;
        }
        return 0.0;
      case 'ROUNDUP':
        if (splitRaw.isNotEmpty) {
          final n = _toNum(_evalExpr(ctx, splitRaw[0])) ?? 0.0;
          final digits = splitRaw.length > 1
              ? (_toNum(_evalExpr(ctx, splitRaw[1])) ?? 0).round()
              : 0;
          final factor = math.pow(10, digits.clamp(0, 8)).toDouble();
          return (n >= 0 ? (n * factor).ceilToDouble() : (n * factor).floorToDouble()) / factor;
        }
        return 0.0;
      case 'ROUNDDOWN':
        if (splitRaw.isNotEmpty) {
          final n = _toNum(_evalExpr(ctx, splitRaw[0])) ?? 0.0;
          final digits = splitRaw.length > 1
              ? (_toNum(_evalExpr(ctx, splitRaw[1])) ?? 0).round()
              : 0;
          final factor = math.pow(10, digits.clamp(0, 8)).toDouble();
          return (n * factor).truncateToDouble() / factor;
        }
        return 0.0;
      case 'INT':
        return (_toNum(_evalExpr(ctx, argsRaw)) ?? 0.0).floorToDouble();
      case 'ABS':
        return (_toNum(_evalExpr(ctx, argsRaw)) ?? 0.0).abs();
      case 'SQRT':
        final v = _toNum(_evalExpr(ctx, argsRaw)) ?? 0.0;
        if (v < 0) throw _FormulaError('#NUM!');
        return math.sqrt(v);
      case 'POWER':
        if (splitRaw.length >= 2) {
          final base = _toNum(_evalExpr(ctx, splitRaw[0])) ?? 0.0;
          final exp = _toNum(_evalExpr(ctx, splitRaw[1])) ?? 0.0;
          return math.pow(base, exp).toDouble();
        }
        return 0.0;
      case 'MOD':
        if (splitRaw.length >= 2) {
          final a = _toNum(_evalExpr(ctx, splitRaw[0])) ?? 0.0;
          final b = _toNum(_evalExpr(ctx, splitRaw[1])) ?? 0.0;
          if (b == 0) throw _FormulaError('#DIV/0!');
          return a % b;
        }
        return 0.0;
      case 'VLOOKUP':
        if (splitRaw.length >= 3) {
          final lookup = _stringifyResult(_evalExpr(ctx, splitRaw[0])).toLowerCase();
          final matrix = _expandMatrix(ctx, splitRaw[1].trim());
          final colIdx = (_toNum(_evalExpr(ctx, splitRaw[2])) ?? 1).round() - 1;
          for (final r in matrix) {
            if (r.isNotEmpty && _stringifyResult(r[0]).toLowerCase() == lookup) {
              return colIdx >= 0 && colIdx < r.length ? r[colIdx] : '';
            }
          }
          throw _FormulaError('#N/A');
        }
        throw _FormulaError('#VALUE!');
      case 'HLOOKUP':
        if (splitRaw.length >= 3) {
          final lookup = _stringifyResult(_evalExpr(ctx, splitRaw[0])).toLowerCase();
          final matrix = _expandMatrix(ctx, splitRaw[1].trim());
          final rowIdx = (_toNum(_evalExpr(ctx, splitRaw[2])) ?? 1).round() - 1;
          if (matrix.isEmpty) throw _FormulaError('#N/A');
          final head = matrix.first;
          for (int c = 0; c < head.length; c++) {
            if (_stringifyResult(head[c]).toLowerCase() == lookup) {
              return rowIdx >= 0 && rowIdx < matrix.length && c < matrix[rowIdx].length
                  ? matrix[rowIdx][c]
                  : '';
            }
          }
          throw _FormulaError('#N/A');
        }
        throw _FormulaError('#VALUE!');
      case 'INDEX':
        if (splitRaw.length >= 2) {
          final matrix = _expandMatrix(ctx, splitRaw[0].trim());
          final rIdx = (_toNum(_evalExpr(ctx, splitRaw[1])) ?? 1).round() - 1;
          final cIdx = splitRaw.length >= 3
              ? (_toNum(_evalExpr(ctx, splitRaw[2])) ?? 1).round() - 1
              : 0;
          if (rIdx >= 0 && rIdx < matrix.length && cIdx >= 0 && cIdx < matrix[rIdx].length) {
            return matrix[rIdx][cIdx];
          }
          throw _FormulaError('#REF!');
        }
        throw _FormulaError('#VALUE!');
      case 'MATCH':
        if (splitRaw.length >= 2) {
          final lookup = _stringifyResult(_evalExpr(ctx, splitRaw[0])).toLowerCase();
          final vals = _expandRange(ctx, splitRaw[1].trim());
          for (int i = 0; i < vals.length; i++) {
            if (_stringifyResult(vals[i]).toLowerCase() == lookup) {
              return (i + 1).toDouble();
            }
          }
          throw _FormulaError('#N/A');
        }
        throw _FormulaError('#VALUE!');
      case 'LEFT':
        if (splitRaw.isNotEmpty) {
          final s = _stringifyResult(_evalExpr(ctx, splitRaw[0]));
          final n = splitRaw.length > 1
              ? (_toNum(_evalExpr(ctx, splitRaw[1])) ?? 1).round()
              : 1;
          return s.substring(0, n.clamp(0, s.length));
        }
        return '';
      case 'RIGHT':
        if (splitRaw.isNotEmpty) {
          final s = _stringifyResult(_evalExpr(ctx, splitRaw[0]));
          final n = splitRaw.length > 1
              ? (_toNum(_evalExpr(ctx, splitRaw[1])) ?? 1).round()
              : 1;
          final take = n.clamp(0, s.length);
          return s.substring(s.length - take);
        }
        return '';
      case 'MID':
        if (splitRaw.length >= 3) {
          final s = _stringifyResult(_evalExpr(ctx, splitRaw[0]));
          final start = ((_toNum(_evalExpr(ctx, splitRaw[1])) ?? 1).round() - 1).clamp(0, s.length);
          final len = (_toNum(_evalExpr(ctx, splitRaw[2])) ?? 0).round().clamp(0, s.length - start);
          return s.substring(start, start + len);
        }
        return '';
      case 'LEN':
        return _stringifyResult(_evalExpr(ctx, argsRaw)).length.toDouble();
      case 'TRIM':
        return _stringifyResult(_evalExpr(ctx, argsRaw)).trim().replaceAll(RegExp(r'\s+'), ' ');
      case 'UPPER':
        return _stringifyResult(_evalExpr(ctx, argsRaw)).toUpperCase();
      case 'LOWER':
        return _stringifyResult(_evalExpr(ctx, argsRaw)).toLowerCase();
      case 'PROPER':
        return _stringifyResult(_evalExpr(ctx, argsRaw))
            .split(' ')
            .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
            .join(' ');
      case 'CONCAT':
      case 'CONCATENATE':
        return _expandArgList(ctx, argsRaw).map(_stringifyResult).join();
      case 'TEXT':
        if (splitRaw.length >= 2) {
          final val = _stringifyResult(_evalExpr(ctx, splitRaw[0]));
          final fmt = _stringifyResult(_evalExpr(ctx, splitRaw[1]));
          return formatWithNumFmt(val, fmt);
        }
        return '';
      case 'TODAY':
        final now = DateTime.now();
        return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      case 'NOW':
        final now = DateTime.now();
        return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
            '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
      case 'DATE':
        if (splitRaw.length >= 3) {
          final y = (_toNum(_evalExpr(ctx, splitRaw[0])) ?? 2026).round();
          final m = (_toNum(_evalExpr(ctx, splitRaw[1])) ?? 1).round();
          final d = (_toNum(_evalExpr(ctx, splitRaw[2])) ?? 1).round();
          final dt = DateTime(y, m, d);
          return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
        }
        return '';
      case 'YEAR':
        final dt = DateTime.tryParse(_stringifyResult(_evalExpr(ctx, argsRaw)));
        return (dt?.year ?? 0).toDouble();
      case 'MONTH':
        final dt = DateTime.tryParse(_stringifyResult(_evalExpr(ctx, argsRaw)));
        return (dt?.month ?? 0).toDouble();
      case 'DAY':
        final dt = DateTime.tryParse(_stringifyResult(_evalExpr(ctx, argsRaw)));
        return (dt?.day ?? 0).toDouble();
    }
    throw _FormulaError('#NAME?');
  }

  static bool _isBalancedParens(String s) {
    int d = 0;
    bool inStr = false;
    for (int i = 0; i < s.length; i++) {
      final ch = s[i];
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

  static int _findTopLevelChar(String s, String target) {
    int paren = 0;
    bool inStr = false;
    for (int i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '"') inStr = !inStr;
      if (inStr) continue;
      if (ch == '(') paren++;
      if (ch == ')') paren--;
      if (paren == 0 && ch == target) return i;
    }
    return -1;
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

  static bool _evalCondition(_EvalCtx ctx, String raw) {
    for (final op in const ['>=', '<=', '<>', '!=', '>', '<', '=']) {
      final idx = _findTopLevelOp(raw, op);
      if (idx > 0) {
        final left = _evalExpr(ctx, raw.substring(0, idx));
        final right = _evalExpr(ctx, raw.substring(idx + op.length));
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
    final v = _evalExpr(ctx, raw);
    if (v is bool) return v;
    final n = _toNum(v);
    if (n != null) return n != 0;
    return v.toString().toLowerCase() == 'true';
  }
}

class _EvalCtx {
  final Map<String, List<List<String>>> sheetsByName;
  final String currentSheet;
  final List<List<String>> currentRows;
  final int depth;

  const _EvalCtx(
    this.sheetsByName,
    this.currentSheet,
    this.currentRows,
    this.depth,
  );
}

class _FormulaError implements Exception {
  final String code;
  const _FormulaError(this.code);
}

class _ArithParser {
  final String input;
  final _EvalCtx ctx;
  int pos = 0;

  _ArithParser(this.input, this.ctx);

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
    int parenDepth = 0;
    while (pos < input.length) {
      final ch = input[pos];
      if (ch == '(') {
        parenDepth++;
      } else if (ch == ')') {
        if (parenDepth == 0) break;
        parenDepth--;
      } else if (parenDepth == 0 && '+-*/^ '.contains(ch)) {
        break;
      }
      pos++;
    }
    final tok = input.substring(start, pos);
    if (tok.isEmpty) return 0;
    final ev = SpreadsheetFormulaEngine._evalExpr(ctx, tok);
    return SpreadsheetFormulaEngine._toNum(ev) ?? 0.0;
  }
}
