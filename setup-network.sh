#!/usr/bin/env bash
# =============================================================
# setup-network.sh
# Cria a rede Docker compartilhada entre os três serviços.
# Execute este script UMA VEZ antes de subir qualquer stack.
# =============================================================

set -e

NETWORK_NAME="stack_shared"

if docker network inspect "$NETWORK_NAME" &>/dev/null; then
  echo "[OK] Rede '$NETWORK_NAME' já existe."
else
  docker network create "$NETWORK_NAME"
  echo "[OK] Rede '$NETWORK_NAME' criada com sucesso."
fi
