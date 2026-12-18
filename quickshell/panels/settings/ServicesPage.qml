import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../components"
import "../../singletons"

// Раздел «Службы»: что запускает рабочий стол и как это перезапустить.
//
// Своего состояния нет: список и команды перезапуска собирает
// scripts/system-index.py из ~/.config/sway/config (там они и живут), он же
// пишет сюда сводку ~/.cache/quickshell/system.json. Перезапуск — его команда
// restart: она запускает ту же строку, которой службу поднимает sway, поэтому
// список не разъедется с конфигом.
//
// quickshell и waybar перезапускаются через setsid: новый процесс не должен
// умереть вместе со старым, когда тот закроет свой сеанс.
ColumnLayout {
    id: page

    readonly property string sleepScript: (Quickshell.env("HOME") ?? "")
                                        + "/.config/quickshell/scripts/sleep-policy.py"
    readonly property string doctorScript: (Quickshell.env("HOME") ?? "")
                                         + "/.config/quickshell/scripts/doctor.py"
    readonly property string exportScript: (Quickshell.env("HOME") ?? "")
                                         + "/.config/quickshell/scripts/settings-export.py"
    property string doctorResult: ""
    property bool doctorOk: true
    property string exportNote: ""
    readonly property string rulesScript: (Quickshell.env("HOME") ?? "")
                                       + "/.config/quickshell/scripts/window-rules.py"
    readonly property string autostartScript: (Quickshell.env("HOME") ?? "")
                                           + "/.config/quickshell/scripts/autostart.py"
    property var rules: []
    property var autostartItems: []
    property var runningApps: []
    property var sleepState: ({ ac_minutes: 0, battery_minutes: 0, source: "ac" })
    property string sleepKey: "ac_minutes"
    property int sleepValue: 0

    readonly property string home: Quickshell.env("HOME") ?? ""
    readonly property string script: home + "/.config/quickshell/scripts/system-index.py"
    readonly property string stateFile: home + "/.cache/quickshell/system.json"

    property var services: []

    spacing: 14

    function parse(raw) {
        try {
            let j = JSON.parse(raw || "{}");
            page.services = j.services || [];
        } catch (e) {
        }
    }

    function applyAutostart(raw) {
        try {
            const data = JSON.parse((raw || "").trim() || "{}");
            if (Array.isArray(data.items))
                page.autostartItems = data.items;
        } catch (e) {
        }
    }

    function run(args) {
        Quickshell.execDetached(["python3", page.script].concat(args));
    }

    function autostartRun(args) {
        autostartAction.command = ["python3", page.autostartScript].concat(args);
        autostartAction.running = false;
        autostartAction.running = true;
    }

    function addAutostart() {
        if (autoCmd.text.trim() === "")
            return;
        page.autostartRun(["add", autoName.text.trim(), autoCmd.text.trim()]);
        autoName.text = "";
        autoCmd.text = "";
    }

    function addRule() {
        const ws = parseInt(ruleWs.text, 10);
        if (!ws || ws < 1)
            return;
        ruleProc.command = ["python3", page.rulesScript, "add",
                            ruleApp.text.trim(), String(ws)];
        ruleProc.running = false;
        ruleProc.running = true;
        ruleApp.text = "";
        ruleWs.text = "";
    }

    Component.onCompleted: {
        page.run(["build"]);
        sleepProc.running = true;
        rulesProc.running = true;
        autostartProc.running = true;
    }

    FileView {
        id: stateView

        path: page.stateFile
        watchChanges: true
        onFileChanged: reload()
        onLoaded: page.parse(typeof text === "function" ? text() : text)
    }

    Label {
        text: Lang.t("Службы рабочего стола")
        font.pixelSize: 11
        font.bold: true
        color: Colors.dim
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Repeater {
            model: page.services

            delegate: Item {
                id: row

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: 34

                Rectangle {
                    anchors.fill: parent
                    radius: Radii.md
                    color: rowHover.containsMouse ? Colors.selected : "transparent"
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 8

                    // точка состояния: работает — акцент, стоит — притушено
                    Rectangle {
                        Layout.preferredWidth: 7
                        Layout.preferredHeight: 7
                        radius: Radii.pill
                        color: row.modelData.running ? Colors.accent : Qt.alpha(Colors.dim, 0.4)
                    }

                    Label {
                        text: row.modelData.name
                        font.pixelSize: 12
                        color: Colors.text
                    }

                    Label {
                        Layout.fillWidth: true
                        text: Lang.t(row.modelData.note)
                        font.pixelSize: 10
                        color: Qt.alpha(Colors.dim, 0.75)
                        elide: Text.ElideRight
                    }

                    Label {
                        text: row.modelData.running ? Lang.t("работает") : Lang.t("остановлена")
                        font.pixelSize: 10
                        color: row.modelData.running
                               ? Qt.alpha(Colors.dim, 0.8)
                               : Qt.alpha(Colors.red, 0.9)
                    }

                    Rectangle {
                        implicitWidth: restartLabel.implicitWidth + 16
                        implicitHeight: 22
                        radius: Radii.sm
                        color: restartHover.containsMouse ? Colors.selected : "transparent"
                        border.width: 1
                        border.color: Colors.border

                        Label {
                            id: restartLabel
                            anchors.centerIn: parent
                            text: Lang.t("перезапустить")
                            font.pixelSize: 10
                            color: Colors.text
                        }

                        MouseArea {
                            id: restartHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: page.run(["restart", row.modelData.id])
                        }
                    }
                }

                MouseArea {
                    id: rowHover
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                }
            }
        }
    }

    Label {
        Layout.fillWidth: true
        text: Lang.t("Перезапуск идёт той же командой, которой службу поднимает sway, — она видна в ~/.config/sway/config. quickshell после перезапуска открывает панели заново, поэтому окно настроек закроется.")
        font.pixelSize: 10
        color: Qt.alpha(Colors.dim, 0.8)
        wrapMode: Text.WordWrap
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: Colors.border
    }

    // ── правила окон ─────────────────────────────────────────────────────
    Label {
        text: Lang.t("Правила окон")
        font.pixelSize: 11
        font.bold: true
        color: Colors.dim
    }

    Process {
        id: rulesProc
        command: ["python3", page.rulesScript, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text || "{}");
                    page.rules = data.rules || [];
                } catch (e) {
                    page.rules = [];
                }
            }
        }
    }

    Process {
        id: ruleProc
        stdout: StdioCollector {
            onStreamFinished: rulesProc.running = false, rulesProc.running = true
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 4

        Repeater {
            model: page.rules

            delegate: Item {
                id: ruleRow
                required property var modelData

                Layout.fillWidth: true
                implicitHeight: 26

                RowLayout {
                    anchors.fill: parent
                    spacing: 8

                    Label {
                        Layout.fillWidth: true
                        text: (ruleRow.modelData.app || Lang.t("любое окно"))
                              + Lang.t(" → стол ") + ruleRow.modelData.workspace
                        color: Colors.text
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }

                    Label {
                        text: "\u00d7"
                        color: ruleDel.containsMouse ? Colors.red : Colors.dim
                        font.pixelSize: 13

                        MouseArea {
                            id: ruleDel
                            anchors.fill: parent
                            anchors.margins: -5
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                ruleProc.command = ["python3", page.rulesScript,
                                                    "remove", ruleRow.modelData.id];
                                ruleProc.running = false;
                                ruleProc.running = true;
                            }
                        }
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        TextField {
            id: ruleApp
            Layout.fillWidth: true
            placeholder: Lang.t("приложение, напр. firefox")
            onAccepted: page.addRule()
        }

        TextField {
            id: ruleWs
            Layout.preferredWidth: 70
            placeholder: Lang.t("стол")
            onAccepted: page.addRule()
        }

        Item {
            implicitWidth: 86
            implicitHeight: 30

            Rectangle {
                anchors.fill: parent
                radius: Radii.md
                color: ruleAddHover.containsMouse ? Colors.selected : "transparent"
                border.width: 1
                border.color: ruleAddHover.containsMouse ? Colors.accent : Colors.divider
            }

            Label {
                anchors.centerIn: parent
                text: Lang.t("Добавить")
                color: ruleAddHover.containsMouse ? Colors.text : Colors.muted
                font.pixelSize: 11
            }

            MouseArea {
                id: ruleAddHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: page.addRule()
            }
        }
    }

    Label {
        Layout.fillWidth: true
        text: Lang.t("Правило держит приложение на своём столе. Применяет их сам "
                     + "sway: скрипт переписывает ~/.config/sway/window-rules, а sway "
                     + "подключает его через include — никаких фоновых процессов.")
        font.pixelSize: 10
        color: Qt.alpha(Colors.dim, 0.8)
        wrapMode: Text.WordWrap
    }

    // ── автозапуск приложений ─────────────────────────────────────────────
    Label {
        text: Lang.t("Автозапуск")
        font.pixelSize: 11
        font.bold: true
        color: Colors.dim
    }

    Process {
        id: autostartProc
        command: ["python3", page.autostartScript, "list"]
        stdout: StdioCollector {
            onStreamFinished: page.applyAutostart(text)
        }
    }

    Process {
        id: autostartAction
        stdout: StdioCollector {
            onStreamFinished: page.applyAutostart(text)
        }
    }

    Label {
        Layout.fillWidth: true
        visible: page.autostartItems.length === 0
        text: Lang.t("Пока пусто — добавьте приложение ниже.")
        font.pixelSize: 10
        color: Qt.alpha(Colors.dim, 0.8)
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2
        visible: page.autostartItems.length > 0

        Repeater {
            model: page.autostartItems

            delegate: Item {
                id: autoRow

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: 36

                Rectangle {
                    anchors.fill: parent
                    radius: Radii.md
                    color: autoHover.containsMouse ? Colors.selected : "transparent"
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: 6
                    spacing: 8

                    CheckBox { checked: autoRow.modelData.enabled }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        Label {
                            Layout.fillWidth: true
                            text: autoRow.modelData.name
                            color: Colors.text
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                        Label {
                            Layout.fillWidth: true
                            text: autoRow.modelData.cmd
                            color: Qt.alpha(Colors.dim, 0.75)
                            font.pixelSize: 9
                            elide: Text.ElideRight
                        }
                    }

                    Label {
                        text: "\u00d7"
                        color: autoDel.containsMouse ? Colors.red : Colors.dim
                        font.pixelSize: 13

                        MouseArea {
                            id: autoDel
                            anchors.fill: parent
                            anchors.margins: -5
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: page.autostartRun(["remove", autoRow.modelData.id])
                        }
                    }
                }

                MouseArea {
                    id: autoHover
                    anchors.fill: parent
                    hoverEnabled: true
                    z: -1
                    onClicked: page.autostartRun([
                        "set", autoRow.modelData.id,
                        autoRow.modelData.enabled ? "false" : "true"
                    ])
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        TextField {
            id: autoName
            Layout.fillWidth: true
            placeholder: Lang.t("название, напр. Telegram")
            onAccepted: page.addAutostart()
        }

        TextField {
            id: autoCmd
            Layout.fillWidth: true
            placeholder: Lang.t("команда, напр. telegram-desktop")
            onAccepted: page.addAutostart()
        }

        Item {
            implicitWidth: 86
            implicitHeight: 30

            Rectangle {
                anchors.fill: parent
                radius: Radii.md
                color: autoAddHover.containsMouse ? Colors.selected : "transparent"
                border.width: 1
                border.color: autoAddHover.containsMouse ? Colors.accent : Colors.divider
            }

            Label {
                anchors.centerIn: parent
                text: Lang.t("Добавить")
                color: autoAddHover.containsMouse ? Colors.text : Colors.muted
                font.pixelSize: 11
            }

            MouseArea {
                id: autoAddHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: page.addAutostart()
            }
        }
    }

    Label {
        Layout.fillWidth: true
        text: Lang.t("Приложения из ~/.config/autostart запускаются при входе "
                     + "в сеанс. Тумблер пишет Hidden в .desktop-файл и ничего "
                     + "не удаляет.")
        font.pixelSize: 10
        color: Qt.alpha(Colors.dim, 0.8)
        wrapMode: Text.WordWrap
    }

    // ── проверка и перенос настроек ───────────────────────────────────────
    Label {
        text: Lang.t("Проверка и перенос")
        font.pixelSize: 11
        font.bold: true
        color: Colors.dim
    }

    Process {
        id: doctorProc
        command: ["python3", page.doctorScript]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (text || "").split("\n").filter(l => l.trim() !== "");
                page.doctorResult = raw.slice(1).join("\n");
                page.doctorOk = raw.length > 0 && raw[raw.length - 1].indexOf("всё в порядке") >= 0;
            }
        }
    }

    Process {
        id: exportProc
        command: ["python3", page.exportScript, "export"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text || "{}");
                    page.exportNote = data.ok
                        ? Lang.t("Сохранено: ") + (data.file || "").replace("~", "") 
                        : Lang.t("Не получилось сохранить");
                } catch (e) {
                    page.exportNote = Lang.t("Не получилось сохранить");
                }
            }
        }
    }

    Process {
        id: importProc
        command: ["python3", page.exportScript, "import"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text || "{}");
                    page.exportNote = data.ok
                        ? Lang.t("Восстановлено настроек: ") + data.restored
                        : Lang.t("Импортировать нечего");
                } catch (e) {
                    page.exportNote = Lang.t("Импортировать нечего");
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Item {
            Layout.fillWidth: true
            implicitHeight: 30

            Rectangle {
                anchors.fill: parent
                radius: Radii.md
                color: doctorHover.containsMouse ? Colors.selected : "transparent"
                border.width: 1
                border.color: doctorHover.containsMouse ? Colors.accent : Colors.divider
            }

            Label {
                anchors.centerIn: parent
                text: Lang.t("Проверить дотфайлы")
                color: doctorHover.containsMouse ? Colors.text : Colors.muted
                font.pixelSize: 11
            }

            MouseArea {
                id: doctorHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: doctorProc.running = false, doctorProc.running = true
            }
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: 30

            Rectangle {
                anchors.fill: parent
                radius: Radii.md
                color: exportHover.containsMouse ? Colors.selected : "transparent"
                border.width: 1
                border.color: exportHover.containsMouse ? Colors.accent : Colors.divider
            }

            Label {
                anchors.centerIn: parent
                text: Lang.t("Выгрузить настройки")
                color: exportHover.containsMouse ? Colors.text : Colors.muted
                font.pixelSize: 11
            }

            MouseArea {
                id: exportHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: exportProc.running = false, exportProc.running = true
            }
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: 30

            Rectangle {
                anchors.fill: parent
                radius: Radii.md
                color: importHover.containsMouse ? Colors.selected : "transparent"
                border.width: 1
                border.color: importHover.containsMouse ? Colors.accent : Colors.divider
            }

            Label {
                anchors.centerIn: parent
                text: Lang.t("Загрузить настройки")
                color: importHover.containsMouse ? Colors.text : Colors.muted
                font.pixelSize: 11
            }

            MouseArea {
                id: importHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: importProc.running = false, importProc.running = true
            }
        }
    }

    Label {
        Layout.fillWidth: true
        visible: page.doctorResult !== ""
        text: page.doctorResult
        font.pixelSize: 10
        font.family: Fonts.panelFamily
        color: page.doctorOk ? Colors.dim : Colors.red
        wrapMode: Text.WordWrap
    }

    Label {
        Layout.fillWidth: true
        visible: page.exportNote !== ""
        text: page.exportNote
        font.pixelSize: 10
        color: Colors.dim
        wrapMode: Text.WordWrap
    }

    Label {
        Layout.fillWidth: true
        text: Lang.t("Проверка смотрит переводы, шрифты, тему значков, скрипты, "
                     + "синглтоны и сохранённые настройки. Выгрузка складывает "
                     + "сайдбар, анимации, шрифты, погоду, вид бара, сон и язык в "
                     + "один файл ~/.config/quickshell/export.json — его можно "
                     + "перенести на другую машину.")
        font.pixelSize: 10
        color: Qt.alpha(Colors.dim, 0.8)
        wrapMode: Text.WordWrap
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: Colors.border
    }

    // ── сон по простою ─────────────────────────────────────────────────────
    Label {
        text: Lang.t("Сон по простою")
        font.pixelSize: 11
        font.bold: true
        color: Colors.dim
    }

    Process {
        id: sleepProc
        command: ["python3", page.sleepScript, "state"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text || "{}");
                    page.sleepState = data;
                } catch (e) {
                }
            }
        }
    }

    Process {
        id: sleepSetProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    page.sleepState = JSON.parse(text || "{}");
                } catch (e) {
                }
            }
        }
    }

    Repeater {
        model: [
            { key: "ac_minutes", name: Lang.t("От сети"), hint: Lang.t("минут до сна") },
            { key: "battery_minutes", name: Lang.t("От батареи"), hint: Lang.t("минут до сна") }
        ]

        delegate: Item {
            id: sleepRow

            required property var modelData

            Layout.fillWidth: true
            implicitHeight: 30

            RowLayout {
                anchors.fill: parent
                spacing: 8

                Label {
                    Layout.preferredWidth: 92
                    text: sleepRow.modelData.name
                    color: Colors.text
                    font.pixelSize: 12
                }

                Slider {
                    Layout.fillWidth: true
                    from: 0
                    to: 120
                    value: Number(page.sleepState[sleepRow.modelData.key]) || 0
                    onMoved: v => {
                        const state = Object.assign({}, page.sleepState);
                        state[sleepRow.modelData.key] = Math.round(v);
                        page.sleepState = state;
                        sleepSave.restart();
                    }
                }

                Label {
                    Layout.preferredWidth: 96
                    text: (Number(page.sleepState[sleepRow.modelData.key]) || 0)
                          + Lang.t(" мин")
                          + (Number(page.sleepState[sleepRow.modelData.key]) === 0
                             ? Lang.t(" (не спит)") : "")
                    color: Colors.dim
                    font.pixelSize: 10
                }
            }
        }
    }

    Timer {
        id: sleepSave
        interval: 300
        repeat: false
        onTriggered: {
            sleepSetProc.command = ["python3", page.sleepScript, "set",
                                    page.sleepKey, String(page.sleepValue)];
            sleepSetProc.running = false;
            sleepSetProc.running = true;
        }
    }

    Label {
        Layout.fillWidth: true
        text: Lang.t("Как в Windows: отдельно для сети и для батареи. 0 — не засыпать "
                     + "вовсе. Свой сон logind не мешает: мы блокируем его и решаем сами "
                     + "(scripts/sleep-policy.py), простой считаем так же, как swayidle.")
        font.pixelSize: 10
        color: Qt.alpha(Colors.dim, 0.8)
        wrapMode: Text.WordWrap
    }
}
