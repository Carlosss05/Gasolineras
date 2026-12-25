#!/usr/bin/env bash
# Ejecuta un paso de compilación o comprobación en GitHub Actions y, si falla,
# publica lo que explica el error como anotaciones. Las anotaciones se ven en
# la página de la ejecución (y por la API pública) sin abrir el registro, que
# en GitHub exige iniciar sesión.
#
#   bash tool/ci_run.sh flutter analyze
#   bash tool/ci_run.sh flutter build apk --release
#
# GitHub enseña como mucho 10 anotaciones de error por paso.
set -o pipefail

log=$(mktemp)
"$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
[ "$status" -eq 0 ] && exit 0

# Los comandos de GitHub separan campos con ":" y "," y no admiten saltos de línea.
escape() { sed -e 's/%/%25/g' -e 's/\r/%0D/g' | awk 'BEGIN { ORS = "%0A" } { print }'; }

# flutter analyze: "  info - Mensaje - lib/x.dart:10:5 - regla" (hasta 6, con archivo y línea).
grep -E '^\s*(error|warning|info) - ' "$log" | head -n 6 | while IFS= read -r line; do
  loc=$(grep -oE '[^ ]+\.dart:[0-9]+:[0-9]+' <<<"$line" | head -n 1)
  msg=$(sed -E 's/^\s+//' <<<"$line" | cut -c1-900 | escape)
  if [ -n "$loc" ]; then
    echo "::error file=${loc%%:*},line=$(cut -d: -f2 <<<"$loc")::$msg"
  else
    echo "::error::$msg"
  fi
done

# Gradle: el bloque "What went wrong" completo, que es donde dice el motivo.
wrong=$(awk '/What went wrong/ { on = 1 } /^\* Try:/ { on = 0 } on' "$log" | head -n 40)
[ -n "$wrong" ] && echo "::error title=Motivo del fallo::$(cut -c1-3000 <<<"$wrong" | escape)"

# Errores de compilación de Dart o Kotlin sueltos ("lib/x.dart:3:7: Error: ...").
grep -E '(\.dart|\.kt|\.kts):[0-9]+:[0-9]+: (Error|error|e:)|^e: ' "$log" | head -n 2 | while IFS= read -r line; do
  echo "::error::$(cut -c1-900 <<<"$line" | escape)"
done

# Siempre, el final del registro, por si el error no encaja en lo anterior.
echo "::error title=Final del registro::$(tail -n 30 "$log" | cut -c1-300 | escape)"
exit "$status"
