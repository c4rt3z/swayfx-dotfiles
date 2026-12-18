import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import "../singletons"

// Bluetooth: выключатель адаптера, поиск устройств и список сопряжённых.
// Живёт в Quickshell.Bluetooth (BlueZ по D-Bus), поэтому состояние и заряд
// наушников обновляются сами. Используется в панели Bluetooth и в сайдбаре.
ColumnLayout {
    id: bt

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool hasAdapter: bt.adapter !== null && bt.adapter !== undefined
    readonly property bool powered: bt.hasAdapter && bt.adapter.enabled === true
    readonly property bool scanning: bt.hasAdapter && bt.adapter.discovering === true

    property int tick: 0
    property bool active: true

    // список пересобираем по тику: так сортировка и подписи не отстают,
    // даже если модель BlueZ не присылает сигнал на каждое изменение
    readonly property var devices: {
        bt.tick;
        if (!bt.hasAdapter)
            return [];
        const model = bt.adapter.devices;
        const src = model && model.values ? model.values : [];
        const list = [];
        for (let i = 0; i < src.length; i++) {
            const d = src[i];
            if (!d)
                continue;
            const alias = d.name || "";
            const real = d.deviceName || "";
            if (d.connected || d.paired || d.bonded
                    || real !== "" || (alias !== "" && alias !== d.address))
                list.push(d);
        }
        list.sort((a, b) => {
            const ra = a.connected ? 0 : ((a.paired || a.bonded) ? 1 : 2);
            const rb = b.connected ? 0 : ((b.paired || b.bonded) ? 1 : 2);
            if (ra !== rb)
                return ra - rb;
            return bt.deviceName(a).localeCompare(bt.deviceName(b));
        });
        return list;
    }

    spacing: 8

    function deviceName(d) {
        return d.name || d.deviceName || d.address || "?";
    }

    function iconFor(d) {
        const ic = (d.icon || "").toLowerCase();
        if (ic.indexOf("headphone") >= 0 || ic.indexOf("headset") >= 0)
            return "\uf025";
        if (ic.indexOf("speaker") >= 0 || ic.indexOf("audio") >= 0)
            return "\uf028";
        if (ic.indexOf("keyboard") >= 0)
            return "\uf11c";
        if (ic.indexOf("mouse") >= 0)
            return "\uf245";
        if (ic.indexOf("phone") >= 0)
            return "\uf3cd";
        if (ic.indexOf("computer") >= 0)
            return "\uf108";
        return "\uf293";
    }

    function statusFor(d) {
        const bits = [];
        if (d.connected)
            bits.push(Lang.t("подключено"));
        else if (d.state === BluetoothDeviceState.Connecting)
            bits.push(Lang.t("подключение…"));
        else if (d.state === BluetoothDeviceState.Disconnecting)
            bits.push(Lang.t("отключение…"));
        else if (d.pairing)
            bits.push(Lang.t("подключение…"));
        else if (d.paired || d.bonded)
            bits.push(Lang.t("не подключено"));
        else
            bits.push(Lang.t("найдено"));
        if (d.batteryAvailable) {
            const pct = d.battery <= 1 ? Math.round(d.battery * 100)
                                       : Math.round(d.battery);
            bits.push(pct + "%");
        }
        return bits.join(" · ");
    }

    function actionFor(d) {
        if (d.connected)
            return Lang.t("Отключить");
        if (d.pairing)
            return Lang.t("Отмена");
        if (d.state === BluetoothDeviceState.Connecting)
            return Lang.t("Подключение…");
        if (d.state === BluetoothDeviceState.Disconnecting)
            return Lang.t("Отключение…");
        if (d.paired || d.bonded)
            return Lang.t("Подключить");
        return Lang.t("Подключить");
    }

    function toggleDevice(d) {
        if (!d)
            return;
        if (d.connected) {
            d.disconnect();
        } else if (d.pairing) {
            d.cancelPair();
        } else if (d.paired || d.bonded) {
            d.trusted = true;
            d.connect();
        } else {
            d.trusted = true;
            d.pair();
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: bt.visible && bt.active
        onTriggered: bt.tick += 1
    }

    Timer {
        id: scanStop
        interval: 30000
        repeat: false
        onTriggered: if (bt.hasAdapter && bt.adapter.discovering)
                         bt.adapter.discovering = false
    }

    // ── выключатель ─────────────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        visible: bt.hasAdapter

        Label {
            Layout.fillWidth: true
            text: !bt.powered ? Lang.t("выключен")
                  : (bt.scanning ? Lang.t("поиск устройств…") : Lang.t("включён"))
            color: bt.powered ? Colors.accent : Colors.dim
            font.pixelSize: 11
        }

        Rectangle {
            implicitWidth: 38
            implicitHeight: 18
            radius: Radii.pill
            color: bt.powered ? Colors.accent : Colors.track

            Rectangle {
                width: 12
                height: 12
                radius: Radii.pill
                y: 3
                x: bt.powered ? parent.width - width - 3 : 3
                color: bt.powered ? Colors.onAccent : Colors.accent
                Behavior on x { NumberAnimation { duration: 120 } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: bt.adapter.enabled = !bt.powered
            }
        }
    }

    Label {
        Layout.fillWidth: true
        visible: !bt.hasAdapter
        text: Lang.t("адаптер Bluetooth не найден")
        color: Colors.dim
        font.pixelSize: 11
    }

    // ── поиск ───────────────────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        visible: bt.powered

        Item {
            implicitWidth: scanLabel.implicitWidth + 20
            implicitHeight: 26

            Rectangle {
                anchors.fill: parent
                radius: Radii.md
                color: scanHover.containsMouse ? Colors.selected : "transparent"
                border.width: 1
                border.color: bt.scanning ? Colors.accent
                            : (scanHover.containsMouse ? Colors.accent : Colors.divider)
            }

            Label {
                id: scanLabel
                anchors.centerIn: parent
                text: bt.scanning ? Lang.t("Остановить поиск") : Lang.t("Найти устройства")
                color: scanHover.containsMouse || bt.scanning ? Colors.text : Colors.muted
                font.pixelSize: 10
            }

            MouseArea {
                id: scanHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    bt.adapter.discovering = !bt.scanning;
                    if (bt.scanning)
                        scanStop.restart();
                    else
                        scanStop.stop();
                }
            }
        }

        Label {
            Layout.fillWidth: true
            text: bt.devices.length > 0 ? (bt.devices.length + "") : ""
            color: Qt.alpha(Colors.dim, 0.7)
            font.pixelSize: 10
            horizontalAlignment: Text.AlignRight
        }
    }

    // ── устройства ──────────────────────────────────────────────────────
    Label {
        Layout.fillWidth: true
        visible: bt.powered && bt.devices.length === 0
        text: Lang.t("Устройств нет — включите Bluetooth и нажмите «Найти устройства»")
        color: Colors.dim
        font.pixelSize: 10
        wrapMode: Text.WordWrap
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 3
        visible: bt.powered && bt.devices.length > 0

        Repeater {
            model: bt.devices

            delegate: Item {
                id: devRow

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: 42

                Rectangle {
                    anchors.fill: parent
                    radius: Radii.lg
                    color: devHover.containsMouse ? Colors.selected : "transparent"
                    border.width: 1
                    border.color: devHover.containsMouse ? Colors.accent : Colors.divider
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 9

                    Label {
                        text: bt.iconFor(devRow.modelData)
                        color: devRow.modelData.connected ? Colors.accent : Colors.muted
                        font.pixelSize: 16
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        Label {
                            Layout.fillWidth: true
                            text: bt.deviceName(devRow.modelData)
                            color: Colors.text
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }

                        Label {
                            Layout.fillWidth: true
                            text: bt.statusFor(devRow.modelData)
                            color: devRow.modelData.connected ? Colors.accent : Colors.dim
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    Label {
                        text: bt.actionFor(devRow.modelData)
                        color: devHover.containsMouse
                               ? Colors.accent
                               : (devRow.modelData.connected ? Colors.text : Colors.muted)
                        font.pixelSize: 10
                    }
                }

                MouseArea {
                    id: devHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bt.toggleDevice(devRow.modelData)
                }
            }
        }
    }
}
