/// Validadores de formularios. Los mensajes dicen qué hacer, no solo qué está mal.
abstract final class Validators {
  static String? Function(String?) notEmpty([String what = 'este dato']) =>
      (v) => (v ?? '').trim().isEmpty ? 'Escribe $what.' : null;

  static String? Function(String?) minLength(int n, String what) =>
      (v) => (v ?? '').trim().length < n ? '$what debe tener al menos $n caracteres.' : null;

  static String? Function(String?) digits(int min, int max, String what) => (v) {
        final t = (v ?? '').trim();
        if (!RegExp('^\\d{$min,$max}\$').hasMatch(t)) {
          return min == max ? '$what debe tener $min números.' : '$what debe tener de $min a $max números.';
        }
        return null;
      };

  static String? Function(String?) money(String what) => (v) {
        final n = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
        return (n == null || n < 1 || n > 1000) ? '$what debe ser entre \$1 y \$1,000.' : null;
      };

  /// Campo opcional: vacío es válido; si trae algo, se valida con `inner`.
  static String? Function(String?) optional(String? Function(String?) inner) =>
      (v) => (v ?? '').trim().isEmpty ? null : inner(v);

  /// El valor debe ser idéntico al de otro campo (p. ej. confirmar contraseña). No se recorta: los espacios cuentan.
  static String? Function(String?) matches(String Function() other, [String message = 'Las contraseñas no coinciden.']) =>
      (v) => (v ?? '') != other() ? message : null;

  /// PIN de chofer nuevo: 6 números y nada trivial (000000, 123456, 121212…). Igual que en el servidor.
  static String? Function(String?) newPin([String what = 'El PIN']) => (v) {
        final t = (v ?? '').trim();
        if (!RegExp(r'^\d{6}$').hasMatch(t)) return '$what debe tener 6 números.';
        final d = t.codeUnits.map((c) => c - 48).toList();
        final steps = {for (var i = 1; i < d.length; i++) d[i] - d[i - 1]};
        final same = d.toSet().length == 1;
        final sequence = steps.length == 1 && (steps.first == 1 || steps.first == -1);
        final repeated = t.substring(0, 3) == t.substring(3) || RegExp(r'^(\d\d)\1\1$').hasMatch(t);
        return (same || sequence || repeated) ? '$what es muy fácil de adivinar. Evita repetidos y secuencias como 123456.' : null;
      };

  /// Contraseña nueva: no puede ser solo un par de caracteres repetidos ni contener el usuario. (El servidor además
  /// rechaza las claves más comunes.)
  static String? Function(String?) newPassword(String Function() login) => (v) {
        final s = (v ?? '').toLowerCase().trim();
        final user = login().toLowerCase().trim();
        if (s.split('').toSet().length <= 2) return 'La contraseña es muy fácil de adivinar. Usa más variedad de caracteres.';
        if (user.length >= 3 && s.contains(user)) return 'La contraseña no debe contener tu usuario.';
        return null;
      };

  /// Aplica varios validadores en orden y regresa el primer error.
  static String? Function(String?) all(List<String? Function(String?)> list) => (v) {
        for (final f in list) {
          final e = f(v);
          if (e != null) return e;
        }
        return null;
      };
}
