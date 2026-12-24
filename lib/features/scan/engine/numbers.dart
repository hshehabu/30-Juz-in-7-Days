import 'dart:math' as math;

double median(List<double> values) {
  if (values.isEmpty) return 0;
  final s = [...values]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// Solves [a]·x = [b] for a small square system.
List<double> solve(List<List<double>> a, List<double> b) {
  final n = b.length;
  final m = [
    for (var i = 0; i < n; i++) [...a[i], b[i]],
  ];
  for (var c = 0; c < n; c++) {
    var p = c;
    for (var r = c + 1; r < n; r++) {
      if (m[r][c].abs() > m[p][c].abs()) p = r;
    }
    final row = m[p];
    m[p] = m[c];
    m[c] = row;
    final d = row[c].abs() < 1e-12 ? 1e-12 : row[c];
    for (var r = c + 1; r < n; r++) {
      final f = m[r][c] / d;
      if (f == 0) continue;
      for (var k = c; k <= n; k++) {
        m[r][k] -= f * row[k];
      }
    }
  }
  final x = List.filled(n, 0.0);
  for (var r = n - 1; r >= 0; r--) {
    var s = m[r][n];
    for (var k = r + 1; k < n; k++) {
      s -= m[r][k] * x[k];
    }
    x[r] = s / (m[r][r].abs() < 1e-12 ? 1e-12 : m[r][r]);
  }
  return x;
}

/// Least squares over rows of features, each row with a weight; [ridge] keeps unsure terms small.
List<double> leastSquares(
  int terms,
  int rows,
  void Function(int row, List<double> into) features,
  double Function(int row) target, {
  double Function(int row)? weight,
  List<double>? ridge,
}) {
  final a = [for (var i = 0; i < terms; i++) List.filled(terms, 0.0)];
  final b = List.filled(terms, 0.0);
  final f = List.filled(terms, 0.0);
  for (var r = 0; r < rows; r++) {
    features(r, f);
    final w = weight?.call(r) ?? 1.0, y = target(r);
    for (var i = 0; i < terms; i++) {
      final fw = f[i] * w;
      b[i] += fw * y;
      for (var j = i; j < terms; j++) {
        a[i][j] += fw * f[j];
      }
    }
  }
  for (var i = 0; i < terms; i++) {
    for (var j = 0; j < i; j++) {
      a[i][j] = a[j][i];
    }
    a[i][i] += ridge?[i] ?? 1e-9;
  }
  return solve(a, b);
}

/// A polynomial through points, as a function of x.
double Function(double) fitCurve(List<math.Point<double>> points, int degree) {
  final lo = points.first.x, span = math.max(1e-6, points.last.x - lo);
  final p = leastSquares(degree + 1, points.length, (r, f) {
    final u = (points[r].x - lo) / span;
    var v = 1.0;
    for (var i = 0; i <= degree; i++) {
      f[i] = v;
      v *= u;
    }
  }, (r) => points[r].y);
  return (x) {
    final u = (x - lo) / span;
    var v = 0.0;
    for (var i = degree; i >= 0; i--) {
      v = v * u + p[i];
    }
    return v;
  };
}
