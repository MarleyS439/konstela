# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Serviços opcionais de IA e ponte desacoplada do Kepler para o Konstela."""

from .kepler_bridge import (
    antigravity_command,
    antigravity_enabled,
    find_antigravity_dir,
    find_kepler_dir,
    kepler_command,
    load_ai_config,
    run_supervisor,
)

__all__ = [
    "antigravity_command",
    "antigravity_enabled",
    "find_antigravity_dir",
    "find_kepler_dir",
    "kepler_command",
    "load_ai_config",
    "run_supervisor",
]
