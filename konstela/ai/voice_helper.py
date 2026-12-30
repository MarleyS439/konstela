#!/usr/bin/env python3
# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Helper opcional de microfone (STT), voz (TTS), wake-word e provedores para o motor Antigravity SDK.

Opera de forma independente (usando configuração/ambiente local ou bibliotecas instaladas) e,
caso uma instalação padrão do Kepler seja passada via `--kepler-dir`, também pode reutilizar os
módulos de áudio e modelos instalados por ela sem acoplamento a diretórios de desenvolvimento.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from pathlib import Path
from typing import Any, List, Optional


def _emit(event_type: str, **payload: Any) -> None:
    print(json.dumps({"type": event_type, **payload}, ensure_ascii=False), flush=True)


def _setup_kepler_path(kepler_dir: Optional[Path]) -> bool:
    if not kepler_dir:
        return False
    src = kepler_dir / "src"
    if not src.is_dir():
        return False
    if str(src) not in sys.path:
        sys.path.insert(0, str(src))
    if str(kepler_dir) not in sys.path:
        sys.path.insert(0, str(kepler_dir))
    return True


def cmd_info(kepler_dir: Optional[Path]) -> int:
    if _setup_kepler_path(kepler_dir):
        try:
            from config import config

            voices = list(getattr(config, "PIPER_VOICES", ()) or ())
            whisper_models = list(getattr(config, "WHISPER_MODELS", ("tiny", "base", "small", "medium", "groq")) or ())
            _emit(
                "info",
                voice=str(getattr(config, "PIPER_VOICE", "") or ""),
                voice_speed=float(getattr(config, "VOICE_SPEED", 1.0) or 1.0),
                voices=[str(v) for v in voices],
                whisper=str(getattr(config, "WHISPER_MODEL", "base") or "base"),
                whisper_models=[str(m) for m in whisper_models],
            )
            return 0
        except Exception as exc:
            _emit("error", message=str(exc))
            return 1

    _emit(
        "info",
        voice="",
        voice_speed=1.0,
        voices=[],
        whisper=os.environ.get("KONSTELA_WHISPER_MODEL", "base"),
        whisper_models=["tiny", "base", "small", "medium"],
    )
    return 0


def _speech_energy(frame: Any) -> float:
    """Calcula energia RMS com remoção de DC e filtro passa-alta (pré-ênfase) para suprimir
    ruído grave constante (ventoinha, ar-condicionado, zumbido elétrico)."""
    import numpy as np

    arr = np.asarray(frame, dtype=np.float32).reshape(-1)
    if arr.size < 2:
        return 0.0
    arr = arr - float(np.mean(arr))
    hp = arr[1:] - 0.95 * arr[:-1]
    return float(np.sqrt(np.mean(hp * hp)))


def cmd_listen(kepler_dir: Optional[Path], whisper_model: str = "") -> int:
    if not _setup_kepler_path(kepler_dir):
        _emit("error", message="Ambiente de microfone/STT não configurado.")
        return 1
    try:
        import numpy as np
        import sounddevice as sd
        from audio import microphone
        from audio.tts import play_tone
        from config import config

        if whisper_model and whisper_model in getattr(config, "WHISPER_MODELS", ()):
            try:
                config.set_whisper_model(whisper_model)
            except Exception:
                pass

        frames: List[np.ndarray] = []

        def callback(indata: np.ndarray, _frames: int, _t: Any, _status: Any) -> None:
            frames.append(indata.copy())

        _emit("status", activity="listening", label="Pode falar…", levels=[0] * 12, speaking=False)
        play_tone("start")

        sr = int(getattr(config, "SAMPLE_RATE", 16000) or 16000)
        stream = sd.InputStream(samplerate=sr, channels=1, dtype="int16", blocksize=1024, callback=callback)
        stream.start()

        has_spoken = False
        is_speaking = False
        silence_start = None
        last_voice_at = 0.0
        above_streak = 0
        started = time.monotonic()
        speech_start_idx = 0
        max_seconds = 25.0
        silence_limit = 1.6
        hangover_s = 0.35
        last_emit = 0.0
        last_emitted_state = (False, False)

        try:
            # Calibra piso de ruído ambiente com filtro passa-alta (~0.35 s)
            time.sleep(0.35)
            calib = [_speech_energy(f) for f in frames[-8:]]
            noise_floor = float(np.percentile(calib, 40)) if calib else 260.0
            smoothed_energy = noise_floor

            while time.monotonic() - started < max_seconds:
                time.sleep(0.06)
                if not frames:
                    continue
                now = time.monotonic()
                raw_energy = _speech_energy(frames[-1])
                # Suavização exponencial (EMA) evita picos instantâneos e oscilação rápida
                smoothed_energy = 0.65 * smoothed_energy + 0.35 * raw_energy

                # Histerese (Schmitt trigger): limiar mais alto para iniciar fala, mais baixo para manter
                start_threshold = max(360.0, noise_floor * 2.4)
                stop_threshold = max(240.0, noise_floor * 1.6)

                if not is_speaking:
                    if smoothed_energy >= start_threshold:
                        above_streak += 1
                        if above_streak >= 3:  # ~180 ms contínuos: ignora cliques/teclas/ruídos curtos
                            is_speaking = True
                            last_voice_at = now
                            silence_start = None
                            if not has_spoken:
                                has_spoken = True
                                speech_start_idx = max(0, len(frames) - 6)
                    else:
                        above_streak = 0
                        # Atualiza lentamente o piso de ruído quando em silêncio
                        noise_floor = 0.96 * noise_floor + 0.04 * min(raw_energy, start_threshold)
                else:
                    if smoothed_energy >= stop_threshold:
                        last_voice_at = now
                        silence_start = None
                    elif (now - last_voice_at) >= hangover_s:
                        is_speaking = False
                        above_streak = 0
                        silence_start = now

                if has_spoken and not is_speaking:
                    if silence_start is None:
                        silence_start = now
                    elif (now - silence_start) >= silence_limit:
                        break

                state_key = (has_spoken, is_speaking)
                if state_key != last_emitted_state or (now - last_emit) >= 0.12:
                    last_emit = now
                    last_emitted_state = state_key
                    norm = max(0.0, (smoothed_energy - noise_floor) / max(start_threshold - noise_floor, 120.0))
                    level = min(7, int(norm * 5.0)) if is_speaking else min(2, int(norm * 2.0))
                    _emit(
                        "status",
                        activity="listening",
                        label="Ouvindo…" if is_speaking else ("Aguardando fim…" if has_spoken else "Pode falar…"),
                        levels=[level] * 12,
                        speaking=is_speaking,
                    )
        finally:
            try:
                stream.stop()
                stream.close()
            except Exception:
                pass

        if not has_spoken or not frames:
            _emit("transcript", text="")
            return 0

        play_tone("stop")
        _emit("status", activity="working", label="Transcrevendo sua fala…", levels=[], speaking=False)
        raw = np.concatenate(frames[speech_start_idx:], axis=0).astype(np.float32).flatten() / 32768.0
        text = str(microphone.transcribe(raw) or "").strip()
        _emit("transcript", text=text)
        return 0
    except Exception as exc:
        _emit("error", message=f"Falha no microfone: {exc}")
        return 1


def cmd_speak(kepler_dir: Optional[Path], voice: str = "", speed: float = -1.0) -> int:
    text = sys.stdin.read().strip()
    if not text:
        return 0
    if not _setup_kepler_path(kepler_dir):
        _emit("error", message="Ambiente de síntese de voz (TTS) não configurado.")
        return 1
    try:
        from audio import tts
        from config import config

        if voice:
            try:
                config.set_piper_voice(voice)
            except Exception:
                pass
        if speed and speed > 0:
            try:
                config.set_voice_speed(float(speed))
            except Exception:
                pass

        _emit("status", activity="speaking", label="Falando…", levels=[], speaking=True)
        session = tts.SpeechSession()
        session.feed(text)
        session.finish()
        session.wait(timeout=90)
        return 0
    except Exception as exc:
        _emit("error", message=f"Falha na voz: {exc}")
        return 1


def cmd_brains(kepler_dir: Optional[Path]) -> int:
    if not _setup_kepler_path(kepler_dir):
        _emit("brains", brains=[])
        return 0
    try:
        from core import cloud

        brains = []
        for info in cloud.PROVIDERS.values():
            configured = bool(cloud.key(info.name))
            models = list(cloud.models(info.name)) if configured else []
            default_model = cloud.model(info.name)
            if configured and default_model and default_model not in models:
                models.insert(0, default_model)
            brains.append({
                "name": info.name,
                "label": info.label,
                "company": info.company,
                "free": info.free,
                "env": info.env,
                "model": default_model,
                "configured": configured,
                "models": models,
                "models_loading": False,
                "paused": cloud.paused(info.name) or "",
            })
        _emit("brains", brains=brains)
        return 0
    except Exception as exc:
        _emit("error", message=str(exc))
        return 1


def cmd_brain_key(kepler_dir: Optional[Path], provider: str) -> int:
    if not _setup_kepler_path(kepler_dir):
        _emit("error", message="Kepler não instalado para leitura externa de chaves.")
        return 1
    try:
        from core import cloud

        info = cloud.provider(provider)
        if not info:
            _emit("error", message=f"Provedor desconhecido: {provider}")
            return 1
        key = cloud.key(info.name)
        base_urls = {
            "groq": "https://api.groq.com/openai/v1",
            "openai": "https://api.openai.com/v1",
        }
        _emit(
            "brain_key",
            provider=info.name,
            key=key,
            model=cloud.model(info.name),
            base_url=base_urls.get(info.name, ""),
        )
        return 0
    except Exception as exc:
        _emit("error", message=str(exc))
        return 1


def _wake_lock_path() -> Path:
    runtime = os.environ.get("XDG_RUNTIME_DIR", "").strip()
    if runtime and os.path.isdir(runtime):
        return Path(runtime) / "kepler-wake.lock"
    return Path(f"/tmp/kepler-wake-{os.getuid()}.lock")


def _try_acquire_wake_lock(owner: str = "konstela"):
    """Adquire trava exclusiva não-bloqueante para evitar disputa entre instâncias de escuta."""
    import fcntl
    import stat

    path = _wake_lock_path()
    flags = os.O_CREAT | os.O_RDWR | getattr(os, "O_NOFOLLOW", 0)
    try:
        fd = os.open(str(path), flags, 0o600)
    except OSError:
        return None, "arquivo de trava inválido"
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
            os.close(fd)
            return None, "arquivo de trava inseguro"
    except OSError:
        os.close(fd)
        return None, "erro ao verificar trava"
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        try:
            holder = os.pread(fd, 128, 0).decode("utf-8", errors="ignore").strip()
        except OSError:
            holder = "outra instância"
        os.close(fd)
        return None, (holder or "outra instância")
    try:
        os.ftruncate(fd, 0)
        os.pwrite(fd, f"{owner}:{os.getpid()}\n".encode("utf-8"), 0)
    except OSError:
        pass
    return fd, ""


def cmd_wake(kepler_dir: Optional[Path]) -> int:
    """Escuta contínua leve por palavra de ativação via openWakeWord ONNX com trava exclusiva."""
    if not _setup_kepler_path(kepler_dir):
        _emit("error", message="Ambiente de escuta por palavra não configurado.")
        return 1
    lock_fd, holder = _try_acquire_wake_lock("konstela")
    if lock_fd is None:
        _emit("wake_busy", owner=holder)
        return 0
    try:
        import queue as _q
        from types import SimpleNamespace

        import numpy as np
        import sounddevice as sd

        sys.modules.setdefault("openwakeword.custom_verifier_model", SimpleNamespace(train_custom_verifier=None))
        from openwakeword.model import Model
        from config import config

        word, model_path = config.wake_word()
        path_str = str(model_path)
        if not os.path.exists(path_str):
            _emit("error", message=f"Modelo openWakeWord não encontrado: {path_str}")
            return 1
        oww = Model(wakeword_model_paths=[path_str])
        threshold = 0.74
        chunk = 1280
        sr = int(getattr(config, "SAMPLE_RATE", 16000) or 16000)
        _emit("wake_ready", word=str(word))

        audio_q: "_q.Queue[np.ndarray]" = _q.Queue(maxsize=32)

        def callback(indata: np.ndarray, _frames: int, _t: Any, _status: Any) -> None:
            try:
                audio_q.put_nowait(indata.copy().flatten())
            except _q.Full:
                pass

        with sd.InputStream(samplerate=sr, channels=1, dtype="int16", blocksize=chunk, callback=callback):
            cooldown_until = 0.0
            noise_floor = 260.0
            hit_streak = 0
            while True:
                data = audio_q.get()
                now = time.monotonic()
                if now < cooldown_until:
                    hit_streak = 0
                    continue
                energy = _speech_energy(data)
                gate = max(320.0, noise_floor * 1.9)
                if energy < gate:
                    # Silêncio/ruído de fundo: adapta piso de ruído e zera sequência de disparo
                    noise_floor = 0.98 * noise_floor + 0.02 * energy
                    hit_streak = 0
                    oww.predict(data)
                    continue
                pred = oww.predict(data)
                score = max(float(v) for v in pred.values()) if pred else 0.0
                if score >= threshold:
                    hit_streak += 1
                    if hit_streak >= 2:  # exige 2 quadros seguidos (~160 ms) para evitar falsos positivos
                        hit_streak = 0
                        cooldown_until = now + 3.5
                        _emit("wake_detected", word=str(word), score=round(score, 3))
                        oww.reset()
                else:
                    hit_streak = 0
    except Exception as exc:
        _emit("error", message=f"Falha no openWakeWord: {exc}")
        return 1
    finally:
        try:
            os.close(lock_fd)
        except OSError:
            pass


def main() -> int:
    parser = argparse.ArgumentParser(description="Helper opcional de voz/STT/wake para o Antigravity SDK no Konstela")
    parser.add_argument("--kepler-dir", default="")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--info", action="store_true")
    group.add_argument("--listen", action="store_true")
    group.add_argument("--speak", action="store_true")
    group.add_argument("--wake", action="store_true")
    group.add_argument("--brains", action="store_true")
    group.add_argument("--brain-key", metavar="PROVIDER")
    parser.add_argument("--whisper", default="")
    parser.add_argument("--voice", default="")
    parser.add_argument("--speed", type=float, default=-1.0)
    args = parser.parse_args()

    kdir = Path(args.kepler_dir) if args.kepler_dir else None
    if args.info:
        return cmd_info(kdir)
    if args.listen:
        return cmd_listen(kdir, whisper_model=args.whisper)
    if args.wake:
        return cmd_wake(kdir)
    if args.brains:
        return cmd_brains(kdir)
    if args.brain_key:
        return cmd_brain_key(kdir, args.brain_key)
    return cmd_speak(kdir, voice=args.voice, speed=args.speed)


if __name__ == "__main__":
    raise SystemExit(main())
