import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../singletons"

// Переключатель режима питания (power-profiles-daemon): три плитки в ряд.
// Используется в сайдбаре и в панели батареи; состояние читает
// scripts/power-profile.py, поэтому внешние переключения тоже подхватываются.
ColumnLayout {
    id: pp

    readonly property string home: Quickshell.env("HOME") ?? ""
    readonly property string script: home + "/.config/quickshell/scripts/power-profile.py"

    property bool available: true
    property string active: ""
    property string error: ""
    property bool busy: false
    property bool live: true

    readonly property var modes: [
        { id: "power-saver", name: Lang.t("Экономия"), icon: "\uf06c" },
        { id: "balanced", name: Lang.t("Баланс"), icon: "\uf24e" },
        { id: "performance", name: Lang.t("Максимум"), icon: "\uf0e7" }
    ]

    spacing: 5

    function apply(raw) {
        try {
            const data = JSON.parse((raw || "").trim() || "{}");
            pp.available = data.available === true;
            pp.active = data.active || "";
            pp.error = data.error || "";
        } catch (e) {
        }
    }

    function choose(profile) {
        if (!pp.available || pp.busy)
            return;
        pp.busy = true;
        setProc.command = ["python3", pp.script, "set", profile];
        setProc.running = false;
        setProc.running = true;
    }

    Process {
        id: stateProc
        command: ["python3", pp.script, "state"]
        stdout: StdioCollector {
            onStreamFinished: pp.apply(text)
        }
    }

    Process {
        id: setProc
        command: ["python3", pp.script, "state"]
        stdout: StdioCollector {
            onStreamFinished: {
                pp.busy = false;
                pp.apply(text);
            }
        }
        onExited: pp.busy = false
    }

    Timer {
        interval: 4000
        repeat: true
        running: pp.visible && pp.live
        onTriggered: if (!stateProc.running && !setProc.running && !pp.busy)
                         stateProc.running = true
    }

    Component.onCompleted: stateProc.running = true

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        visible: pp.available

        Repeater {
            model: pp.modes

            delegate: Item {
                id: modeTile

                required property var modelData

                readonly property bool current: pp.active === modelData.id

                Layout.fillWidth: true
                implicitHeight: 38

                Rectangle {
                    anchors.fill: parent
                    radius: Radii.lg
                    color: modeTile.current ? Colors.selected
                         : (modeHover.containsMouse ? Colors.selected : "transparent")
                    border.width: 1
                    border.color: modeTile.current ? Colors.accent
                                : (modeHover.containsMouse ? Colors.accent : Colors.divider)
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 1

                    Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: modeTile.modelData.icon
                        color: modeTile.current ? Colors.accent
                             : (modeHover.containsMouse ? Colors.text : Colors.muted)
                        font.pixelSize: 13
                    }
                    Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: modeTile.modelData.name
                        color: modeTile.current ? Colors.text
                             : (modeHover.containsMouse ? Colors.text : Colors.muted)
                        font.pixelSize: 9
                    }
                }

                MouseArea {
                    id: modeHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pp.choose(modeTile.modelData.id)
                }
            }
        }
    }

    Label {
        Layout.fillWidth: true
        visible: !pp.available && pp.error !== ""
        text: pp.error
        color: Qt.alpha(Colors.dim, 0.85)
        font.pixelSize: 10
        wrapMode: Text.WordWrap
    }
}
