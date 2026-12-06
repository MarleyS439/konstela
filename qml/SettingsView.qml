// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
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
    property var passwords
    property var adblock
    property var permissions
    property var securityLog
    property var defaultBrowser
    property var extensions
    property var plasma
    property var resources
    property var appInfo: ({})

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
                keywords: ["navegador padrão", "buscador", "pesquisa", "modo escuro", "aparência"]
                page: () => generalPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "privacy"; text: "Privacidade"; icon.name: "view-private"
                keywords: ["bloqueador", "anúncios", "apagar", "dados", "cookies", "histórico"]
                page: () => privacyPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "passwords"; text: "Senhas"; icon.name: "dialog-password"
                keywords: ["senha mestra", "kwallet", "bloquear"]
                page: () => passwordsPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "permissions"; text: "Permissões dos sites"; icon.name: "security-medium"
                keywords: ["câmera", "microfone", "localização", "notificações", "tela"]
                page: () => permissionsPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "security"; text: "Segurança"; icon.name: "security-high"
                keywords: ["isolamento", "sandbox", "landlock", "registro", "motor"]
                page: () => securityPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "performance"; text: "Desempenho"; icon.name: "speedometer"
                keywords: ["memória", "ram", "abas", "repouso", "congelar", "descartar", "recursos"]
                page: () => performancePage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "plasma"; text: "Integração com o Plasma"; icon.name: "plasma"
                keywords: ["kde connect", "downloads", "barra de tarefas", "atividades", "krunner", "dolphin"]
                page: () => plasmaPage
            },
            KirigamiSettings.ConfigurationModule {
                moduleId: "extensions"; text: "Extensões"; icon.name: "plugins"
                page: () => extensionsPage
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

            FormCard.FormHeader { title: "Aparência" }
            FormCard.FormCard {
                FormCard.FormSwitchDelegate {
                    text: "Modo escuro nos sites"
                    description: "Escurece páginas que não têm tema escuro próprio"
                    checked: view.store ? view.store.forceDark : false
                    onToggled: view.store.setForceDark(checked)
                }
            }
        }
    }

    // ---------------------------------------------------------------- Privacidade
    Component {
        id: privacyPage
        FormCard.FormCardPage {
            FormCard.FormHeader { title: "Bloqueador de anúncios e rastreadores" }
            FormCard.FormCard {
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

            FormCard.FormHeader { title: "Listas" }
            FormCard.FormCard {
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

            FormCard.FormHeader { title: "DNS seguro" }
            FormCard.FormCard {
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

            FormCard.FormHeader { title: "Minhas regras" }
            FormCard.FormCard {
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
                visible: view.store && view.store.adblockAllow.length > 0
            }
            FormCard.FormCard {
                visible: view.store && view.store.adblockAllow.length > 0
                Repeater {
                    model: view.store ? view.store.adblockAllow : []
                    delegate: FormCard.FormTextDelegate {
                        required property var modelData
                        text: modelData
                        textItem.textFormat: Text.PlainText
                        trailing: QQC2.ToolButton {
                            icon.name: "list-remove"
                            text: "Voltar a bloquear"
                            display: QQC2.AbstractButton.IconOnly
                            QQC2.ToolTip.text: text
                            QQC2.ToolTip.visible: hovered
                            onClicked: view.store.setAdblockAllowed(modelData, false)
                        }
                    }
                }
            }

            FormCard.FormHeader { title: "Dados de navegação" }
            FormCard.FormCard {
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
                    onClicked: { view.window.raiseWindow(); view.window.openClearDialog() }
                }
            }
        }
    }

    // ---------------------------------------------------------------- Senhas
    Component {
        id: passwordsPage
        FormCard.FormCardPage {
            FormCard.FormHeader { title: "Senha mestra" }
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
        }
    }

    // ---------------------------------------------------------------- Permissões
    Component {
        id: permissionsPage
        FormCard.FormCardPage {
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
        }
    }

    // ---------------------------------------------------------------- Segurança
    Component {
        id: securityPage
        FormCard.FormCardPage {
            FormCard.FormHeader { title: "Proteções ativas" }
            FormCard.FormCard {
                FormCard.FormTextDelegate {
                    icon.name: view.appInfo.sandboxed ? "security-high" : "security-low"
                    text: view.appInfo.sandboxed ? "Isolamento do Konstela: ativo" : "Isolamento do Konstela: desligado"
                    description: view.appInfo.sandboxed
                        ? "O navegador só enxerga Downloads, suas pastas pessoais (só leitura) e os próprios dados."
                        : "Aberto com KONSTELA_NO_SANDBOX=1 ou sem bubblewrap instalado."
                }
                FormCard.FormDelegateSeparator {}
                FormCard.FormTextDelegate {
                    icon.name: view.appInfo.landlock ? "security-high" : "security-medium"
                    text: view.appInfo.landlock ? "Proteção do kernel (Landlock): ativa" : "Proteção do kernel (Landlock): indisponível"
                    description: "Impede o navegador de falar com outros programas por sockets ocultos ou mandar sinais a eles."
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
                FormCard.FormComboBoxDelegate {
                    text: "Tirar da memória depois de"
                    description: "A aba recarrega quando você voltar para ela. Com memória apertada, isso acontece antes."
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
                    text: "Evitar AV1 no YouTube"
                    description: "O YouTube passa a enviar VP9, que a placa de vídeo decodifica: menos processador, calor e bateria. A qualidade é a mesma. Vale para vídeos abertos depois de mudar."
                    checked: perfPage.prefs.avoidAv1 === true
                    onToggled: view.store.setResourcePref("avoidAv1", checked)
                }
            }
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
            Component.onCompleted: if (view.plasma) view.plasma.refreshDevices()
        }
    }

    // ---------------------------------------------------------------- Extensões
    Component {
        id: extensionsPage
        FormCard.FormCardPage {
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
                authors: [{ name: "MarleyS439", task: "Autor", emailAddress: "", webAddress: "https://github.com/MarleyS439" }],
                credits: [],
                translators: [],
                licenses: [{ name: "Proprietária, de uso gratuito", text: "Você pode baixar o Konstela das versões oficiais e usá-lo de graça, em casa ou no trabalho. Redistribuir, modificar, revender ou reaproveitar o código depende de autorização do autor.", url: "https://github.com/MarleyS439/konstela/blob/main/LICENSE", spdx: "LicenseRef-Konstela-Proprietary" }]
            })
        }
    }
}
