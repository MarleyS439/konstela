// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.components as KirigamiComponents
import org.kde.kirigamiaddons.formcard as FormCard
import org.kde.kirigamiaddons.settings as KirigamiSettings

// "Configurar Konstela…": janela própria com categorias à esquerda e busca, no visual das
// Configurações do Sistema (ConfigurationView do kirigami-addons). Listas longas (favoritos,
// senhas, permissões, buscadores, registro) continuam no painel lateral: aqui há atalhos para lá.
Item {
    id: view
    visible: false

    property var window                       // janela principal (Main.qml)
    property var store
    property var cleaner
    property var passwords
    property var adblock
    property var permissions
    property var securityLog
    property var defaultBrowser
    property var extensions
    property var plasma
    property var resources
    property var compactor: null
    property var sync
    property var kepler: null
    property var appInfo: ({})
    // Janela própria das configurações (no desktop), para os diálogos abrirem nela
    readonly property var configWindow: config.configViewItem && config.configViewItem.overlay !== undefined
                                        ? config.configViewItem : null

    function open(moduleId) {
        // Já aberta: o ConfigurationView só traz a janela para a frente; troca a página aqui
        const w = config.configViewItem
        if (w && moduleId && typeof w.openModule === "function") {
            const m = w.getModuleByName(moduleId)
            if (m) w.openModule(m)
        }
        config.open(moduleId || "")
    }

    function close() {
        const w = config.configViewItem
        if (!w) return
        if (typeof w.close === "function") w.close()           // janela própria (desktop)
        else if (view.window.pageStack.layers.depth > 1) view.window.pageStack.layers.pop()
    }

    // Mostra uma seção do painel lateral na janela principal; a janela de configurações fecha
    // para não ficar na frente do painel
    function showInSidebar(section) {
        close()
        window.showSidebar(section)
        window.raiseWindow()
    }

    KirigamiSettings.ConfigurationView {
        id: config
        window: view.window
        title: "Configurar Konstela"
        modules: [
            KirigamiSettings.ConfigurationModule {
                moduleId: "general"; text: "Geral"; icon.name: "preferences-system"
                keywords: ["navegador padrão", "buscador", "pesquisa", "janelas", "fechar", "confirmar"]
                page: () => generalPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "appearance"; text: "Aparência e abas"; icon.name: "preferences-desktop-theme"
                keywords: ["modo escuro", "aparência", "tema", "onda", "áudio", "abas", "verticais", "lateral"]
                page: () => appearancePage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "kepler"; text: "Assistente Kepler"; icon.name: "dialog-messages"
                keywords: ["kepler", "assistente", "ia", "antigravity", "motor", "voz", "microfone", "pesquisa"]
                page: () => keplerPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "sync"; text: "Conta e sincronização"; icon.name: "folder-cloud"
                keywords: ["nextcloud", "sincronização", "backup", "conta", "nuvem"]
                visible: !!view.sync
                page: () => syncPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "privacy"; text: "Privacidade e bloqueio"; icon.name: "view-private"
                keywords: ["bloqueador", "anúncios", "rastreadores", "listas", "dns", "regras", "apagar", "dados", "cookies", "histórico"]
                page: () => privacyPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "security"; text: "Segurança e senhas"; icon.name: "security-high"
                keywords: ["senha mestra", "senhas", "kwallet", "bloquear", "permissões", "câmera", "microfone", "localização", "notificações", "isolamento", "sandbox", "bubblewrap", "landlock", "registro", "motor"]
                page: () => securityPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "performance"; text: "Desempenho"; icon.name: "speedometer"
                keywords: ["memória", "ram", "abas", "repouso", "congelar", "descartar", "vídeo", "gpu", "recursos"]
                page: () => performancePage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "plasma"; text: "Sistema e extensões"; icon.name: "plasma"
                keywords: ["plasma", "kde connect", "downloads", "barra de tarefas", "atividades", "krunner", "dolphin", "extensões", "complementos"]
                page: () => plasmaPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "about"; text: "Sobre o Konstela"; icon.name: "help-about"
                page: () => aboutPage
            }
        ]
    }

    // ---------------------------------------------------------------- Geral
    Component {
        id: generalPage
        FormCard.FormCardPage {
            FormCard.FormHeader { title: "Navegador padrão" }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    id: defaultState
                    property string message: ""
                    icon.name: view.defaultBrowser && view.defaultBrowser.isDefault ? "checkmark" : "internet-web-browser"
                    text: view.defaultBrowser && view.defaultBrowser.isDefault
                          ? "O Konstela é o navegador padrão" : "O Konstela não é o navegador padrão"
                    description: message !== "" ? message : "Links abertos em outros programas usam o navegador padrão."
                }
                FormCard.FormDelegateSeparator { visible: makeDefault.visible }
                FormCard.FormButtonDelegate {
                    id: makeDefault
                    visible: view.defaultBrowser && !view.defaultBrowser.isDefault
                    text: "Tornar o Konstela o navegador padrão"
                    icon.name: "favorite"
                    onClicked: {
                        const msg = view.defaultBrowser.makeDefault()
                        if (msg) defaultState.message = msg
                    }
                }
            }

            FormCard.FormHeader { title: "Pesquisa" }
            FormCard.FormCard {
                FormCard.FormComboBoxDelegate {
                    text: "Buscador padrão"
                    model: view.store ? view.store.engines : []
                    textRole: "name"
                    valueRole: "id"
                    currentIndex: view.store ? view.store.engines.findIndex(e => e.id === view.store.defaultEngine) : -1
                    onActivated: (index) => view.store.setDefaultEngine(view.store.engines[index].id)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: "Sugestões de pesquisa"
                    description: "Enquanto você digita, o texto vai para o buscador em uso, sem cookies, para sugerir pesquisas. Nunca em abas anônimas nem quando você digita um endereço."
                    checked: view.store ? view.store.searchSuggestions : false
                    onToggled: view.store.setSearchSuggestions(checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Editar buscadores e atalhos…"
                    description: "Atalhos como “yt lofi” na barra de endereços"
                    icon.name: "search"
                    onClicked: view.showInSidebar("engines")
                }
            }

            FormCard.FormHeader { title: "Janelas" }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: "Confirmar antes de fechar várias abas"
                    description: "Pergunta antes de fechar uma janela com mais de uma aba aberta"
                    checked: view.store ? view.store.confirmCloseTabs : true
                    onToggled: view.store.setConfirmCloseTabs(checked)
                }
            }
        }
    }

    // ---------------------------------------------------------------- Aparência e abas
    Component {
        id: appearancePage
        FormCard.FormCardPage {
            FormCard.FormHeader { title: "Aparência" }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: "Modo escuro nos sites"
                    description: "Escurece páginas que não têm tema escuro próprio"
                    checked: view.store ? view.store.forceDark : false
                    onToggled: view.store.setForceDark(checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    id: wavesSwitch
                    text: "Onda de áudio na aba"
                    description: "A aba que está tocando mostra uma onda que reage ao som. Só anima com áudio e a janela em foco. Mídia protegida (ex.: Spotify) ou de outro site sem CORS mostra só o repouso."
                    checked: view.store ? view.store.audioWaves : false
                    onToggled: view.store.setAudioWaves(checked)
                }
                FormCard.FormDelegateSeparator { visible: wavesSwitch.checked }
                FormCard.FormComboBoxDelegate {
                    visible: wavesSwitch.checked
                    text: "Estilo da onda"
                    description: "Linhas: senoides finas. Gauss: curva gaussiana macia. Partículas: pontos que sobem e pulsam com o som. A cor vem do tema do KDE e muda com graves/agudos."
                    model: ["Linhas", "Gauss", "Partículas"]
                    currentIndex: view.store ? view.store.audioWaveStyle : 1
                    onActivated: (i) => view.store.setAudioWaveStyle(i)
                }
            }

            FormCard.FormHeader { title: "Abas" }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: "Abas na lateral (verticais)"
                    description: "Mostra as abas numa lista vertical à esquerda, no lugar da faixa de cima. A largura é ajustável arrastando a borda."
                    checked: view.store ? view.store.verticalTabs : false
                    onToggled: view.store.setVerticalTabs(checked)
                }
            }
        }
    }

    // ---------------------------------------------------------------- Assistente Kepler
    Component {
        id: keplerPage
        FormCard.FormCardPage {
            FormCard.FormHeader { title: "Módulo Kepler" }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    visible: !(view.kepler && view.kepler.keplerInstalled)
                    icon.name: "download"
                    text: "Módulo Kepler não instalado"
                    description: "O Kepler é um módulo opcional e separado do navegador. Baixe e configure o Kepler primeiro para ativar o assistente de voz e navegação no Konstela."
                }
                FormCard.FormDelegateSeparator { visible: !(view.kepler && view.kepler.keplerInstalled) }
                FormCard.FormButtonDelegate {
                    visible: !(view.kepler && view.kepler.keplerInstalled)
                    text: "Baixar Kepler (GitHub)…"
                    icon.name: "internet-web-browser"
                    onClicked: {
                        view.close()
                        view.window.navigate("https://github.com/MarleyS439/kepler", true)
                    }
                }
                FormCard.FormDelegateSeparator { visible: !(view.kepler && view.kepler.keplerInstalled) }
                FormCard.FormButtonDelegate {
                    visible: !(view.kepler && view.kepler.keplerInstalled)
                    text: "Copiar comando de instalação"
                    description: view.kepler ? view.kepler.installCommand : ""
                    icon.name: "edit-copy"
                    onClicked: if (view.store && view.kepler) view.store.copyText(view.kepler.installCommand)
                }
                FormCard.FormDelegateSeparator { visible: !(view.kepler && view.kepler.keplerInstalled) }
                FormCard.FormButtonDelegate {
                    visible: !(view.kepler && view.kepler.keplerInstalled)
                    text: "Verificar instalação novamente"
                    icon.name: "view-refresh"
                    onClicked: if (view.kepler) view.kepler.refreshAvailability()
                }
                FormCard.FormSwitchDelegate {
                    visible: !!(view.kepler && view.kepler.keplerInstalled) || !!(view.store && view.store.keplerEnabled)
                    text: "Ativar assistente Kepler"
                    description: "Módulo opcional. Só inicia quando o painel for aberto ou com a escuta por palavra ativa."
                    checked: view.store ? view.store.keplerEnabled : false
                    onToggled: view.store.setKeplerEnabled(checked)
                }
                FormCard.FormDelegateSeparator { visible: !!(view.store && view.store.keplerEnabled) }
                FormCard.FormComboBoxDelegate {
                    visible: !!(view.store && view.store.keplerEnabled)
                    text: "Motor do assistente"
                    description: "Escolha entre o motor padrão do Kepler ou o Antigravity SDK (ambos com voz, microfone e APIs configuradas no KWallet)."
                    model: [
                        "Kepler padrão",
                        "Antigravity SDK"
                    ]
                    enabled: (view.store && view.store.keplerEngine === "antigravity")
                             || !!(view.kepler && view.kepler.antigravityAvailable)
                    currentIndex: (view.store && view.store.keplerEngine === "antigravity") ? 1 : 0
                    onActivated: (index) => {
                        if (view.store) view.store.setKeplerEngine(index === 1 ? "antigravity" : "kepler")
                    }
                }
                FormCard.FormDelegateSeparator { visible: !!(view.store && view.store.keplerEnabled) }
                FormCard.FormSwitchDelegate {
                    visible: !!(view.store && view.store.keplerEnabled)
                    text: "Pesquisa interativa (manipular abas)"
                    description: "Ligado: abre e navega entre abas autonomamente. Desligado: pesquisa direta sem manipular abas, exceto música/vídeo ou pedido explícito."
                    checked: view.store ? view.store.keplerInteractiveResearch : false
                    onToggled: if (view.store) view.store.setKeplerInteractiveResearch(checked)
                }
                FormCard.FormDelegateSeparator { visible: !!(view.store && view.store.keplerEnabled) }
                FormCard.FormSwitchDelegate {
                    visible: !!(view.store && view.store.keplerEnabled)
                    text: "Escuta por palavra ('Kepler') — openWakeWord"
                    description: "Mantém o painel recolhido e exibe a Aura de voz no estilo KDE Plasma; diga 'Kepler' para falar."
                    checked: view.store ? view.store.keplerWakeWord : false
                    onToggled: if (view.store) view.store.setKeplerWakeWord(checked)
                }
                FormCard.FormDelegateSeparator { visible: !!(view.store && view.store.keplerEnabled) }
                FormCard.FormComboBoxDelegate {
                    visible: !!(view.store && view.store.keplerEnabled)
                    text: "Painel lateral durante a pesquisa"
                    description: "Escolha se o painel do Kepler deve fechar enquanto navega ou continuar aberto."
                    model: [
                        "Fechar durante a pesquisa e abrir ao concluir",
                        "Manter aberto durante a pesquisa"
                    ]
                    currentIndex: (view.store && view.store.keplerHideDuringResearch === false) ? 1 : 0
                    onActivated: (index) => {
                        if (view.store) view.store.setKeplerHideDuringResearch(index === 0)
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------------- Conta e sincronização
    Component {
        id: syncPage
        FormCard.FormCardPage {
            id: sp
            readonly property var s: view.sync
            // Sobreposição da janela onde a página está (a de configurações). O Kirigami.Dialog
            // abriria por padrão em applicationWindow(), a janela principal: atrás desta.
            readonly property Item dialogHost: QQC2.Overlay.overlay
            readonly property string st: s ? s.state : "off"
            readonly property var prof: s ? s.profile : ({})

            // A página de login abre numa aba desta janela, e as configurações fecham para ela aparecer
            function login(server) {
                view.window.syncLoginHere = true
                s.connectServer(server)
                view.close()
            }
            function when(t) {
                if (!t) return "ainda não sincronizou"
                const d = Math.round(Date.now() / 1000 - t)
                if (d < 60) return "agora há pouco"
                if (d < 3600) return "há " + Math.round(d / 60) + " min"
                return new Date(t * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat)
            }

            // ---- perfil da conta conectada
            FormCard.FormCard {
                Layout.topMargin: Kirigami.Units.largeSpacing * 2
                visible: sp.st === "ready" || sp.st === "needPass"
                FormCard.AbstractFormDelegate {
                    background: null
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        Kirigami.Avatar {
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 3.5
                            Layout.preferredHeight: Layout.preferredWidth
                            source: sp.prof.avatarUrl || ""
                            name: sp.prof.title || ""
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.smallSpacing
                                Kirigami.Heading {
                                    level: 3
                                    text: sp.prof.title || "Conta do Nextcloud"
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                // Estado da sincronização, ao lado do nome
                                QQC2.BusyIndicator {
                                    running: sp.s ? sp.s.busy : false
                                    visible: running
                                    implicitWidth: Kirigami.Units.iconSizes.small
                                    implicitHeight: implicitWidth
                                }
                                Kirigami.Icon {
                                    visible: sp.s ? !sp.s.busy : false
                                    source: (sp.s && sp.s.error) ? "dialog-error" : "folder-sync"
                                    color: (sp.s && sp.s.error) ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.positiveTextColor
                                    implicitWidth: Kirigami.Units.iconSizes.small
                                    implicitHeight: implicitWidth
                                    HoverHandler { id: syncHover }
                                    QQC2.ToolTip.visible: syncHover.hovered
                                    QQC2.ToolTip.text: (sp.s && sp.s.error) ? sp.s.error
                                                     : "Sincronizado · " + sp.when(sp.s ? sp.s.lastSync : 0)
                                }
                            }
                            Repeater {
                                model: sp.prof.details || []
                                delegate: QQC2.Label {
                                    required property string modelData
                                    text: modelData
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                            QQC2.Label {
                                text: "Usuário: " + (sp.prof.user || "")
                                visible: sp.prof.showUser === true
                                textFormat: Text.PlainText
                                opacity: 0.7
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            QQC2.Label {
                                text: sp.prof.server || ""
                                visible: text !== ""
                                textFormat: Text.PlainText
                                opacity: 0.7
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }
            }

            // ---- desconectado: entrar
            FormCard.FormHeader { title: "Nextcloud"; visible: sp.st === "off" || sp.st === "login" }
            FormCard.FormCard {
                visible: sp.st === "off" || sp.st === "login"
                FormCard.FormTextDelegate {
                    text: "Sincronize favoritos e senhas pela sua conta do Nextcloud"
                    description: "Tudo vai cifrado de ponta a ponta: o servidor guarda só dados embaralhados, numa pasta Konstela, com um backup por dia. Você entra pela página do seu Nextcloud; o Konstela nunca vê a senha da conta."
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextFieldDelegate {
                    id: serverField
                    label: "Endereço do servidor"
                    placeholderText: "https://nuvem.exemplo.com"
                    text: sp.s && sp.s.hint.server ? sp.s.hint.server : ""
                    enabled: sp.st === "off"
                    onAccepted: if (text) sp.login(text)
                }
                FormCard.FormTextDelegate {
                    visible: sp.s && !!sp.s.hint.server && sp.st === "off"
                    description: "Preenchido com a conta do cliente Nextcloud deste computador" + (sp.s && sp.s.hint.user ? " (" + sp.s.hint.user + ")" : "") + "."
                }
                FormCard.FormButtonDelegate {
                    visible: sp.st === "off"
                    text: "Entrar com o Nextcloud"
                    icon.name: "go-next"
                    enabled: serverField.text.length > 3
                    onClicked: sp.login(serverField.text)
                }
                FormCard.FormTextDelegate {
                    visible: sp.st === "login"
                    text: "Aguardando a autorização…"
                    description: "Uma aba com a página do seu Nextcloud foi aberta. Entre e clique em “Conceder acesso”."
                    leading: QQC2.BusyIndicator { running: sp.st === "login"; implicitWidth: Kirigami.Units.iconSizes.medium; implicitHeight: implicitWidth }
                }
                FormCard.FormButtonDelegate {
                    visible: sp.st === "login"
                    text: "Cancelar"
                    icon.name: "dialog-cancel"
                    onClicked: sp.s.cancelLogin()
                }
            }

            // ---- senha do cofre
            FormCard.FormHeader { title: sp.s && sp.s.mode === "create" ? "Criar o cofre" : "Abrir o cofre"; visible: sp.st === "needPass" }
            FormCard.FormCard {
                visible: sp.st === "needPass"
                FormCard.FormTextDelegate {
                    description: sp.s && sp.s.mode === "create"
                        ? "Escolha a senha do cofre. Ela cifra os dados antes de saírem deste computador e será pedida uma vez em cada computador novo. Pode ser a mesma senha mestra do Konstela. Sem ela, ninguém (nem você) recupera os dados da nuvem."
                        : "Já existe um cofre do Konstela nesta conta. Digite a senha do cofre, definida no primeiro computador."
                }
                FormCard.FormPasswordFieldDelegate {
                    id: passField
                    label: "Senha do cofre"
                    enabled: !(sp.s && sp.s.busy)
                    onAccepted: passButton.clicked()
                }
                FormCard.FormPasswordFieldDelegate {
                    id: passField2
                    visible: sp.s && sp.s.mode === "create"
                    label: "Repita a senha"
                    enabled: !(sp.s && sp.s.busy)
                    onAccepted: passButton.clicked()
                }
                FormCard.FormTextDelegate {
                    visible: !!(sp.s && sp.s.error)
                    text: sp.s ? sp.s.error : ""
                    textItem.color: Kirigami.Theme.negativeTextColor
                    textItem.wrapMode: Text.Wrap
                }
                FormCard.FormButtonDelegate {
                    id: passButton
                    text: sp.s && sp.s.busy ? "Aguarde…" : (sp.s && sp.s.mode === "create" ? "Criar cofre e sincronizar" : "Abrir cofre e sincronizar")
                    icon.name: "lock"
                    enabled: !(sp.s && sp.s.busy) && passField.text.length >= 8
                             && (!(sp.s && sp.s.mode === "create") || passField.text === passField2.text)
                    onClicked: { sp.s.setPassphrase(passField.text); passField.text = ""; passField2.text = "" }
                }
                FormCard.FormTextDelegate {
                    visible: sp.s && sp.s.mode === "create" && passField2.text.length > 0 && passField.text !== passField2.text
                    description: "As senhas não conferem."
                }
            }

            // ---- conectado
            FormCard.FormHeader { title: "Sincronização"; visible: sp.st === "ready" }
            FormCard.FormCard {
                visible: sp.st === "ready"
                FormCard.FormTextDelegate {
                    text: sp.s && sp.s.busy ? "Sincronizando…" : "Última sincronização: " + sp.when(sp.s ? sp.s.lastSync : 0)
                    description: sp.s && sp.s.error ? sp.s.error : "Automática: ao abrir, poucos segundos depois de cada mudança e a cada 10 minutos."
                    textItem.wrapMode: Text.Wrap
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: "Favoritos"
                    checked: sp.s ? sp.s.syncBookmarks : false
                    onToggled: sp.s.setSyncBookmarks(checked)
                }
                FormCard.FormSwitchDelegate {
                    text: "Senhas"
                    description: "Sincronizam quando as senhas estão desbloqueadas"
                    checked: sp.s ? sp.s.syncPasswords : false
                    onToggled: sp.s.setSyncPasswords(checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Sincronizar agora"
                    icon.name: "view-refresh"
                    enabled: sp.s && !sp.s.busy
                    onClicked: sp.s.syncByUser()
                }
            }

            // ---- backups (Konstela/backups no Nextcloud, cifrados como o cofre)
            FormCard.FormHeader { title: "Backups"; visible: sp.st === "ready" }
            FormCard.FormCard {
                id: backupCard
                visible: sp.st === "ready"
                onVisibleChanged: if (visible && sp.s) sp.s.refreshBackups()
                Component.onCompleted: if (sp.s) sp.s.refreshBackups()
                property string pending: ""
                function dateText(d) { return d.substring(8, 10) + "/" + d.substring(5, 7) + "/" + d.substring(0, 4) }
                function sizeText(n) {
                    return n >= 1048576 ? Number(n / 1048576).toLocaleString(Qt.locale(), "f", 1) + " MB"
                         : Number(Math.max(1, n / 1024)).toLocaleString(Qt.locale(), "f", 0) + " KB"
                }
                FormCard.FormTextDelegate {
                    text: "Um backup cifrado por dia, guardado no seu Nextcloud"
                    description: "Os 7 mais recentes ficam guardados. Só abrem com a senha do cofre."
                    textItem.wrapMode: Text.Wrap
                    descriptionItem.wrapMode: Text.Wrap
                }
                FormCard.FormDelegateSeparator {}
                Repeater {
                    model: sp.s ? sp.s.backups : []
                    delegate: FormCard.AbstractFormDelegate {
                        id: bk
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        background: null
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.largeSpacing
                            Kirigami.Icon {
                                source: "document-encrypted"
                                implicitWidth: Kirigami.Units.iconSizes.medium
                                implicitHeight: implicitWidth
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                QQC2.Label {
                                    Layout.fillWidth: true
                                    text: backupCard.dateText(bk.modelData.date) + (bk.index === 0 ? " · mais recente" : "")
                                    elide: Text.ElideRight
                                }
                                QQC2.Label {
                                    Layout.fillWidth: true
                                    opacity: 0.7
                                    font: Kirigami.Theme.smallFont
                                    text: (bk.modelData.modified ? "Gravado às " + new Date(bk.modelData.modified * 1000).toLocaleTimeString(Qt.locale(), "HH:mm") + " · " : "")
                                          + backupCard.sizeText(bk.modelData.size)
                                    elide: Text.ElideRight
                                }
                            }
                            QQC2.Button {
                                text: "Restaurar"
                                icon.name: "edit-undo"
                                enabled: sp.s && !sp.s.busy
                                onClicked: { backupCard.pending = bk.modelData.name; restoreConfirm.open() }
                            }
                            QQC2.Button {
                                text: "Excluir"
                                icon.name: "edit-delete"
                                enabled: sp.s && !sp.s.busy
                                onClicked: { backupCard.pending = bk.modelData.name; deleteBackupConfirm.open() }
                            }
                        }
                    }
                }
                FormCard.FormTextDelegate {
                    visible: sp.s && sp.s.backups.length === 0
                    text: sp.s && sp.s.backupsLoading ? "Procurando backups…" : "Nenhum backup ainda"
                    description: sp.s && sp.s.backupsLoading ? "" : "O primeiro é gravado na próxima sincronização, ou agora, no botão abaixo."
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Fazer backup agora"
                    description: "Grava o backup de hoje com o que está sincronizado agora (substitui o de hoje, se houver)."
                    icon.name: "document-save"
                    enabled: sp.s && !sp.s.busy
                    onClicked: sp.s.backupNow()
                }
                FormCard.FormButtonDelegate {
                    text: "Atualizar lista"
                    icon.name: "view-refresh"
                    enabled: sp.s && !sp.s.backupsLoading
                    onClicked: sp.s.refreshBackups()
                }
            }
            Kirigami.PromptDialog {
                id: restoreConfirm
                parent: sp.dialogHost
                title: "Restaurar o backup de " + (backupCard.pending ? backupCard.dateText(backupCard.pending.substring(7, 17)) : "") + "?"
                subtitle: "Favoritos e senhas voltam a ser exatamente os do backup, neste computador e no Nextcloud "
                          + "(os outros computadores recebem na próxima sincronização). O que foi criado depois some. "
                          + "Antes, o estado atual é guardado como o backup de hoje (se restaurar outro dia)."
                standardButtons: Kirigami.Dialog.Ok | Kirigami.Dialog.Cancel
                onAccepted: sp.s.restoreBackup(backupCard.pending)
            }
            Kirigami.PromptDialog {
                id: deleteBackupConfirm
                parent: sp.dialogHost
                title: "Excluir o backup de " + (backupCard.pending ? backupCard.dateText(backupCard.pending.substring(7, 17)) : "") + "?"
                subtitle: "O arquivo é apagado do Nextcloud. Isso não pode ser desfeito."
                standardButtons: Kirigami.Dialog.Ok | Kirigami.Dialog.Cancel
                onAccepted: sp.s.deleteBackup(backupCard.pending)
            }
            FormCard.FormCard {
                Layout.topMargin: Kirigami.Units.largeSpacing
                visible: sp.st === "ready" || sp.st === "needPass"
                FormCard.FormButtonDelegate {
                    text: "Sair da conta"
                    description: "Revoga o acesso do Konstela no Nextcloud. Favoritos e senhas continuam neste computador e o cofre continua na nuvem."
                    icon.name: "system-log-out"
                    onClicked: disconnectConfirm.open()
                }
            }
            Kirigami.PromptDialog {
                id: disconnectConfirm
                parent: sp.dialogHost
                // Sem limite, a largura segue o subtítulo (uma linha só) e o modal fica largo demais.
                // Com o teto, o texto quebra em linhas e fica melhor distribuído.
                maximumWidth: Kirigami.Units.gridUnit * 24
                title: "Sair da conta do Nextcloud?"
                subtitle: "A sincronização para neste computador: senhas, favoritos e histórico deixam de "
                          + "ser atualizados entre os seus dispositivos. O que já está aqui — e o cofre na "
                          + "nuvem — continua; só as mudanças novas param de sincronizar."
                standardButtons: Kirigami.Dialog.NoButton
                customFooterActions: [
                    Kirigami.Action {
                        text: "Continuar sincronizando"
                        icon.name: "dialog-ok"
                        onTriggered: disconnectConfirm.close()
                    },
                    Kirigami.Action {
                        text: "Sair e parar de sincronizar"
                        icon.name: "system-log-out"
                        onTriggered: { sp.s.disconnect(); disconnectConfirm.close() }
                    }
                ]
            }

            FormCard.FormCard {
                visible: sp.st === "error" || sp.st === "checking"
                Layout.topMargin: Kirigami.Units.largeSpacing * 2
                FormCard.FormTextDelegate {
                    text: sp.st === "checking" ? "Abrindo a carteira…" : "A carteira do KDE (KWallet) não abriu"
                    description: sp.s ? sp.s.error : ""
                }
            }
        }
    }

    Component {
        id: privacyPage
        FormCard.FormCardPage {
            id: privPage
            property int subTab: 0

            header: Kirigami.NavigationTabBar {
                position: QQC2.ToolBar.Header
                actions: [
                    Kirigami.Action {
                        text: "Essencial"
                        icon.name: "view-private"
                        checked: privPage.subTab === 0
                        onTriggered: privPage.subTab = 0
                    },
                    Kirigami.Action {
                        text: "Listas e regras"
                        icon.name: "view-filter"
                        checked: privPage.subTab === 1
                        onTriggered: privPage.subTab = 1
                    }
                ]
            }

            FormCard.FormHeader { title: "Bloqueador de anúncios e rastreadores"; visible: privPage.subTab === 0 }
            FormCard.FormCard {
                visible: privPage.subTab === 0
                FormCard.FormSwitchDelegate {
                    text: "Bloquear anúncios e rastreadores"
                    checked: view.store ? view.store.adblockEnabled : false
                    onToggled: view.store.setAdblockEnabled(checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate {
                    text: "Listas de bloqueio"
                    description: view.adblock ? view.adblock.status : ""
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: view.adblock && view.adblock.updating ? "Atualizando…" : "Atualizar listas agora"
                    icon.name: "view-refresh"
                    enabled: view.adblock && !view.adblock.updating
                    onClicked: view.adblock.update()
                }
            }

            FormCard.FormHeader { title: "Listas"; visible: privPage.subTab === 1 }
            FormCard.FormCard {
                visible: privPage.subTab === 1
                Repeater {
                    model: view.store ? view.store.adblockCatalog : []
                    delegate: FormCard.FormSwitchDelegate {
                        required property var modelData
                        text: modelData.name
                        description: modelData.description
                        checked: modelData.enabled
                        onToggled: view.store.setAdblockList(modelData.id, checked)
                    }
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate {
                    description: "Cada lista a mais bloqueia mais coisas, mas usa um pouco mais de memória. Ao trocar, as listas são baixadas de novo."
                }
            }

            FormCard.FormHeader { title: "DNS seguro"; visible: privPage.subTab === 0 }
            FormCard.FormCard {
                visible: privPage.subTab === 0
                FormCard.FormComboBoxDelegate {
                    id: dnsCombo
                    text: "Servidor de DNS"
                    description: "Com o AdGuard DNS, domínios de anúncio e rastreio nem chegam a ser encontrados, e as consultas vão cifradas (DNS-over-HTTPS). Se o servidor não responder, os sites não abrem até você voltar ao DNS do sistema."
                    model: view.store ? view.store.secureDnsOptions : []
                    textRole: "name"
                    valueRole: "id"
                    currentIndex: view.store ? view.store.secureDnsOptions.findIndex(o => o.id === view.store.secureDns) : 0
                    onActivated: (index) => view.store.setSecureDns(view.store.secureDnsOptions[index].id)
                }
            }

            FormCard.FormHeader { title: "Minhas regras"; visible: privPage.subTab === 1 }
            FormCard.FormCard {
                visible: privPage.subTab === 1
                FormCard.FormTextDelegate {
                    description: "Elementos escondidos com “Bloquear elemento” (botão direito na página) e regras suas, uma por linha, na sintaxe do AdBlock e do AdGuard: ||dominio.com^ bloqueia um domínio, site.com##.caixa esconde um elemento, @@||dominio.com^ libera."
                }
                FormCard.AbstractFormDelegate {
                    background: null
                    contentItem: QQC2.TextArea {
                        id: rulesArea
                        text: view.store ? view.store.userRules.join("\n") : ""
                        placeholderText: "||anuncios.exemplo.com^\nexemplo.com##.banner"
                        font.family: "monospace"
                        wrapMode: TextEdit.NoWrap
                        implicitHeight: Math.max(Kirigami.Units.gridUnit * 6, contentHeight + topPadding + bottomPadding)
                    }
                }
                FormCard.FormButtonDelegate {
                    text: "Salvar regras"
                    icon.name: "document-save"
                    enabled: view.store && rulesArea.text !== view.store.userRules.join("\n")
                    onClicked: view.store.setUserRules(rulesArea.text)
                }
            }

            FormCard.FormHeader {
                title: "Sites com o bloqueador desligado"
                visible: privPage.subTab === 1 && view.store && view.store.adblockAllow.length > 0
            }
            FormCard.FormCard {
                visible: privPage.subTab === 1 && view.store && view.store.adblockAllow.length > 0
                Repeater {
                    model: view.store ? view.store.adblockAllow : []
                    delegate: FormCard.FormTextDelegate {
                        required property var modelData
                        text: modelData
                        textItem.textFormat: Text.PlainText
                        trailing: QQC2.ToolButton {
                            icon.name: "edit-delete-remove"
                            text: "Voltar a bloquear"
                            display: QQC2.AbstractButton.IconOnly
                            QQC2.ToolTip.text: text
                            QQC2.ToolTip.visible: hovered
                            onClicked: view.store.setAdblockAllowed(modelData, false)
                        }
                    }
                }
            }

            FormCard.FormHeader { title: "Dados de navegação"; visible: privPage.subTab === 0 }
            FormCard.FormCard {
                visible: privPage.subTab === 0
                FormCard.FormTextDelegate {
                    text: "Apagar ao fechar o Konstela"
                    description: view.store && view.store.clearOnExit.enabled
                                 ? "Ligado: o que estiver marcado é apagado sempre que o Konstela fecha"
                                 : "Desligado: histórico, cookies e logins ficam guardados"
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Apagar dados de navegação…"
                    description: "Agora, por período, ou sempre ao fechar"
                    icon.name: "edit-clear-history"
                    onClicked: clearDataDialog.open()
                }
            }
            // Ancorado no overlay da janela de configurações; senão o modal abriria atrás dela
            ClearDataDialog {
                id: clearDataDialog
                parent: QQC2.Overlay.overlay
                store: view.store
                cleaner: view.cleaner
            }
        }
    }

    // ---------------------------------------------------------------- Segurança e senhas
    Component {
        id: securityPage
        FormCard.FormCardPage {
            FormCard.FormHeader { title: "Senha mestra e senhas" }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    icon.name: !view.passwords ? "" : view.passwords.state === "setup" ? "dialog-warning"
                             : view.passwords.unlocked ? "unlock" : "lock"
                    text: !view.passwords ? "" : view.passwords.state === "setup" ? "Senha mestra ainda não criada"
                        : view.passwords.unlocked ? "Senhas desbloqueadas" : "Senhas bloqueadas"
                    description: "As senhas são cifradas com a senha mestra antes de ir para o KWallet e se bloqueiam sozinhas após 15 minutos sem uso."
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: view.passwords && view.passwords.state === "setup" ? "Criar senha mestra…" : "Trocar senha mestra…"
                    icon.name: "document-edit"
                    onClicked: {
                        view.window.raiseWindow()
                        view.window.askMasterPassword(view.passwords.state === "setup" ? "setup" : "change")
                    }
                }
                FormCard.FormDelegateSeparator { visible: lockNow.visible }
                FormCard.FormButtonDelegate {
                    id: lockNow
                    visible: view.passwords && view.passwords.unlocked
                    text: "Bloquear agora"
                    icon.name: "lock"
                    onClicked: view.passwords.lock()
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Ver senhas salvas…"
                    icon.name: "dialog-password"
                    onClicked: view.showInSidebar("passwords")
                }
            }

            FormCard.FormHeader { title: "Permissões dos sites" }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    text: {
                        const n = view.permissions ? view.permissions.items.filter(i => !i.private).length : 0
                        return n === 0 ? "Nenhuma decisão guardada" : n === 1 ? "1 decisão guardada" : n + " decisões guardadas"
                    }
                    description: "Câmera, microfone, tela, localização e notificações, por site. “Permitir desta vez” nunca fica guardado."
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Gerenciar permissões dos sites…"
                    icon.name: "security-medium"
                    onClicked: view.showInSidebar("permissions")
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Esquecer câmera e microfone de todos os sites"
                    description: "Cada site volta a pedir na próxima vez"
                    icon.name: "camera-off"
                    onClicked: view.permissions.revokeAllMedia()
                }
            }

            FormCard.FormHeader { title: "Isolamento" }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    id: sandboxSwitch
                    text: "Isolar o navegador (bubblewrap)"
                    description: (view.store && view.store.sandbox)
                        ? "Ligado: o navegador só enxerga Downloads, suas pastas pessoais (só leitura) e os próprios dados. Recomendado."
                        : "Desligado: roda com acesso normal ao sistema (menos proteção se um site o explorar), mas o tema do KDE acompanha claro/escuro ao vivo."
                    checked: view.store ? view.store.sandbox : true
                    onToggled: {
                        // Desfaz o toggle visual na hora; quem decide (e aplica, reiniciando) é a confirmação.
                        const want = checked
                        checked = Qt.binding(() => view.store ? view.store.sandbox : true)
                        sandboxConfirm.want = want
                        sandboxConfirm.open()
                    }
                }
            }

            FormCard.FormHeader { title: "Proteções ativas" }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    icon.name: view.appInfo.sandboxed ? "security-high" : "security-low"
                    text: view.appInfo.sandboxed ? "Isolamento agora: ativo" : "Isolamento agora: desligado"
                    description: view.appInfo.sandboxed
                        ? ("Em vigor nesta sessão. Fonte: bubblewrap" + (view.appInfo.landlock ? " + Landlock." : "."))
                        : "Em vigor nesta sessão (desligado nas configurações ou KONSTELA_NO_SANDBOX=1)."
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate {
                    icon.name: view.appInfo.landlock ? "security-high" : "security-medium"
                    text: view.appInfo.landlock ? "Proteção do kernel (Landlock): ativa" : "Proteção do kernel (Landlock): indisponível"
                    description: "Impede o navegador de falar com outros programas por sockets ocultos ou mandar sinais a eles."
                }
                FormCard.FormDelegateSeparator { visible: reducedIsoDelegate.visible }
                FormCard.FormTextDelegate {
                    id: reducedIsoDelegate
                    // Isolamento reduzido: X11 (o X server fica alcançável, sem separação entre apps) ou
                    // kernel sem Landlock com escopo (sockets abstratos do sistema alcançáveis).
                    visible: view.appInfo.sandboxed && (view.appInfo.x11 || !view.appInfo.landlock)
                    icon.name: "security-low"
                    text: "Isolamento reduzido nesta sessão"
                    description: view.appInfo.x11
                        ? "Sessão X11: como o X11 não separa aplicativos, uma falha no motor poderia capturar teclado ou tela de outras janelas. Use uma sessão Wayland para o isolamento completo."
                        : "Seu kernel não tem Landlock com escopo (precisa de 6.12+): sockets ocultos do sistema ficam alcançáveis. Atualize o kernel para o isolamento completo."
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate {
                    icon.name: "internet-web-browser"
                    text: "Motor: Qt WebEngine " + (view.appInfo.qtWebEngine || "")
                    description: "Correções de segurança equivalentes ao Chrome " + (view.appInfo.securityPatch || view.appInfo.chromium || "")
                                 + ". Elas chegam pelas atualizações do sistema."
                }
            }

            FormCard.FormHeader { title: "Registro de segurança" }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    text: {
                        const n = view.securityLog ? view.securityLog.events.length : 0
                        return n === 0 ? "Nenhum evento registrado" : n === 1 ? "1 evento registrado" : n + " eventos registrados"
                    }
                    description: "Comportamentos suspeitos de sites que o Konstela bloqueou."
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Abrir registro de segurança…"
                    icon.name: "view-list-details"
                    onClicked: view.showInSidebar("security")
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Limpar registro"
                    icon.name: "edit-clear-all"
                    enabled: view.securityLog && view.securityLog.events.length > 0
                    onClicked: view.securityLog.clear()
                }
            }

            Kirigami.PromptDialog {
                id: sandboxConfirm
                parent: QQC2.Overlay.overlay
                property bool want: true
                // Com o teto o texto quebra em linhas e o modal fica bem distribuído (não largo demais).
                maximumWidth: Kirigami.Units.gridUnit * 26
                title: want ? "Ligar o isolamento?" : "Desligar o isolamento?"
                subtitle: want
                    ? "O Konstela vai fechar e abrir de novo, isolado com o bubblewrap — mais proteção caso um site tente explorar o navegador."
                    : "O Konstela vai fechar e abrir de novo SEM isolamento: passa a ter acesso normal ao sistema, "
                      + "com menos proteção se um site o explorar. Em troca, o tema do KDE acompanha claro/escuro ao "
                      + "vivo. Só desligue se precisar."
                standardButtons: Kirigami.Dialog.NoButton
                customFooterActions: [
                    Kirigami.Action {
                        text: "Cancelar"
                        icon.name: "dialog-cancel"
                        onTriggered: sandboxConfirm.close()
                    },
                    Kirigami.Action {
                        text: sandboxConfirm.want ? "Ligar e reiniciar" : "Desligar e reiniciar"
                        icon.name: "system-reboot"
                        onTriggered: {
                            if (view.store) view.store.setSandbox(sandboxConfirm.want)
                            sandboxConfirm.close()
                            if (view.cleaner) view.cleaner.restartForMode()
                        }
                    }
                ]
            }
        }
    }

    // ---------------------------------------------------------------- Desempenho
    Component {
        id: performancePage
        FormCard.FormCardPage {
            id: perfPage
            readonly property var prefs: view.store ? view.store.resourcePrefs : ({})
            readonly property var freezeOptions: [1, 2, 5, 10, 30]
            readonly property var discardOptions: [30, 60, 180, 0]

            FormCard.FormHeader { title: "Memória agora" }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    icon.name: !view.resources ? "" : view.resources.pressure >= 2 ? "dialog-error"
                             : view.resources.pressure === 1 ? "dialog-warning" : "speedometer"
                    text: !view.resources ? "" : "O Konstela está usando cerca de " + view.resources.konstelaMB + " MB"
                    description: !view.resources ? "" :
                        "Livre no sistema: " + (view.resources.availableMB / 1024).toFixed(1) + " de "
                        + (view.resources.totalMB / 1024).toFixed(1) + " GB"
                        + (view.resources.pressure >= 2 ? " — memória crítica: abas paradas estão saindo da memória"
                           : view.resources.pressure === 1 ? " — memória apertada: abas paradas saem da memória aos poucos" : "")
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Liberar memória agora"
                    description: "Tira da memória todas as abas paradas que podem ser recarregadas"
                    icon.name: "edit-clear"
                    onClicked: { view.resources.freeNow(); refreshLater.start() }
                }
                Timer { id: refreshLater; interval: 2500; onTriggered: view.resources.refresh() }
                // O número só é medido enquanto esta tela está à vista
                Timer { interval: 15000; repeat: true; running: perfPage.visible && view.resources !== null; onTriggered: view.resources.refresh() }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Gerenciador de tarefas"
                    description: "Quanto cada aba gasta de memória e processador (Shift+Esc)"
                    icon.name: "speedometer"
                    onClicked: { view.close(); view.window.raiseWindow(); view.window.openTaskManager() }
                }
            }

            FormCard.FormHeader { title: "Abas paradas" }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: "Pôr abas paradas em repouso"
                    description: "Economiza memória e bateria. Abas em repouso ficam com o título apagado."
                    checked: perfPage.prefs.enabled === true
                    onToggled: view.store.setResourcePref("enabled", checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormComboBoxDelegate {
                    text: "Congelar depois de"
                    description: "A aba para de usar o processador, mas continua na memória"
                    enabled: perfPage.prefs.enabled === true
                    model: ["1 minuto", "2 minutos", "5 minutos", "10 minutos", "30 minutos"]
                    currentIndex: Math.max(0, perfPage.freezeOptions.indexOf(perfPage.prefs.freezeMinutes))
                    onActivated: (i) => view.store.setResourcePref("freezeMinutes", perfPage.freezeOptions[i])
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: "Comprimir abas em repouso"
                    description: view.compactor && view.compactor.available
                        ? "A memória das abas congeladas vai para a memória comprimida do sistema (zram), ocupando bem menos. A aba volta na hora, sem recarregar."
                        : "Indisponível: precisa do Konstela isolado (o normal) e de swap ou zram no sistema."
                    enabled: perfPage.prefs.enabled === true && !!(view.compactor && view.compactor.available)
                    checked: perfPage.prefs.compress !== false && !!(view.compactor && view.compactor.available)
                    onToggled: view.store.setResourcePref("compress", checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormComboBoxDelegate {
                    text: "Tirar da memória depois de"
                    description: "A aba recarrega quando você voltar para ela. O padrão é só quando a memória aperta de verdade: até lá as abas paradas ficam congeladas (sem processador) e comprimidas, sem recarregar à toa."
                    enabled: perfPage.prefs.enabled === true
                    model: ["30 minutos", "1 hora", "3 horas", "Só quando faltar memória"]
                    currentIndex: Math.max(0, perfPage.discardOptions.indexOf(perfPage.prefs.discardMinutes))
                    onActivated: (i) => view.store.setResourcePref("discardMinutes", perfPage.discardOptions[i])
                }
            }
            FormCard.FormSectionText {
                text: "Nunca entram em repouso: a aba aberta, abas tocando som ou vídeo, usando câmera, microfone ou tela, carregando ou com texto digitado e ainda não enviado."
            }

            FormCard.FormHeader { title: "Vídeo" }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: "Vídeo mais leve no YouTube"
                    description: "O YouTube passa a enviar um formato que a placa de vídeo decodifica: sem AV1 e, se a placa não decodificar VP9, H.264. Menos processador, calor e bateria. Vale para vídeos abertos depois de mudar."
                    checked: perfPage.prefs.avoidAv1 === true
                    onToggled: view.store.setResourcePref("avoidAv1", checked)
                }
            }

            FormCard.FormHeader { title: "Gráficos" }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    id: gpuSwitch
                    text: "Aceleração por GPU"
                    description: "Deixa a placa de vídeo desenhar e rolar as páginas (mais fluido, menos processador). Desligue só se aparecerem falhas de imagem ou travamentos — aí tudo passa a ser desenhado pelo processador."
                    checked: perfPage.prefs.gpuAcceleration !== false
                    onToggled: view.store.setResourcePref("gpuAcceleration", checked)
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormSwitchDelegate {
                    text: "Decodificar vídeo na GPU (VA-API)"
                    description: "A placa de vídeo decodifica o vídeo (menos processador, calor e bateria). Precisa da aceleração por GPU ligada. Em alguns drivers o vídeo pode sair preto ou verde — se acontecer, desligue."
                    enabled: gpuSwitch.checked
                    checked: perfPage.prefs.hwVideoDecode === true && gpuSwitch.checked
                    onToggled: view.store.setResourcePref("hwVideoDecode", checked)
                }
            }
            FormCard.FormSectionText { text: "As mudanças de Gráficos valem ao reabrir o navegador." }

            Component.onCompleted: if (view.resources) view.resources.refresh()
        }
    }

    // ---------------------------------------------------------------- Plasma
    Component {
        id: plasmaPage
        FormCard.FormCardPage {
            component PlasmaSwitch: FormCard.FormSwitchDelegate {
                property string key
                checked: view.store ? view.store.plasmaPrefs[key] === true : false
                onToggled: view.store.setPlasmaPref(key, checked)
            }

            FormCard.FormHeader { title: "Downloads" }
            FormCard.FormCard {
                PlasmaSwitch {
                    key: "panelDownloads"
                    text: "Mostrar downloads no painel do Plasma"
                    description: "Progresso, pausar e cancelar nas notificações; ao terminar, “Abrir” e “Mostrar na pasta”"
                }
                FormCard.FormDelegateSeparator {}
                PlasmaSwitch {
                    key: "taskbarProgress"
                    text: "Progresso no ícone da barra de tarefas"
                    description: "Barra de progresso e número de downloads em andamento"
                }
                FormCard.FormDelegateSeparator {}
                PlasmaSwitch {
                    key: "recentDownloads"
                    text: "Downloads concluídos em “Recentes”"
                    description: "No clique direito do ícone do Konstela e nos arquivos recentes do Plasma"
                }
                FormCard.FormDelegateSeparator {}
                PlasmaSwitch {
                    key: "downloadOrigin"
                    text: "Gravar de onde o arquivo foi baixado"
                    description: "O Dolphin mostra o endereço de origem no painel de informações"
                }
            }

            FormCard.FormHeader { title: "Janelas e busca" }
            FormCard.FormCard {
                PlasmaSwitch {
                    key: "activities"
                    text: "Lembrar a atividade de cada janela"
                    description: "Ao abrir, só voltam as janelas da atividade atual; as outras reabrem quando você for para a atividade delas"
                }
                FormCard.FormDelegateSeparator {}
                PlasmaSwitch {
                    key: "krunnerTabs"
                    text: "Abas abertas no KRunner"
                    description: "Digite o nome de uma aba no KRunner para ir direto até ela (abas anônimas nunca aparecem)"
                }
            }

            FormCard.FormHeader { title: "KDE Connect" }
            FormCard.FormCard {
                Repeater {
                    model: view.plasma ? view.plasma.devices : []
                    delegate: FormCard.FormTextDelegate {
                        required property var modelData
                        icon.name: modelData.type === "smartphone" ? "smartphone" : modelData.type === "tablet" ? "tablet" : "computer"
                        text: modelData.name
                        description: "Conectado: dá para enviar páginas pelo menu “Compartilhar página”"
                    }
                }
                FormCard.FormTextDelegate {
                    visible: !view.plasma || view.plasma.devices.length === 0
                    icon.name: "kdeconnect"
                    text: "Nenhum aparelho conectado agora"
                    description: "Pareie o celular no aplicativo KDE Connect para enviar páginas a ele."
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Procurar aparelhos de novo"
                    icon.name: "view-refresh"
                    onClicked: view.plasma.refreshDevices()
                }
            }

            FormCard.FormHeader { title: "Extensões" }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    text: {
                        const n = view.extensions ? view.extensions.items.length : 0
                        return n === 0 ? "Nenhuma extensão instalada" : n === 1 ? "1 extensão instalada" : n + " extensões instaladas"
                    }
                    description: "Extensões têm acesso às páginas que você visita: instale só as de confiança."
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormButtonDelegate {
                    text: "Gerenciar extensões…"
                    icon.name: "plugins"
                    onClicked: view.showInSidebar("extensions")
                }
            }
            Component.onCompleted: if (view.plasma) view.plasma.refreshDevices()
        }
    }

    // ---------------------------------------------------------------- Sobre
    Component {
        id: aboutPage
        FormCard.AboutPage {
            aboutData: ({
                displayName: "Konstela",
                productName: "konstela",
                componentName: "konstela",
                desktopFileName: "konstela",
                programLogo: "konstela",
                shortDescription: "Navegador web para o KDE Plasma",
                version: view.appInfo.version || "",
                homepage: "https://marleys439.github.io/konstela/",
                bugAddress: "https://github.com/MarleyS439/konstela/issues",
                copyrightStatement: "© 2026 MarleyS439. Todos os direitos reservados.",
                otherText: "Motor: Qt WebEngine " + (view.appInfo.qtWebEngine || "") + " (Chromium "
                           + (view.appInfo.chromium || "") + ", correções de segurança até " + (view.appInfo.securityPatch || "?") + ")\n"
                           + "Isolamento: " + (view.appInfo.sandboxed ? "bubblewrap" + (view.appInfo.landlock ? " + Landlock" : "") : "desligado") + "\n"
                           + "Interface: Kirigami e Kirigami Addons",
                authors: [],
                credits: [],
                translators: [],
                licenses: [{ name: "Proprietária, de uso gratuito", text: "Você pode baixar o Konstela das versões oficiais e usá-lo de graça, em casa ou no trabalho. Redistribuir, modificar, revender ou reaproveitar o código depende de autorização do autor.", url: "https://github.com/MarleyS439/konstela/blob/main/LICENSE", spdx: "LicenseRef-Konstela-Proprietary" }]
            })

            FormCard.FormHeader { title: "Desenvolvedor" }
            FormCard.FormCard {
                FormCard.AbstractFormDelegate {
                    background: null
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        KirigamiComponents.Avatar {
                            implicitWidth: Kirigami.Units.iconSizes.large
                            implicitHeight: implicitWidth
                            name: "MarleyS439"
                            source: Qt.resolvedUrl("../icons/dev-profile.jpg")
                            imageMode: KirigamiComponents.Avatar.ImageMode.AlwaysShowImage
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            QQC2.Label {
                                Layout.fillWidth: true
                                text: "MarleyS439"
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            QQC2.Label {
                                Layout.fillWidth: true
                                text: "Autor e desenvolvedor do Konstela"
                                opacity: 0.65
                                font: Kirigami.Theme.smallFont
                                elide: Text.ElideRight
                            }
                        }
                        QQC2.ToolButton {
                            icon.name: "internet-web-browser"
                            text: "GitHub"
                            display: QQC2.AbstractButton.TextBesideIcon
                            onClicked: Qt.openUrlExternally("https://github.com/MarleyS439")
                            QQC2.ToolTip.text: "https://github.com/MarleyS439"
                            QQC2.ToolTip.visible: hovered
                        }
                    }
                }
            }
        }
    }
}
