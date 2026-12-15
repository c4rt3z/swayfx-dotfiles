import QtQuick
import QtQuick.Layouts
import "../components"
import "../singletons"

// Панель Bluetooth: открывается кнопкой в waybar или из сайдбара.
// Вся логика — в components/BluetoothControl.qml, чтобы не дублировать её.
ColumnLayout {
    id: p

    spacing: 10

    BluetoothControl {
        Layout.fillWidth: true
    }
}
