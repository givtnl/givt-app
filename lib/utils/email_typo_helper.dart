/// Suggests a common-provider correction for a likely email typo.
///
/// The typed address is never rewritten by this helper. Callers decide
/// whether to show the suggestion and whether the user applies it.
class EmailTypoHelper {
  const EmailTypoHelper._();

  static final _edgeDots = RegExp(r'^\.+|\.+$');
  static final _multiDots = RegExp(r'\.{2,}');

  static const _commonDomains = <String>{
    // All markets
    'gmail.com',
    'googlemail.com',
    'outlook.com',
    'hotmail.com',
    'live.com',
    'icloud.com',
    'me.com',
    'yahoo.com',
    // US
    'aol.com',
    'msn.com',
    // UK
    'hotmail.co.uk',
    'live.co.uk',
    'yahoo.co.uk',
    'btinternet.com',
    // NL
    'hotmail.nl',
    'live.nl',
    'ziggo.nl',
    'kpnmail.nl',
    // DE
    'web.de',
    'gmx.de',
    'gmx.net',
    't-online.de',
    'hotmail.de',
    // BE
    'hotmail.be',
    'live.be',
    'skynet.be',
    'telenet.be',
  };

  /// Returns `local@suggestedDomain` when [email] looks like a typo of a
  /// common provider, or null when there is nothing useful to suggest.
  ///
  /// Pass `allowPrefixMatches: false` while the field has focus so an
  /// unfinished prefix such as `gmail.co` stays quiet until blur.
  static String? suggestEmail(
    String email, {
    bool allowPrefixMatches = false,
  }) {
    final trimmed = email.trim();
    final at = trimmed.indexOf('@');
    if (at <= 0 || at != trimmed.lastIndexOf('@') || at == trimmed.length - 1) {
      return null;
    }

    final local = trimmed.substring(0, at).trim().replaceAll(_edgeDots, '');
    final domain = trimmed
        .substring(at + 1)
        .trim()
        .toLowerCase()
        .replaceAll(_edgeDots, '')
        .replaceAll(_multiDots, '.');
    if (local.isEmpty ||
        domain.isEmpty ||
        local.contains(' ') ||
        domain.contains(' ')) {
      return null;
    }

    if (_commonDomains.contains(domain)) {
      final cleaned = '$local@$domain';
      return cleaned.toLowerCase() == trimmed.toLowerCase() ? null : cleaned;
    }

    String? best;
    var bestDistance = 3;
    var tie = false;

    for (final candidate in _commonDomains) {
      final distance = _damerauLevenshtein(domain, candidate);
      if (!_withinThreshold(domain, candidate, distance)) {
        continue;
      }
      if (distance < bestDistance) {
        bestDistance = distance;
        best = candidate;
        tie = false;
      } else if (distance == bestDistance) {
        tie = true;
      }
    }

    if (best == null || tie) {
      return null;
    }
    if (!allowPrefixMatches && best.startsWith(domain)) {
      return null;
    }
    final suggested = '$local@$best';
    return suggested.toLowerCase() == trimmed.toLowerCase() ? null : suggested;
  }

  static bool _withinThreshold(String typed, String candidate, int distance) {
    if (distance <= 0 || distance > 2) {
      return false;
    }
    final dotIndex = candidate.indexOf('.');
    // Two-letter SLDs like me.com produce too many substitution false positives
    // (e.g. mx.com, md.com). Only match TLD typos on the same SLD.
    if (dotIndex > 0 && dotIndex <= 2) {
      final prefix = candidate.substring(0, dotIndex + 1);
      if (!typed.startsWith(prefix)) {
        return false;
      }
    }
    final shorter = typed.length < candidate.length
        ? typed.length
        : candidate.length;
    if (distance == 1) {
      return shorter >= 4;
    }
    return candidate.length >= 8 &&
        (typed.length >= 8 || candidate.startsWith(typed));
  }

  /// Optimal string alignment distance (Levenshtein + adjacent transpositions)
  /// so single-swap typos like `gmial.com` or `wbe.de` count as distance 1.
  static int _damerauLevenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    var prevPrev = List<int>.filled(b.length + 1, 0);
    var prev = List<int>.generate(b.length + 1, (index) => index);
    var curr = List<int>.filled(b.length + 1, 0);

    for (var i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var best = prev[j] + 1; // deletion
        final insertion = curr[j - 1] + 1;
        if (insertion < best) best = insertion;
        final substitution = prev[j - 1] + cost;
        if (substitution < best) best = substitution;
        if (i > 1 &&
            j > 1 &&
            a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
            a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
          final transposition = prevPrev[j - 2] + 1;
          if (transposition < best) best = transposition;
        }
        curr[j] = best;
      }
      final recycle = prevPrev;
      prevPrev = prev;
      prev = curr;
      curr = recycle;
    }
    return prev[b.length];
  }
}
