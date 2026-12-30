// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtWebEngine
import QtWebChannel
import org.kde.kirigami as Kirigami
import "Text.js" as T

// Uma aba: o WebEngineView, a página inicial (aba vazia) e as telas de problema
// (erro de rede, certificado inválido) por cima.
Item {
    id: tab

    property alias view: web
    property alias profile: web.profile
    property var store
    property var passwords
    property var security
    property var adblock
    property bool incognito: false
    property string brandIcon: ""
    // Grupo de abas (atribuído por Main.qml ao agrupar; vazio = aba sem grupo)
    property string tabGroupId: ""
    property string tabGroupName: ""
    property string tabGroupColor: ""
    property bool tabGroupCollapsed: false
    // "Suspender grupo": tira a página da memória; ela recarrega quando você voltar
    function suspend() {
        if (canSleep && !visible) web.lifecycleState = WebEngineView.LifecycleState.Discarded
    }
    property url initialUrl
    readonly property bool isBlank: !pending && (web.url.toString() === "" || web.url.toString() === "about:blank")
    // Aba restaurada que ainda não carregou: guarda endereço e título até você abri-la
    property url lazyUrl
    property string lazyTitle: ""
    readonly property bool pending: lazyUrl.toString() !== ""
    readonly property string pageUrl: pending ? lazyUrl.toString() : web.url.toString()
    readonly property string pageTitle: pending ? lazyTitle : T.clean(web.title)
    readonly property string host: isBlank ? "" : hostOf(web.url.toString())
    // Senhas são guardadas por origem (esquema + host + porta), não só por host.
    readonly property string origin: isBlank ? "" : originOf(web.url.toString())
    // Certificado inválido aceito manualmente neste host (vale até fechar o navegador)
    // Chave separada na aba anônima: uma exceção aceita lá não aparece nas janelas normais
    readonly property string overrideKey: (incognito ? "private:" : "") + host
    readonly property bool certOverridden: security !== null && (security.overridden, security.isOverridden(overrideKey))
    property bool loginFormPresent: false
    property var permissions: null        // Permissions (main.py)
    property var securityLog: null        // SecurityLog (main.py)

    // Identidade da aba para as permissões ("desta vez" vale só para esta aba)
    property string tabId: ""

    // ---- repouso (gerenciado por Main.qml): congelada = sem processador; descartada = fora da
    // memória, recarrega ao voltar para ela
    property real lastActive: Date.now()
    // Quanto a aba é usada: cada vez que vira a atual soma 1, e o total cai pela metade a cada
    // 30 min sem uso (frequência com decaimento, como nos caches LRFU). Abas a que você volta
    // sempre valem mais e são as últimas a sair da memória.
    property real useScore: 0
    property real useAt: Date.now()
    property int hotChecks: 0          // medições seguidas gastando processador em segundo plano
    property bool hotNow: false
    readonly property real useHalfLife: 30 * 60000
    function useValue(now) { return useScore * Math.pow(0.5, (now - useAt) / useHalfLife) }
    function touchUse(now) { useScore = useValue(now) + 1; useAt = now; hotChecks = 0 }
    property bool hasUnsavedInput: false
    property bool keepAwake: false     // travada pelo gerenciador de tarefas: não suspende nem é descartada
    readonly property bool sleeping: pending || (!isBlank && web.lifecycleState !== WebEngineView.LifecycleState.Active)
    readonly property bool discarded: pending || (!isBlank && web.lifecycleState === WebEngineView.LifecycleState.Discarded)
    // Nunca dorme: travada, tocando som ou vídeo, usando câmera/microfone/tela, carregando
    readonly property bool canSleep: !isBlank && !pending && !keepAwake && !capturing && !web.recentlyAudible && !web.loading
                                     && !(hasMedia && media.playing === true)
    function wake() {
        lastActive = Date.now()
        if (pending) {
            web.url = lazyUrl
            lazyUrl = ""
            return
        }
        // Aba vazia segue congelada: load() a reativa quando você abrir um endereço
        if (web.lifecycleState !== WebEngineView.LifecycleState.Active && !isBlank)
            web.lifecycleState = WebEngineView.LifecycleState.Active
    }

    // A página inicial é QML: a aba em branco em segundo plano não precisa do processo do
    // Chromium rodando (~18 MB). Fica congelada, e o compressor (sandbox.py) leva a memória dela
    // para o zram. Descartar ("Discarded") seria mais leve, mas a página descartada nunca mais
    // recebe favicon (defeito do QtWebEngine 6.12): toda aba aberta a partir dela ficaria sem ícone.
    Timer {
        interval: 1500
        running: tab.isBlank && !web.loading && !web.canGoBack && !web.canGoForward
                 && web.lifecycleState === WebEngineView.LifecycleState.Active
        onTriggered: if (tab.isBlank && !web.visible) web.lifecycleState = WebEngineView.LifecycleState.Frozen
    }
    // Texto digitado e não enviado se perderia ao descartar: confere enquanto a aba está ativa
    // (no mundo isolado do Konstela, que a página não enxerga)
    function checkUnsavedInput() {
        if (web.lifecycleState !== WebEngineView.LifecycleState.Active || isBlank) return
        web.runJavaScript("[...document.querySelectorAll('input,textarea,select')].some(e => !e.disabled && e.type !== 'hidden'"
            + " && (e.type === 'checkbox' || e.type === 'radio' ? e.checked !== e.defaultChecked"
            + " : e.tagName === 'SELECT' ? [...e.options].some(o => o.selected !== o.defaultSelected)"
            + " : e.value !== e.defaultValue)) || !!document.querySelector('[contenteditable]:not([contenteditable=false]):focus')",
            WebEngineScript.ApplicationWorld, r => tab.hasUnsavedInput = r === true)
    }
    onOriginChanged: if (permissions) permissions.hold(tabId, origin, incognito)
    Component.onDestruction: {
        if (certError) {
            const err = certError
            certError = null
            try { err.rejectCertificate() } catch (e) {}
        }
        heldGrants = []
        try { web.stop() } catch (e) {}
        if (permissions) permissions.release(tabId)
    }

    // ---- captura (câmera, microfone, tela) liberada para o site desta aba
    readonly property var captureState: permissions && origin ? (permissions.live, permissions.liveFor(origin, incognito)) : ({})
    readonly property bool usingCamera: captureState.camera === true
    readonly property bool usingMic: captureState.mic === true
    readonly property bool usingScreen: captureState.screen === true
    readonly property bool capturing: usingCamera || usingMic || usingScreen
    function stopCapture() { if (permissions && origin) permissions.stop(origin, incognito) }
    // Objetos dos pedidos concedidos nesta aba: revogar por eles encerra a captura na hora
    property var heldGrants: []            // [{permission, origin, type}]
    function keepGrant(permission, origin, type) {
        heldGrants = heldGrants.concat([{ permission: permission, origin: origin, type: type }])
    }
    function dropGrants(origin, types) {
        const keep = []
        for (const g of heldGrants) {
            if (g.origin === origin && types.indexOf(g.type) >= 0) g.permission.reset()
            else keep.push(g)
        }
        heldGrants = keep
    }

    // ---- detecção de comportamento anômalo
    // alert: página de segurança por cima do site; notice: faixa discreta (gravidade média)
    property var alert: null
    property var notice: null
    signal securityLogRequested()
    property var reported: ({})            // um aviso de cada tipo por página
    property var permissionDenials: []     // horários das recusas desta página (contra insistência)

    function anomaly(kind, info) {
        info = info || {}
        if (tab.reported[kind] && !info.repeat) return
        const r = Object.assign({}, tab.reported); r[kind] = true; tab.reported = r
        const site = info.host || tab.host || "este site"
        const cat = {
            "hidden-field": {
                severity: "alta", title: "Tentativa de roubo de senha bloqueada",
                summary: "Este site tentou receber sua senha salva num campo escondido.",
                happened: "Você pediu para preencher o login, mas o campo de senha não estava visível de verdade: "
                          + (info.reason || "motivo desconhecido") + ". Esse é o truque usado para a própria página ler a senha "
                          + "sem você perceber (clickjacking).",
                did: "Não preencheu nada. Sua senha continua guardada no KWallet e não chegou à página.",
                advice: ["Não digite sua senha nesta página.",
                         "Se chegou aqui por um link (e-mail, mensagem, anúncio), feche a aba e acesse o site digitando o endereço.",
                         "Se o site for legítimo e isso se repetir, avise o responsável pelo site."] },
            "forged-submit": {
                severity: "média", title: "O site simulou envios de login",
                summary: "A página disparou envios de formulário de login falsos, sem você clicar nem teclar.",
                happened: "Scripts de " + site + " simularam o envio de um formulário com senha várias vezes. Sites legítimos não "
                          + "fazem isso: é uma forma de fazer o navegador oferecer salvar senhas escolhidas pelo site.",
                did: "Ignorou todos os envios simulados. Nenhuma oferta de salvar senha foi feita por causa deles.",
                advice: ["Desconfie de pedidos para salvar senha nesta página.",
                         "Confira no painel lateral (Senhas) se não há logins que você não reconhece."] },
            "download-traversal": {
                severity: "alta", title: "Download perigoso bloqueado",
                summary: "O site tentou gravar um arquivo fora da sua pasta de Downloads.",
                happened: "O download pedia o caminho “" + (info.raw || "") + "”, que sai da pasta de Downloads. "
                          + "Um arquivo gravado em outro lugar (por exemplo, na pasta de inicialização automática) "
                          + "pode ser executado sozinho na próxima vez que você entrar na sessão.",
                did: "Cancelou o download. Nenhum arquivo foi criado.",
                advice: ["Não baixe arquivos deste site.",
                         "Se você confia no site, avise o responsável: o servidor está enviando nomes de arquivo inválidos."] },
            "userinfo-url": {
                severity: "alta", title: "Endereço disfarçado bloqueado",
                summary: "Este endereço tenta se passar por outro site.",
                happened: "Antes do “@” havia “" + (info.userinfo || "") + "”. Esse trecho é só um nome de usuário: "
                          + "o site de verdade é “" + site + "”. É um truque clássico de phishing para parecer, por exemplo, o seu banco.",
                did: "Não abriu a página.",
                advice: ["Se você esperava outro site, não continue.",
                         "Acesse sites importantes digitando o endereço ou pelos favoritos, nunca por links recebidos."] },
            "local-art": {
                severity: "média", title: "O site tentou mostrar um arquivo do seu computador",
                summary: "A página indicou um arquivo local como capa da mídia.",
                happened: "A capa informada era “" + (info.src || "") + "”. Mostrar arquivos locais na interface permitiria "
                          + "ao site descobrir que arquivos existem no seu computador.",
                did: "Ignorou a capa. Nenhum arquivo local foi lido.",
                advice: ["Nenhuma ação necessária. Se isso se repetir neste site, desconfie dele."] },
            "permission-spam": {
                severity: "média", title: "Pedidos de permissão em excesso",
                summary: "A página insistiu em pedir “" + (info.what || "um recurso") + "” depois de você recusar.",
                happened: "Foram " + (info.count || 0) + " pedidos em pouco tempo. Pedidos repetidos servem para cansar você até clicar em Permitir.",
                did: "Recusou automaticamente os próximos pedidos desta aba até ela recarregar.",
                advice: ["Se você quer mesmo liberar, recarregue a página e responda o pedido."] },
            "download-burst": {
                severity: "média", title: "Downloads em excesso bloqueados",
                summary: "A página tentou baixar muitos arquivos de uma vez.",
                happened: site + " começou vários downloads seguidos sem você pedir cada um.",
                did: "Cancelou os downloads além do terceiro em 15 segundos.",
                advice: ["Confira a pasta de Downloads e apague o que você não reconhece."] },
        }[kind]
        if (!cat) return
        const url = info.url || web.url.toString()
        const stamp = tab.securityLog
            ? tab.securityLog.report({ kind: kind, severity: cat.severity, title: cat.title, host: site, url: url,
                                       summary: cat.summary, details: info.details || info.reason || "" }, tab.incognito)
            : new Date().toLocaleString(Qt.locale(), "dd/MM/yyyy HH:mm:ss")
        const a = Object.assign({ kind: kind, time: stamp, info: info, details: info.details || "",
                                  facts: ["Site", site, "Endereço", kind === "userinfo-url" ? T.clean(url) : T.displayUrl(url), "Quando", stamp,
                                          "Evento", kind, "Aba", tab.incognito ? "anônima (registro só na memória)" : "normal"] }, cat)
        if (cat.severity === "alta") { tab.alert = a; tab.notice = null }
        else tab.notice = a
    }

    property var netError: null      // {code, url, host, kind}
    property var certError: null     // WebEngineCertificateError adiado
    property var certInfo: ({})

    signal newWindowRequested(var request)
    signal permissionRequested(var permission)
    signal fullScreenToggled(bool on)
    signal closeRequested()
    signal loginSubmitted(string host, string user, string password)
    signal openInNewTabRequested(url target)
    signal inspectRequested(bool fromMenu)
    signal contextMenuRequested(var info)
    // Upload (<input type=file>): a janela mostra o seletor limitado às pastas acessíveis
    signal uploadFileRequested(var request, bool multi, bool folder)
    signal saveFileRequested(var request)

    // "Bloquear elemento" (botão direito): o seletor escolhido vira regra deste site
    signal elementBlocked(string rule)
    function pickElement(x, y) {
        if (!tab.adblock || isBlank) return
        const z = Number(web.zoomFactor) || 1
        const nx = Number(x) / z
        const ny = Number(y) / z
        if (!isFinite(nx) || !isFinite(ny)) return
        web.runJavaScript(tab.adblock.pickerScript() + "(" + nx + "," + ny + ")", WebEngineScript.ApplicationWorld)
    }

    // Imprimir: gera o PDF da página e entrega ao portal de impressão do Plasma
    property string printingPath: ""
    property var printer: null
    function printPage(portal) {
        if (printingPath) return
        printer = portal
        printingPath = portal.tempPath()
        web.printToPdf(printingPath)
    }
    signal screenShareRequested(var request)
    property bool screenSharePending: false
    Timer {
        id: screenShareTimeout
        interval: 30000
        onTriggered: tab.screenSharePending = false
    }
    onUsingScreenChanged: if (usingScreen) {
        screenSharePending = false
        screenShareTimeout.stop()
    }
    function requestScreenShare(request) {
        if (!visible || usingScreen || screenSharePending) {
            request.cancel()
            return
        }
        screenSharePending = true
        screenShareTimeout.restart()
        screenShareRequested(request)
    }
    function finishScreenShareRequest(selected) {
        if (selected) {
            screenShareTimeout.restart()  // espera o estado de captura real; o temporizador é a reserva
            return
        }
        screenSharePending = false
        screenShareTimeout.stop()
    }

    // "Inspecionar" do menu do botão direito: o Main abre as ferramentas e repete a ação
    Connections {
        target: web.action(WebEngineView.InspectElement)
        // Só vem do menu de contexto: há um pedido de menu válido para o "Inspecionar" repetido
        function onTriggered() { tab.inspectRequested(true) }
    }
    function viewSource() {
        if (!isBlank) openInNewTabRequested("view-source:" + web.url.toString())
    }

    // Fade rápido ao trocar para esta aba
    onVisibleChanged: if (visible) fadeIn.restart()
    NumberAnimation {
        id: fadeIn
        target: tab
        property: "opacity"
        from: 0.4
        to: 1
        duration: Kirigami.Units.shortDuration
        easing.type: Easing.OutQuad
    }

    // Host e origem pela autoridade inteira (o que vem antes do "@" é usuário/senha, não o site)
    function hostOf(u) { return T.urlParts(u).host }
    function originOf(u) { return T.urlParts(u).origin }

    function load(target) {
        netError = null
        // Saindo da tela de certificado inválido para outro endereço: recusa o certificado
        // (o pedido adiado precisa de resposta) e tira o aviso
        if (certError) {
            const err = certError
            certError = null
            err.rejectCertificate()
        }
        if (web.lifecycleState !== WebEngineView.LifecycleState.Active)       // aba vazia congelada
            web.lifecycleState = WebEngineView.LifecycleState.Active
        web.url = target
        web.forceActiveFocus()
    }

    // ------------------------------------------------- mídia (áudio/vídeo da página)
    property bool hasMedia: false
    property var media: ({})       // {count, playing, title, artist, art, time, duration}

    // Nível da saída de áudio (0..1) para a onda atrás da barra de endereço. Medido DENTRO da página
    // pela Web Audio, ligada ao próprio elemento que toca — é a saída real do que você ouve (vale
    // até para DRM? não: mídia protegida/cross-origin sem CORS fica zerada, e a onda mostra o repouso).
    property real audioLevel: 0
    property real audioTone: 0             // 0 = grave, 1 = agudo (desloca a cor da onda)
    property bool waveActive: false        // Main liga quando: a aba está tocando som + waves ligadas
    onWaveActiveChanged: { waveSetup(waveActive); if (!waveActive) { audioLevel = 0; audioTone = 0 } }

    // Só mídia de verdade: elementos com fonte de URL (currentSrc/src). Fluxos de MediaStream
    // (srcObject) — o áudio remoto das chamadas de Discord/Meet/Teams/WhatsApp — ficam de fora, para
    // o botão de mídia valer só para mídia e NÃO aparecer/sumir conforme a voz vai e vem na chamada.
    // A aba ainda mostra o indicador de som e o botão de silenciar na barra lateral de abas.
    readonly property string mediaStateJs: "(function(){const m=[...document.querySelectorAll('video,audio')].filter(e=>e.currentSrc||e.src);"
        + "const md=navigator.mediaSession&&navigator.mediaSession.metadata;"
        // Capa: escolhe a maior resolução do artwork e busca a imagem na rede DENTRO da página
        // (fetch→blob→dataURL), guardando embutida em window.__konstelaArt. O chrome nunca vai à
        // rede; só recebe data:image. Imagem grande demais (>4 MB) é ignorada — tanto a baixada por
        // fetch quanto a data:image que a própria página injeta no metadata (senão seria DoS de memória).
        + "const aw=md&&md.artwork?md.artwork.slice().sort((a,b)=>(parseInt(a.sizes)||0)-(parseInt(b.sizes)||0)):[];"
        + "const asrc=aw.length?String(aw[aw.length-1].src):'';"
        + "if(asrc!==window.__konstelaArtSrc){window.__konstelaArtSrc=asrc;window.__konstelaArt='';"
        + "if(/^data:image\\//i.test(asrc)&&asrc.length<6e6)window.__konstelaArt=asrc;"
        + "else if(/^https?:/i.test(asrc))fetch(asrc).then(r=>r.ok?r.blob():null).then(b=>{if(b&&/^image\\//.test(b.type)&&b.size<4e6){const fr=new FileReader();fr.onload=()=>{window.__konstelaArt=fr.result};fr.readAsDataURL(b)}}).catch(()=>{});}"
        + "const live=m.filter(e=>!e.paused&&e.readyState>0);"
        // o elemento certo: o que toca com áudio; senão qualquer um tocando; senão o último que
        // você comandou (se ainda existe); senão o de maior duração. Evita pegar prévia muda/anúncio.
        + "const p=live.filter(e=>!e.muted&&e.volume>0)[0]||live[0]"
        + "||(window.__konstelaLast&&m.includes(window.__konstelaLast)?window.__konstelaLast:null)"
        + "||m.slice().sort((a,b)=>(b.duration||0)-(a.duration||0))[0];"
        + "const dur=p&&isFinite(p.duration)&&p.duration>0?p.duration:0;"      // duração ao vivo (Infinity) vira 0 → sem barra
        + "const t=p?Math.max(0,Math.min(p.currentTime||0,dur||Infinity)):0;"   // tempo nunca passa da duração
        + "return {count:m.length,playing:live.length>0,title:md&&md.title?String(md.title):'',artist:md&&md.artist?String(md.artist):'',"
        + "album:md&&md.album?String(md.album):'',"
        + "art:window.__konstelaArt||'',"
        + "time:t,duration:dur,video:!!(p&&p.tagName==='VIDEO'),"
        + "canSeek:!!(p&&dur>0),loop:!!(p&&p.loop)}})()"

    function refreshMedia() {
        if (isBlank) return
        web.runJavaScript(mediaStateJs, r => {
            if (!r) return
            // Capa: só imagem embutida (data:image/…). Imagens da rede são bloqueadas pela interface
            // e arquivos locais (file:, qrc:) denunciariam o que existe no seu computador. Também corta
            // data:image gigante (>~4 MB) que a página injete no metadata, por robustez (DoS de memória).
            if (r.art && (!/^data:image\//i.test(r.art) || r.art.length > 6000000)) {
                if (/^(file|qrc|filesystem|blob):/i.test(r.art)) tab.anomaly("local-art", { src: r.art.slice(0, 300) })
                r.art = ""
            }
            tab.media = r
            if (r.count === 0) tab.hasMedia = false       // sem elemento de mídia com URL: não é mídia
            else if (r.playing) tab.hasMedia = true
        })
    }
    function mediaToggle() {
        web.runJavaScript("(function(){const m=[...document.querySelectorAll('video,audio')];const pl=m.filter(e=>!e.paused);"
            + "if(pl.length){window.__konstelaLast=pl[0];pl.forEach(e=>e.pause());return false}"
            + "const t=window.__konstelaLast&&m.includes(window.__konstelaLast)?window.__konstelaLast:m.slice().sort((a,b)=>(b.duration||0)-(a.duration||0))[0];"
            + "if(t){t.play();return true}return null})()", r => refreshMedia())
    }
    function mediaSeek(seconds) {
        const delta = Number(seconds)
        if (!isFinite(delta)) return
        web.runJavaScript("(function(){const m=[...document.querySelectorAll('video,audio')];"
            + "const p=m.find(e=>!e.paused)||window.__konstelaLast||m[0];if(p)p.currentTime=Math.max(0,p.currentTime+(" + delta + "))})()",
            r => refreshMedia())
    }
    function mediaSeekTo(seconds) {
        const target = Number(seconds)
        if (!isFinite(target) || target < 0) return
        web.runJavaScript("(function(){const m=[...document.querySelectorAll('video,audio')];"
            + "const p=m.find(e=>!e.paused)||window.__konstelaLast||m[0];if(p)p.currentTime=" + target + "})()",
            r => refreshMedia())
    }
    function mediaPause() {
        web.runJavaScript("document.querySelectorAll('video,audio').forEach(e=>{if(!e.paused){window.__konstelaLast=e;e.pause()}})",
                          r => refreshMedia())
    }
    // Repetir: liga/desliga o loop do elemento que está tocando (recurso genérico, vale em qualquer
    // site com <video>/<audio> — independe de o site ter controles de playlist próprios)
    function mediaSetLoop(on) {
        web.runJavaScript("(function(){const m=[...document.querySelectorAll('video,audio')];"
            + "const p=m.find(e=>!e.paused)||window.__konstelaLast||m[0];if(p)p.loop=" + (on ? "true" : "false") + "})()",
            r => refreshMedia())
    }

    // Define o controlador do medidor de áudio na página (uma vez). Trava de origem (safe): só liga a
    // Web Audio em elementos do mesmo site, com CORS, ou MSE/blob/WebRTC — nunca em mídia cross-origin
    // crua, que a Web Audio silenciaria. Assim ligar a onda JAMAIS deixa um site sem som. Roda no
    // sandbox do renderizador e não grava áudio do sistema. Quem amostra é o host (Timer abaixo), não
    // o requestAnimationFrame da página — que o Chromium congela em abas de segundo plano. Por isso a
    // aba que toca continua pulsando mesmo quando você troca de aba.
    function waveSetup(on) {
        if (isBlank || !on) return
        web.runJavaScript("(function(){try{if(window.__kWave)return;var L=location.origin;"
            + "function safe(e){try{if(e.crossOrigin==='anonymous'||e.crossOrigin==='use-credentials')return true;"
            + "var s=e.currentSrc||e.src||'';if(!s)return !!e.srcObject;"
            + "if(/^(blob:|data:|mediasource:)/i.test(s))return true;"
            + "try{return new URL(s,L).origin===L;}catch(_){return false;}}catch(_){return false;}}"
            + "var AC=window.AudioContext||window.webkitAudioContext;"
            + "var W={ac:null,nodes:[],hooked:(window.WeakSet?new WeakSet():null),level:0,tone:0};"
            + "W.ensure=function(){if(AC){if(!W.ac)W.ac=new AC();if(W.ac.state==='suspended')W.ac.resume().catch(function(){});}return W.ac;};"
            + "W.hook=function(e){if(!AC||!W.hooked||W.hooked.has(e)||!safe(e))return;try{W.ensure();"
            + "var s=W.ac.createMediaElementSource(e);var a=W.ac.createAnalyser();a.fftSize=256;a.smoothingTimeConstant=0.25;"
            + "s.connect(a);a.connect(W.ac.destination);W.hooked.add(e);"
            + "W.nodes.push({a:a,td:new Uint8Array(a.fftSize),fd:new Uint8Array(a.frequencyBinCount),e:e});}"
            + "catch(_){if(W.hooked)W.hooked.add(e);}};"
            + "W.sample=function(){"
            + "var pl=[].slice.call(document.querySelectorAll('video,audio')).filter(function(e){return !e.paused&&!e.muted&&e.volume>0&&e.readyState>0;});"
            + "if(pl.length){W.ensure();pl.forEach(W.hook);}var pk=0,lo=0,hi=0;"
            + "for(var i=0;i<W.nodes.length;i++){var n=W.nodes[i];if(n.e.paused||n.e.muted)continue;"
            + "n.a.getByteTimeDomainData(n.td);var mx=0;for(var j=0;j<n.td.length;j++){var v=Math.abs(n.td[j]-128)/128;if(v>mx)mx=v;}if(mx>pk)pk=mx;"
            + "n.a.getByteFrequencyData(n.fd);var bc=n.fd.length;"
            + "for(var k=1;k<bc;k++){if(k<bc*0.16)lo+=n.fd[k];else if(k>bc*0.33)hi+=n.fd[k];}}"
            + "W.level=pk>W.level?pk:(W.level*0.55+pk*0.45);"
            + "var tn=(hi+lo)>0?hi/(hi+lo):W.tone;W.tone=W.tone*0.7+tn*0.3;"
            + "return {l:W.level,t:W.tone};};window.__kWave=W;}catch(_){}})()")
    }
    // O host amostra o nível + tom (~25x/s) enquanto a aba está tocando — vale para abas de segundo
    // plano, cujo requestAnimationFrame o Chromium congelaria.
    Timer {
        interval: 66; repeat: true; running: tab.waveActive && !tab.isBlank
        onTriggered: web.runJavaScript("window.__kWave?window.__kWave.sample():null", r => {
            if (r && typeof r.l === "number" && isFinite(r.l)) {
                tab.audioLevel = Math.max(0, Math.min(1, r.l))
                tab.audioTone = Math.max(0, Math.min(1, r.t || 0))
            } else {
                tab.audioLevel = 0
            }
        })
    }

    Connections {
        target: web
        function onRecentlyAudibleChanged() {
            // Som começou/parou: reavalia a mídia real. Não liga o botão só por estar audível — assim
            // a chamada (que toca voz sem um elemento de mídia com URL) não faz o botão piscar.
            tab.refreshMedia()
        }
    }

    // ------------------------------------------------- erros de rede
    // Códigos de erro do Chromium (net_error_list.h) → texto em português
    function describeNetError(code, host) {
        const h = "<b>" + T.escapeHtml(host) + "</b>"
        switch (code) {
        case -105: case -137:
            return { icon: "network-wired-unavailable", kind: "dns", title: "Site não encontrado",
                     text: "Não foi possível achar o endereço de " + h + ". Confira se digitou certo, ou pesquise pelo nome." }
        case -106:
            return { icon: "network-disconnect", kind: "offline", title: "Sem conexão com a internet",
                     text: "Seu computador está desconectado. Verifique o Wi-Fi ou o cabo. A página vai recarregar sozinha quando a conexão voltar." }
        case -21:
            return { icon: "network-disconnect", kind: "offline", title: "A rede mudou",
                     text: "A conexão de rede mudou enquanto a página carregava." }
        case -102:
            return { icon: "network-server", kind: "server", title: "Conexão recusada",
                     text: h + " recusou a conexão. O site pode estar fora do ar, ou o endereço e a porta estão errados." }
        case -7: case -118:
            return { icon: "chronometer", kind: "server", title: "O site demorou demais para responder",
                     text: h + " não respondeu a tempo. Pode estar sobrecarregado ou fora do ar." }
        case -101: case -100: case -324:
            return { icon: "network-server", kind: "server", title: "A conexão caiu",
                     text: "A conexão com " + h + " foi interrompida antes de a página chegar." }
        case -109:
            return { icon: "network-wired-unavailable", kind: "server", title: "Endereço inalcançável",
                     text: "Não há rota de rede até " + h + "." }
        case -310:
            return { icon: "view-refresh", kind: "server", title: "Redirecionamento em loop",
                     text: h + " redirecionou vezes demais. Limpar os cookies do site costuma resolver." }
        case -20: case -27:
            return { icon: "security-high", kind: "blocked", title: "Página bloqueada",
                     text: "O acesso a " + h + " foi bloqueado." }
        default:
            return { icon: "dialog-warning", kind: "other", title: "Não foi possível abrir a página",
                     text: "Ocorreu um erro ao carregar " + h + "." }
        }
    }

    // Sem internet: tenta de novo sozinho a cada 5 s
    Timer {
        interval: 5000
        repeat: true
        running: tab.netError !== null && tab.netError.kind === "offline" && tab.visible
        onTriggered: web.reload()
    }

    // ---------------------------------------------------------- senhas
    // Nada é preenchido sozinho: só pela chave da barra (ou Ctrl+Shift+L), um gesto na interface
    // do navegador que a página não forja. Antes de pedir a senha ao KWallet, o campo da página
    // passa por uma checagem rigorosa; se não passar, o navegador NÃO preenche no ato: avisa o
    // motivo e pede uma confirmação explícita (fillAnyway) antes de escrever a senha.
    property int pendingRequest: -1
    property string pendingUser: ""
    property bool pendingForce: false
    // A checagem de segurança barrou um preenchimento pedido por você; a janela decide se oferece
    // confirmar assim mesmo (motivo legível em reason).
    signal fillBlocked(string reason, string user)

    function requestFill(user) {
        if (!origin) return
        const want = user || ""
        web.runJavaScript("window.__konstelaCheckFill ? window.__konstelaCheckFill() : ''", WebEngineScript.ApplicationWorld, r => {
            let res = null
            try { res = JSON.parse(r) } catch (e) { return }
            if (!res.ok) {
                // Sem campo nenhum: nada a fazer. Com campo mas reprovado: oferece confirmar
                // assim mesmo (não enche no ato e não dispara o alerta de página inteira).
                if (res.reason) tab.fillBlocked(res.reason, want)
                return
            }
            tab.pendingForce = false
            tab.pendingRequest = Math.floor(Math.random() * 1e9)
            tab.pendingUser = want
            tab.passwords.requestFor(tab.pendingRequest, tab.origin, true)
        })
    }

    // Preencher mesmo com a checagem reprovando: só depois de uma confirmação explícita sua.
    function fillAnyway(user) {
        if (!origin) return
        tab.pendingForce = true
        tab.pendingRequest = Math.floor(Math.random() * 1e9)
        tab.pendingUser = user || ""
        tab.passwords.requestFor(tab.pendingRequest, tab.origin, true)
    }

    // Preenche um valor no campo em foco (o que você clicou com o botão direito). Usado pela geração
    // de senha do menu de contexto. Roda no mundo isolado, igual ao resto do preenchimento.
    function fillActiveField(value) {
        if (isBlank || !value) return
        web.runJavaScript("window.__konstelaFillActive ? window.__konstelaFillActive(" + JSON.stringify(value) + ") : ''",
                          WebEngineScript.ApplicationWorld)
    }

    // Tira o foco de qualquer campo da página (chamado antes de abrir o diálogo de senha mestra): sem
    // isso o Chromium segura o foco do teclado e a pessoa digitaria a senha mestra num campo do site.
    function blurPage() {
        web.runJavaScript("try{var e=document.activeElement;if(e&&e.blur)e.blur();}catch(_){}", WebEngineScript.ApplicationWorld)
    }

    function fill(user, password, force) {
        const script = "window.__konstelaFill ? window.__konstelaFill(" + JSON.stringify(user) + ","
                        + JSON.stringify(password) + "," + (force ? "true" : "false") + ") : ''"
        web.runJavaScript(script, WebEngineScript.ApplicationWorld, r => {
            let res = null
            try { res = JSON.parse(r) } catch (e) { return }
            // Sem força: reprovou de novo no último instante → oferece confirmar. Com força: se ainda
            // assim não deu, o campo sumiu de fato; não insiste.
            if (!res.ok && res.reason && !force) tab.fillBlocked(res.reason, user)
        })
    }

    Connections {
        target: tab.passwords
        function onCredentialsReady(requestId, host, creds) {
            if (requestId !== tab.pendingRequest) return
            tab.pendingRequest = -1
            const force = tab.pendingForce
            tab.pendingForce = false
            if (host !== tab.origin || creds.length === 0) return
            const c = creds.find(c => c.user === tab.pendingUser) || creds[0]
            tab.fill(c.user, c.password, force)
        }
    }

    Connections {
        target: tab.security
        ignoreUnknownSignals: true
        function onCertificateReady(key, info) {
            if (tab.certError && key === tab.hostOf(tab.certError.url.toString()) + ":" + tab.portOf(tab.certError.url.toString()))
                tab.certInfo = info
        }
    }

    function portOf(u) {
        const p = T.urlParts(u)
        return p.port || (p.scheme === "http" ? 80 : 443)
    }

    WebEngineView {
        id: web
        anchors.fill: parent
        visible: !tab.isBlank && tab.netError === null && tab.certError === null && tab.alert === null

        settings.fullScreenSupportEnabled: true
        settings.pluginsEnabled: true                  // visor de PDF embutido (o Chrome real tem)
        settings.pdfViewerEnabled: true
        settings.playbackRequiresUserGesture: false
        settings.screenCaptureEnabled: true
        settings.dnsPrefetchEnabled: !tab.incognito             // anônima: sem resolver links à toa
        settings.webRTCPublicInterfacesOnly: tab.incognito      // anônima: WebRTC não expõe o IP local
        settings.javascriptCanOpenWindows: false        // pop-ups só com clique do usuário
        settings.javascriptCanAccessClipboard: false    // páginas não leem a área de transferência sem permissão
        settings.allowWindowActivationFromJavaScript: false
        settings.allowRunningInsecureContent: false     // sem conteúdo misto ativo (HTTP em página HTTPS)
        settings.localContentCanAccessFileUrls: false   // um .html baixado não lê outros arquivos seus
        settings.localContentCanAccessRemoteUrls: false // um .html baixado não exfiltra dados para a rede
        settings.errorPageEnabled: false                // usamos a nossa tela de erro (ProblemPage)
        settings.forceDarkMode: tab.store.forceDark

        // Como o Chrome: a página recebe QUALQUER combo com Ctrl, menos os atalhos que o navegador
        // reserva. Aceitar o ShortcutOverride faz o Qt entregar a tecla como evento normal ao
        // conteúdo, em vez de acioná-la como atalho da janela — assim os atalhos de edição de todo
        // site (Ctrl+B/I negrito/itálico, Ctrl+Z/Y desfazer/refazer, etc.) chegam ao site. A lista
        // reservada espelha os Shortcut de Main.qml; mantê-las em dia preserva os atalhos do navegador.
        // Combos com Alt/Meta e teclas puras (nav, abas, F-keys) ficam sempre com o navegador.
        readonly property var reservedCtrl: [
            Qt.Key_H, Qt.Key_J, Qt.Key_U, Qt.Key_D, Qt.Key_L, Qt.Key_K, Qt.Key_E, Qt.Key_R,
            Qt.Key_T, Qt.Key_W, Qt.Key_P, Qt.Key_S, Qt.Key_O, Qt.Key_F, Qt.Key_Tab, Qt.Key_PageUp,
            Qt.Key_PageDown, Qt.Key_0, Qt.Key_Equal, Qt.Key_Plus, Qt.Key_Minus]
        readonly property var reservedCtrlShift: [
            Qt.Key_O, Qt.Key_Y, Qt.Key_P, Qt.Key_L, Qt.Key_N, Qt.Key_T, Qt.Key_R, Qt.Key_I,
            Qt.Key_Delete, Qt.Key_Backspace, Qt.Key_Comma, Qt.Key_Space, Qt.Key_Tab]
        Keys.onShortcutOverride: (event) => {
            if (tab.isBlank)
                return
            const m = event.modifiers
            if (!(m & Qt.ControlModifier) || (m & (Qt.AltModifier | Qt.MetaModifier)))
                return                         // sem Ctrl, ou com Alt/Meta: é do navegador
            const reserved = (m & Qt.ShiftModifier) ? web.reservedCtrlShift : web.reservedCtrl
            if (reserved.indexOf(event.key) === -1)
                event.accepted = true          // não é atalho do navegador → entrega ao site
        }

        onUrlChanged: { tab.loginFormPresent = false; tab.externalUrl = ""; tab.dropBlockedMessage = "" }
        onLoadingChanged: (info) => {
            if (info.status === WebEngineLoadingInfo.LoadStartedStatus) {
                // Página nova (ou recarregada): "permitir desta vez" acaba, avisos recomeçam
                if (tab.permissions) tab.permissions.navigated(tab.tabId)
                tab.reported = ({})
                tab.notice = null
                tab.permissionDenials = []
                tab.netError = null
                tab.hasMedia = false
                tab.media = ({})
            } else if (info.status === WebEngineLoadingInfo.LoadSucceededStatus) {
                tab.netError = null
                if (!tab.incognito)
                    tab.store.addHistory(web.url.toString(), web.title, web.icon.toString())
            } else if (info.status === WebEngineLoadingInfo.LoadFailedStatus) {
                // -3 = cancelada (outra navegação, parar); HTTP 404/500 o próprio site mostra;
                // certificado é tratado em onCertificateError.
                if (info.errorCode === -3
                        || info.errorDomain === WebEngineLoadingInfo.HttpErrorDomain
                        || info.errorDomain === WebEngineLoadingInfo.HttpStatusCodeDomain
                        || info.errorDomain === WebEngineLoadingInfo.CertificateErrorDomain)
                    return
                const host = tab.hostOf(info.url.toString()) || info.url.toString()
                const d = tab.describeNetError(info.errorCode, host)
                tab.netError = Object.assign({ code: info.errorCode, url: info.url.toString(), host: host,
                                               errorString: info.errorString }, d)
            }
        }
        onCertificateError: (error) => {
            if (!error.isMainFrame) {          // recurso de outra origem com certificado ruim: só recusa
                error.rejectCertificate()
                return
            }
            error.defer()
            tab.certError = error
            // Certificado que o motor recebeu (nada de consulta separada pela rede)
            tab.certInfo = tab.security ? tab.security.certFromError(error) : ({})
        }
        onIconChanged: if (!tab.incognito) tab.store.updateIcon(web.url.toString(), web.icon.toString())
        onNewWindowRequested: (request) => tab.newWindowRequested(request)
        onPdfPrintingFinished: (filePath, success) => {
            if (filePath !== tab.printingPath) return
            tab.printingPath = ""
            if (success && tab.printer) tab.printer.printPdf(filePath, web.title)
        }
        // Menu próprio no botão direito (PageMenu.qml): copia os dados, que só valem agora
        onContextMenuRequested: (request) => {
            request.accepted = true
            // Copiado AGORA: o objeto request não vale mais dentro do callback assíncrono abaixo.
            const info = {
                x: request.position.x, y: request.position.y,
                linkUrl: request.linkUrl.toString(), linkText: request.linkText,
                mediaUrl: request.mediaUrl.toString(), mediaType: request.mediaType,
                selectedText: request.selectedText, isContentEditable: request.isContentEditable,
                editFlags: request.editFlags, misspelledWord: request.misspelledWord,
                suggestions: request.spellCheckerSuggestions,
                passwordField: false, loginField: false
            }
            // Em campo editável, classifica o campo (senha? formulário de login?) antes de abrir o
            // menu, para "Gerar senha"/"Preencher login salvo" só aparecerem onde fazem sentido.
            if (request.isContentEditable) {
                web.runJavaScript("window.__konstelaActiveField ? window.__konstelaActiveField() : ''", WebEngineScript.ApplicationWorld, (r) => {
                    try { const c = JSON.parse(r); info.passwordField = !!c.pw; info.loginField = !!c.login } catch (e) {}
                    tab.contextMenuRequested(info)
                })
            } else {
                tab.contextMenuRequested(info)
            }
        }
        // Diálogo de arquivo da página (upload / salvar). O seletor de upload é limitado às pastas
        // que o renderizador consegue ler (ver UploadPicker); salvar usa o diálogo padrão em Downloads.
        onFileDialogRequested: (request) => {
            // Sem isto o QtWebEngine abre TAMBÉM o diálogo padrão dele (duas janelas)
            request.accepted = true
            if (request.mode === FileDialogRequest.FileModeSave)
                tab.saveFileRequested(request)
            else
                tab.uploadFileRequested(request,
                                        request.mode === FileDialogRequest.FileModeOpenMultiple,
                                        request.mode === FileDialogRequest.FileModeUploadFolder)
        }
        onPermissionRequested: (permission) => tab.permissionRequested(permission)
        onWindowCloseRequested: tab.closeRequested()
        onFullScreenRequested: (request) => {
            request.accept()
            tab.fullScreenToggled(request.toggleOn)
        }
        // Protocolos externos (mailto:, ssh:, steam:…): nunca abrem sozinhos — a aba pergunta antes
        onNavigationRequested: (request) => {
            const u = request.url.toString()
            const scheme = u.split(":")[0].toLowerCase()
            // "https://banco.com:x@atacante.com/": o site real é atacante.com — bloqueia e explica
            const parts = T.urlParts(u)
            if ((scheme === "http" || scheme === "https") && parts.userinfo !== "") {
                request.reject()
                if (request.isMainFrame)
                    tab.anomaly("userinfo-url", { url: u, userinfo: decodeURIComponent(parts.userinfo), host: parts.host,
                                                  clean: T.displayUrl(u), repeat: true })
                return
            }
            // Trava própria (além da do Chromium): esquemas que executam/forjam conteúdo nunca navegam
            // no quadro principal. iframes data: e abertura de arquivo local (file:) seguem valendo.
            if (request.isMainFrame && (scheme === "javascript" || scheme === "vbscript" || scheme === "data")) {
                request.reject()
                return
            }
            if (tab.webSchemes.indexOf(scheme) >= 0) return
            request.reject()
            if (tab.externalUrl === "")                 // um pedido por vez (sem enxurrada de avisos)
                tab.externalUrl = request.url.toString()
        }

        // Compartilhar tela: a janela pergunta qual tela/janela (sem isto, ia a tela principal direto)
        onDesktopMediaRequested: (request) => tab.requestScreenShare(request)

        // Canal com os scripts do navegador (mundo isolado; a página não o alcança)
        webChannel: channel
        webChannelWorld: WebEngineScript.ApplicationWorld
    }

    WebChannel {
        id: channel
        registeredObjects: [bridge]
    }
    QtObject {
        id: bridge
        WebChannel.id: "konstela"

        // "Bloquear elemento": o seletor já foi escondido na página; aqui vira regra permanente
        function blockElement(selector) {
            if (typeof selector !== "string" || selector.length > 512) return
            // Aba anônima: some só da página aberta; gravar a regra registraria o site visitado
            if (tab.incognito) { tab.elementBlocked(""); return }
            const rule = tab.store.addCosmeticRule(tab.host, selector)
            if (rule) tab.elementBlocked(rule)
        }
        // Surgiu um formulário de login (só acende a chave da barra; nada é preenchido sozinho)
        function needFill() {
            tab.loginFormPresent = true
            if (!tab.passwords.loaded) tab.passwords.refresh()
        }
        // Comportamento suspeito visto pelo script do mundo isolado
        function anomaly(kind, detail) {
            if (kind === "forged-submit") tab.anomaly(kind, { details: String(detail).slice(0, 200) })
        }
        // Login enviado: oferecer salvar
        function submit(user, password) {
            if (tab.incognito || typeof password !== "string" || !password) return
            tab.loginSubmitted(tab.origin, typeof user === "string" ? user : "", password)
        }
        // Arquivo arrastado fora das pastas montadas no isolamento (ver js/drop-guard.js)
        function sandboxDropBlocked(names) {
            const label = typeof names === "string" ? T.escapeHtml(names.trim().slice(0, 180)) : ""
            tab.dropBlockedMessage = label
                ? "Não foi possível ler <b>" + label + "</b> ao arrastar no modo isolado. Mova o arquivo para Downloads, Documentos, Imagens, Vídeos, Música ou Área de trabalho, ou use o botão de enviar do site."
                : "O arquivo arrastado está fora das pastas acessíveis no modo isolado. Mova-o para Downloads, Documentos, Imagens, Vídeos, Música ou Área de trabalho."
        }
    }

    // Página inicial da aba vazia. Pertence à própria aba (e só é montada quando ela está
    // visível): assim, no modo dividido, os dois painéis em branco mostram sua própria página
    // inicial, em vez de só o painel com foco receber a página única da janela.
    readonly property bool showsStart: isBlank && netError === null
    readonly property var startPage: startLoader.item
    property bool startFocusPending: false
    function focusStartSearch() {
        if (startLoader.item) startLoader.item.focusSearch()
        else startFocusPending = true
    }
    function resetStartPage() {
        if (startLoader.item) startLoader.item.reset()
    }
    // Ícone do motor para persistir em favoritos. NUNCA o provedor image://favicon: além de
    // transitório, renderizá-lo toca o WebContents vivo da aba e pode derrubar o app ao fechá-la
    // (SIGSEGV em WebContentsAdapter::icon). Vazio vira o globo de reserva; o updateIcon preenche
    // o favorito quando o motor entrega o favicon de verdade.
    readonly property string iconUrl: web.icon.toString()

    // As telas abaixo só existem enquanto aparecem (Loader): cada aba não carrega
    // a página inicial, as de erro e a de alerta à toa, o que economiza memória por aba.
    Loader {
        id: startLoader
        anchors.fill: parent
        z: 1
        active: tab.showsStart && tab.visible && !!tab.store
        sourceComponent: Component {
            StartPage {
                store: tab.store
                incognito: tab.incognito
                brandIcon: tab.brandIcon
                onOpenRequested: (target) => tab.load(target)
                onOpenInNewTabRequested: (target) => tab.openInNewTabRequested(target)
            }
        }
        onLoaded: if (tab.startFocusPending && item) {
            tab.startFocusPending = false
            item.focusSearch()
        }
    }

    // ------------------------------------------------- tela: erro de rede
    Loader {
        id: netErrorLoader
        anchors.fill: parent
        active: tab.netError !== null && tab.certError === null
        visible: active
        sourceComponent: Component {
            ProblemPage {
                iconName: tab.netError ? tab.netError.icon : ""
                accent: tab.netError && tab.netError.kind === "offline" ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.negativeTextColor
                title: tab.netError ? tab.netError.title : ""
                text: tab.netError ? tab.netError.text : ""
                details: tab.netError ? tab.netError.errorString + " (" + tab.netError.code + ") · " + tab.netError.url : ""
                actions: [
                    Kirigami.Action {
                        text: "Tentar de novo"
                        icon.name: "view-refresh"
                        onTriggered: tab.load(tab.netError.url)
                    },
                    Kirigami.Action {
                        text: "Pesquisar “" + (tab.netError ? tab.netError.host : "") + "”"
                        icon.name: "search"
                        onTriggered: tab.load(tab.store.searchUrl(tab.netError.host, ""))
                    }
                ]
            }
        }
    }

    // ------------------------------------------- tela: certificado inválido
    Loader {
        id: certErrorLoader
        anchors.fill: parent
        active: tab.certError !== null
        visible: active
        sourceComponent: Component {
            ProblemPage {
                iconName: "security-low"
                accent: Kirigami.Theme.negativeTextColor
                title: "Sua conexão com este site não é privada"
                text: tab.certError
                      ? "O certificado de <b>" + T.escapeHtml(tab.hostOf(tab.certError.url.toString())) + "</b> não é confiável: "
                        + T.escapeHtml(tab.certError.description) + "<br><br>Alguém pode estar tentando se passar pelo site para roubar seus dados "
                        + "(senhas, mensagens, cartões). Não continue, a menos que saiba exatamente por que isso está acontecendo."
                      : ""
                facts: tab.certInfo.ok
                       ? ["Emitido para", tab.certInfo.subject, "Emitido por", tab.certInfo.issuer,
                          "Válido de", tab.certInfo.validFrom + " até " + tab.certInfo.validTo]
                       : []
                details: tab.certError ? "Tipo do erro: " + tab.certError.type + " · " + tab.certError.url : ""
                actions: [
                    Kirigami.Action {
                        text: "Voltar para a segurança"
                        icon.name: "go-previous"
                        onTriggered: {
                            const err = tab.certError
                            tab.certError = null
                            err.rejectCertificate()
                            if (web.canGoBack) web.goBack()
                            else web.url = "about:blank"
                        }
                    },
                    Kirigami.Action {
                        text: "Continuar mesmo assim (inseguro)"
                        icon.name: "dialog-warning"
                        onTriggered: {
                            const err = tab.certError
                            tab.certError = null
                            if (tab.security) tab.security.markOverridden((tab.incognito ? "private:" : "") + tab.hostOf(err.url.toString()))
                            err.acceptCertificate()
                        }
                    }
                ]
            }
        }
    }

    // ------------------------------------------- tela: alerta de segurança
    Loader {
        id: alertLoader
        anchors.fill: parent
        z: 5
        active: tab.alert !== null
        visible: active
        sourceComponent: Component {
            SecurityAlertPage {
                alert: tab.alert
                actions: [
                    Kirigami.Action {
                        text: "Sair deste site"
                        icon.name: "go-home"
                        onTriggered: {
                            tab.alert = null
                            web.stop()
                            web.url = "about:blank"
                        }
                    },
                    Kirigami.Action {
                        // Só o endereço disfarçado (userinfo-url) tem uma versão "limpa" para abrir.
                        visible: tab.alert !== null && tab.alert.kind === "userinfo-url"
                        text: "Abrir “" + (tab.alert && tab.alert.info ? tab.alert.info.host : "") + "” sem o disfarce"
                        icon.name: "go-next"
                        onTriggered: {
                            const clean = tab.alert.info.clean
                            tab.alert = null
                            tab.load(clean)
                        }
                    },
                    Kirigami.Action {
                        text: tab.alert && tab.alert.kind === "userinfo-url" ? "Voltar" : "Voltar à página"
                        icon.name: "go-previous"
                        onTriggered: tab.alert = null
                    },
                    Kirigami.Action {
                        text: "Registro de segurança"
                        icon.name: "view-list-details"
                        onTriggered: tab.securityLogRequested()
                    }
                ]
            }
        }
    }

    // Faixa para eventos de gravidade média (não interrompe a página)
    Kirigami.InlineMessage {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Kirigami.Units.smallSpacing }
        z: 9
        visible: tab.notice !== null && tab.alert === null
        type: Kirigami.MessageType.Warning
        icon.name: "security-medium"
        showCloseButton: false
        text: tab.notice ? "<b>" + T.escapeHtml(tab.notice.title) + "</b> — " + T.escapeHtml(tab.notice.did) : ""
        actions: [
            Kirigami.Action {
                text: "Detalhes"
                icon.name: "documentinfo"
                onTriggered: { tab.alert = tab.notice; tab.notice = null }
            },
            Kirigami.Action {
                text: "Fechar"
                icon.name: "dialog-close"
                displayHint: Kirigami.DisplayHint.IconOnly
                onTriggered: tab.notice = null
            }
        ]
    }

    // Aviso quando um arquivo arrastado não pôde ser lido por estar fora das pastas do isolamento
    property string dropBlockedMessage: ""
    Kirigami.InlineMessage {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Kirigami.Units.smallSpacing }
        z: 9
        visible: tab.dropBlockedMessage !== "" && tab.alert === null && tab.notice === null
        type: Kirigami.MessageType.Warning
        icon.name: "document-open-folder"
        showCloseButton: true
        text: tab.dropBlockedMessage
        onVisibleChanged: if (!visible) tab.dropBlockedMessage = ""
        actions: [
            Kirigami.Action {
                text: "Entendi"
                icon.name: "dialog-ok"
                onTriggered: tab.dropBlockedMessage = ""
            }
        ]
    }

    // O perfil precisa estar definido antes da primeira navegação.
    // ---------------------------------------------------- protocolos externos
    readonly property var webSchemes: ["http", "https", "file", "data", "blob", "about", "view-source",
                                       "devtools", "chrome", "qrc", "javascript", "filesystem", "ws", "wss"]
    property string externalUrl: ""
    Kirigami.InlineMessage {
        id: externalPrompt
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Kirigami.Units.smallSpacing }
        z: 10
        visible: tab.externalUrl !== ""
        type: Kirigami.MessageType.Warning
        showCloseButton: false
        text: "Este site quer abrir um aplicativo externo para <b>" + T.escapeHtml(tab.externalUrl.split(":")[0]) + ":</b> "
              + T.escapeHtml(tab.externalUrl.length > 80 ? tab.externalUrl.slice(0, 80) + "…" : tab.externalUrl)
        actions: [
            Kirigami.Action {
                text: "Abrir aplicativo"
                icon.name: "document-open"
                // Botão só fica ativo depois de um instante: um clique já em andamento não aceita sem querer
                enabled: armExternal.armed
                onTriggered: { tab.store.openExternally(tab.externalUrl); tab.externalUrl = "" }
            },
            Kirigami.Action {
                text: "Cancelar"
                icon.name: "dialog-cancel"
                onTriggered: tab.externalUrl = ""
            }
        ]
        Timer {
            id: armExternal
            property bool armed: false
            interval: 750
            running: externalPrompt.visible
            onRunningChanged: if (running) armed = false
            onTriggered: armed = true
        }
    }
    onExternalUrlChanged: if (externalUrl === "") armExternal.armed = false

    Component.onCompleted: {
        tabId = Qt.md5(Date.now() + ":" + Math.random())
        if (initialUrl.toString() !== "")
            web.url = initialUrl
    }
}
