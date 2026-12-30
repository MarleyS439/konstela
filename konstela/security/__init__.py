# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Módulos de segurança e armazenamento cifrado do Konstela."""

from .secret_store import SecretStore, ensure_store_key, read_secret_fd

__all__ = ["SecretStore", "ensure_store_key", "read_secret_fd"]
