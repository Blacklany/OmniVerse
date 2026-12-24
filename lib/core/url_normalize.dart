import 'dart:convert';

/// URL normalization for user-pasted / config-provided addresses.
///
/// Chinese-domain (IDN) hosts appear in TVBox configs both raw
/// (`www.饭太硬.net`) and percent-encoded
/// (`www.%E9%A5%AD%E5%A4%AA%E7%A1%AC.net`). Dart's [Uri.parse] throws
/// `FormatException: ... is not a valid link-local address but contains %`
/// for the percent-encoded form, which used to abort whole config
/// imports. Normalize the host to Punycode (`xn--...`) before parsing.

/// Punycode-encode one host label (RFC 3492). ASCII labels pass through
/// lowercased; non-ASCII labels get the `xn--` prefix.
String punycodeLabel(String label) {
  final lower = label.toLowerCase();
  if (lower.runes.every((r) => r < 0x80)) return lower;

  const base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700;
  const initialBias = 72, initialN = 128;
  int adapt(int delta, int numPoints, bool firstTime) {
    delta = firstTime ? delta ~/ damp : delta ~/ 2;
    delta += delta ~/ numPoints;
    var k = 0;
    while (delta > ((base - tMin) * tMax) ~/ 2) {
      delta ~/= base - tMin;
      k += base;
    }
    return k + (((base - tMin + 1) * delta) ~/ (delta + skew));
  }

  String digit(int d) =>
      String.fromCharCode(d < 26 ? 0x61 + d : 0x30 + d - 26);

  final input = lower.runes.toList();
  final output = StringBuffer('xn--');
  for (final r in input) {
    if (r < 0x80) output.writeCharCode(r);
  }
  final basicLength = output.length - 4;
  var handled = basicLength;
  if (basicLength > 0) output.write('-');
  var n = initialN, delta = 0, bias = initialBias;
  while (handled < input.length) {
    var m = 0x7fffffff;
    for (final r in input) {
      if (r >= n && r < m) m = r;
    }
    delta += (m - n) * (handled + 1);
    n = m;
    for (final r in input) {
      if (r < n) {
        delta++;
      } else if (r == n) {
        var q = delta;
        for (var k = base;; k += base) {
          final t = k <= bias ? tMin : (k >= bias + tMax ? tMax : k - bias);
          if (q < t) break;
          output.write(digit(t + (q - t) % (base - t)));
          q = (q - t) ~/ (base - t);
        }
        output.write(digit(q));
        bias = adapt(delta, handled + 1, handled == basicLength);
        delta = 0;
        handled++;
      }
    }
    delta++;
    n++;
  }
  return output.toString();
}

/// Normalize a host: percent-decode UTF-8 first, then Punycode each label.
String normalizeHost(String host) {
  var decoded = host.trim();
  if (decoded.contains('%')) {
    try {
      final bytes = <int>[];
      var i = 0;
      while (i < decoded.length) {
        if (decoded[i] == '%' && i + 2 < decoded.length) {
          bytes.add(int.parse(decoded.substring(i + 1, i + 3), radix: 16));
          i += 3;
        } else {
          bytes.addAll(utf8.encode(decoded[i]));
          i++;
        }
      }
      decoded = utf8.decode(bytes);
    } catch (_) {
      // Leave as-is; caller surfaces a readable error if it still fails.
      return host;
    }
  }
  return decoded.split('.').map(punycodeLabel).join('.');
}

/// Normalize the host part of a URL (scheme optional). Non-URL input and
/// already-valid ASCII URLs are returned essentially unchanged.
String normalizeUrl(String input) {
  final trimmed = input.trim();
  final match = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*://)?([^/?#]+)(.*)$', dotAll: true)
      .firstMatch(trimmed);
  if (match == null) return trimmed;
  final scheme = match.group(1) ?? '';
  var authority = match.group(2)!;
  final rest = match.group(3) ?? '';
  if (scheme.isEmpty && !authority.contains('.')) return trimmed;

  var userInfo = '';
  final at = authority.lastIndexOf('@');
  if (at != -1) {
    userInfo = authority.substring(0, at + 1);
    authority = authority.substring(at + 1);
  }
  if (authority.startsWith('[')) return trimmed; // IPv6 literal
  var host = authority;
  var port = '';
  final colon = authority.lastIndexOf(':');
  if (colon != -1 && RegExp(r'^\d+$').hasMatch(authority.substring(colon + 1))) {
    host = authority.substring(0, colon);
    port = authority.substring(colon);
  }
  return '$scheme$userInfo${normalizeHost(host)}$port$rest';
}
