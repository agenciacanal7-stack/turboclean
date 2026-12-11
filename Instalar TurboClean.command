#!/bin/bash
# Plano B: compila o TurboClean neste Mac e abre o instalador.
set -euo pipefail
cd "$(dirname "$0")"
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Falta instalar as 'Ferramentas de Linha de Comando' da Apple (gratuitas)."
  echo "Clique em 'Instalar' na janela que vai abrir e rode este arquivo de novo depois."
  xcode-select --install || true
  exit 1
fi
bash ./build.sh
open build/TurboClean.pkg
