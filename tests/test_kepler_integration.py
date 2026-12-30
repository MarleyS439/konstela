import json
import os
import sys
import tempfile
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from PySide6.QtCore import QCoreApplication

from konstela.ai import kepler_bridge
import main


_app = QCoreApplication.instance() or QCoreApplication([])


def test_kepler_disabled_by_default_and_persists():
    with tempfile.TemporaryDirectory(prefix="konstela-kepler-") as td:
        store = main.Store(Path(td))
        assert store.keplerEnabled is False
        store.setKeplerEnabled(True)
        assert store.keplerEnabled is True

        reloaded = main.Store(Path(td))
        assert reloaded.keplerEnabled is True
        reloaded.setKeplerEnabled(False)
        assert reloaded.keplerEnabled is False


def test_kepler_bridge_discovery_via_env():
    with tempfile.TemporaryDirectory(prefix="konstela-kdir-") as td:
        kdir = Path(td)
        (kdir / "main.py").write_text("# kepler", encoding="utf-8")
        (kdir / "run.sh").write_text("#!/bin/sh\n", encoding="utf-8")
        prev = os.environ.get("KONSTELA_KEPLER_DIR")
        prev_ag = os.environ.get("KONSTELA_ANTIGRAVITY")
        os.environ["KONSTELA_KEPLER_DIR"] = str(kdir)
        os.environ["KONSTELA_ANTIGRAVITY"] = "0"
        try:
            found = kepler_bridge.find_kepler_dir()
            assert found == kdir
            cmd = kepler_bridge.kepler_command(kdir)
            assert cmd[-2:] == ["--bridge", "--konstela"]
        finally:
            if prev is None:
                os.environ.pop("KONSTELA_KEPLER_DIR", None)
            else:
                os.environ["KONSTELA_KEPLER_DIR"] = prev
            if prev_ag is None:
                os.environ.pop("KONSTELA_ANTIGRAVITY", None)
            else:
                os.environ["KONSTELA_ANTIGRAVITY"] = prev_ag


def test_kepler_client_events_and_lazy_start():
    with tempfile.TemporaryDirectory(prefix="konstela-client-") as td:
        store = main.Store(Path(td))
        client = main.KeplerClient(store)
        assert client.running is False

        # Com opção desligada, ensureStarted não deve iniciar nada
        client.ensureStarted()
        assert client.running is False

        actions = []
        requests = []
        client.browserActionRequested.connect(lambda a: actions.append(dict(a)))
        client.browserRequestReceived.connect(lambda rid, k, p: requests.append((rid, k, dict(p))))

        client._handle_event({"type": "state", "brain": "qwen3", "mode": "hibrido"})
        assert client.modelName == "qwen3"
        assert client.mode == "hibrido"

        client._handle_event({"type": "user", "text": "resuma"})
        client._handle_event({"type": "reply", "note": ""})
        client._handle_event({"type": "text", "delta": "Resumo "})
        client._handle_event({"type": "text", "delta": "pronto."})
        client._handle_event({
            "type": "search_results",
            "query": "kde",
            "engine": "DuckDuckGo",
            "results": [{"title": "KDE", "snippet": "Desktop", "url": "https://kde.org"}],
        })
        client._flush_messages()
        assert len(client.messages) == 3
        assert client.messagesModel.rowCount() == 3
        assert client.messages[1]["text"] == "Resumo pronto."
        assert client.messages[2]["kind"] == "search"

        client._handle_event({"type": "browser_action", "action": "tab", "op": "new"})
        client._handle_event({"type": "browser_request", "id": 7, "kind": "get_page"})
        assert actions[0]["op"] == "new"
        assert requests == [(7, "get_page", {"type": "browser_request", "id": 7, "kind": "get_page"})]

        client._handle_event({
            "type": "details",
            "brain": "local",
            "models": [{"name": "qwen2.5:3b", "size": "2.0 GB"}],
            "brains": [{"name": "gemini", "label": "Gemini", "configured": True, "model": "gemini-2.5-flash"}],
        })
        assert len(client.models) == 1
        assert client.models[0]["name"] == "qwen2.5:3b"
        assert client.brain == "local"

        store.setKeplerEnabled(True)
        sent = []
        client.ensureStarted = lambda: setattr(client, "_running", True)
        client._send_json = lambda p: sent.append(p)
        client.setMode("hibrido")
        client.setModel("qwen2.5:3b")
        assert sent[0]["text"] == "/hybrid"
        assert sent[1] == {"type": "switch_brain", "provider": "local", "model": "qwen2.5:3b"}
        client.setBrainModel("gemini", "gemini-2.5-flash")
        assert sent[2] == {"type": "switch_brain", "provider": "gemini", "model": "gemini-2.5-flash"}

        previews = []
        client.linkPreview.connect(lambda u, t, d, f: previews.append((u, t, d, f)))
        client._handle_event({"type": "preview", "url": "https://kde.org", "title": "KDE", "description": "Community", "favicon": ""})
        client.requestLinkPreview("https://kde.org")
        assert len(previews) == 2
        assert previews[1][1] == "KDE"

        # Buscadores do Konstela + sincronização no hello + filtro de hosts bloqueados
        assert store.resolveSearchUrl("notebook", "bing").startswith("https://www.bing.com/search?q=notebook")
        assert store.resolveSearchUrl("notebook", "duckduckgo").startswith("https://duckduckgo.com/?q=notebook")
        assert store.resolveSearchUrl("notebook", "br").startswith("https://search.brave.com/search?q=notebook")
        hello = client._hello_payload()
        assert hello["type"] == "konstela_hello"
        assert any(e["id"] == "ddg" for e in hello["engines"])

        adblock = main.AdBlocker(store, Path(td))
        adblock._block.add("ads.exemplo.com")
        assert adblock.isHostBlocked("https://ads.exemplo.com/promo") is True
        assert adblock.isHostBlocked("https://loja.exemplo.com/produto") is False
        store.setAdblockAllowed("ads.exemplo.com", True)
        assert adblock.isHostBlocked("https://ads.exemplo.com/promo") is False

        # Estado de voz (listening/speaking/fim de fala)
        client._handle_event({"type": "status", "activity": "listening", "speaking": True, "levels": [1, 3, 6]})
        assert client.listening is True
        assert client.statusSpeaking is True
        assert client.speakingReply is False
        assert client.levels == [1, 3, 6]

        client._handle_event({"type": "status", "activity": "working", "label": "Entendendo sua fala…", "levels": []})
        assert client.listening is False
        assert client.statusSpeaking is False
        assert client.statusLabel == "Entendendo sua fala…"

        client._handle_event({"type": "status", "activity": "speaking", "levels": [2, 5, 4]})
        assert client.speakingReply is True
        assert client.statusSpeaking is True

        # Configurações de voz e fallback de API
        client._handle_event({
            "type": "details",
            "brain": "gemini",
            "models": [{"name": "qwen2.5:3b", "size": "2.0 GB"}],
            "brains": [{"name": "gemini", "label": "Gemini", "configured": True, "model": "gemini-3.5-flash"}],
            "voice": "pt_BR-cadu-medium",
            "voices": [{"id": "pt_BR-cadu-medium", "label": "PT-BR · Cadu"}],
            "voice_speed": 1.15,
            "whisper": "small",
            "whisper_models": [{"name": "base", "text": "rápido"}, {"name": "small", "text": "preciso"}],
        })
        assert client.voice == "pt_BR-cadu-medium"
        assert abs(client.voiceSpeed - 1.15) < 0.01
        assert client.whisperModel == "small"
        client.setVoiceSettings("pt_BR-faber-medium", 1.15, "base")
        assert sent[-1]["type"] == "voice_settings"
        assert sent[-1]["voice"] == "pt_BR-faber-medium"

        before_msgs = len(client.messages)
        client._handle_event({"type": "notice", "text": "Respondo com o modelo local (qwen2.5:3b).", "style": "warn"})
        client._handle_event({
            "type": "api_fallback",
            "provider": "gemini",
            "label": "Gemini",
            "failed_model": "gemini-3.5-flash-lite",
            "alternatives": ["gemini-2.5-flash-lite", "gemini-2.5-flash"],
            "local_model": "qwen2.5:3b",
        })
        # Deve unificar o aviso anterior no único cartão de fallback, com local como fallback padrão primeiro
        assert len(client.messages) == before_msgs + 1
        items = client.messages[-1]["items"]
        assert items[0]["provider"] == "local"
        assert items[0]["model"] == "qwen2.5:3b"
        assert items[0]["is_default"] is True
        assert items[1]["model"] == "gemini-2.5-flash-lite"
        assert items[1]["recommended"] is True

        client.switchFallbackModel("gemini", "gemini-2.5-flash-lite")
        assert sent[-1]["type"] == "fallback_switch"
        assert sent[-1]["provider"] == "gemini"
        assert sent[-1]["model"] == "gemini-2.5-flash-lite"
        assert sent[-1]["retry"] is True

        # Microfone: toggleListen aguarda status real e cancel limpa listening mesmo ocioso
        client._running = True
        client._busy = False
        client._speaking_reply = False
        client.toggleListen({})
        assert sent[-1]["type"] == "listen"
        assert client.listening is False
        assert client.statusLabel == "Abrindo microfone…"
        client._handle_event({"type": "status", "activity": "listening", "speaking": False, "levels": [0, 0]})
        assert client.listening is True
        client.cancel()
        assert sent[-1]["type"] == "cancel"
        assert client.listening is False


if __name__ == "__main__":
    test_kepler_disabled_by_default_and_persists()
    test_kepler_bridge_discovery_via_env()
    test_kepler_client_events_and_lazy_start()
    print("OK")
