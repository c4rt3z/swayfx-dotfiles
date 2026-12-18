import QtQuick
import QtQuick.Layouts
import Quickshell
import "../components"
import "../singletons"
import "settings"

// Меню настроек дотфайлов: слева разделы, справа страница выбранного раздела.
//
// Открыть:  Mod+,  (см. ~/.config/sway/config)  либо вручную
//           qs ipc call panel open settings
//
// Разделы с ready: false пока только помечены «скоро» — наполняем по одному.
// Название дотфайлов и автор — в ~/.config/quickshell/settings.json.
ColumnLayout {
    id: panel

    property string section: "home"

    // высокая страница прокручивается внутри карточки, а не уезжает за её край
    readonly property real screenH: Quickshell.screens.length > 0
                                    ? Quickshell.screens[0].height : 1200
    readonly property real pageMaxHeight: Math.round(panel.screenH * 0.80)
    // окно настроек не сжимается под короткую страницу: так в нём есть воздух
    readonly property real pageMinHeight: Math.round(panel.screenH * 0.70)

    // keys — слова, по которым раздел находится поиском: «шрифт» ведёт в
    // «Внешний вид», «эквалайзер» — в «Звук» и так далее
    readonly property var sections: [
        { key: "home", name: Lang.t("Главная"), glyph: "\uf015", ready: true,
          keys: "главная обзор сводка система about" },
        { key: "appearance", name: Lang.t("Внешний вид"), glyph: "\uf1fc", ready: true,
          keys: "внешний вид обои тема цвет светлая тёмная шрифт шрифты matugen фон" },
        { key: "language", name: Lang.t("Язык"), glyph: "\uf1ab", ready: true,
          keys: "язык интерфейс регион перевод" },
        { key: "apps", name: Lang.t("Приложения"), glyph: "\uf108", ready: true,
          keys: "приложения тема gtk qt kde программы" },
        { key: "bar", name: Lang.t("Панель"), glyph: "\uf0c9", ready: true,
          keys: "панель waybar полоса модули вид размытие верх низ" },
        { key: "sidebar", name: Lang.t("Сайдбар"), glyph: "\uf0db", ready: true,
          keys: "сайдбар виджеты буфер снимки сессия погода трек" },
        { key: "weather", name: Lang.t("Погода"), glyph: "\uf185", ready: true,
          keys: "погода город прогноз ветер температура" },
        { key: "sound", name: Lang.t("Звук"), glyph: "\uf028", ready: true,
          keys: "звук громкость эквалайзер пресеты easyeffects колонки" },
        { key: "animations", name: Lang.t("Анимации"), glyph: "\uf0e4", ready: true,
          keys: "анимации анимация появление закрытие fade swayfx плавность" },
        { key: "keys", name: Lang.t("Клавиши"), glyph: "\uf11c", ready: true,
          keys: "клавиши бинды сочетания горячие перебинд" },
        { key: "languages", name: Lang.t("Раскладки"), glyph: "\uf0ac", ready: true,
          keys: "раскладки клавиатура xkb раскладка" },
        { key: "defaults", name: Lang.t("Приложения по умолчанию"), glyph: "\uf0ad", ready: true,
          keys: "приложения по умолчанию браузер терминал почта pdf" },
        { key: "services", name: Lang.t("Службы"), glyph: "\uf085", ready: true,
          keys: "службы перезапуск quickshell waybar swayidle playerctld" }
    ]

    // поиск по настройкам: по названию раздела и по словам
    property string query: ""
    readonly property var shownSections: {
        const q = query.trim().toLowerCase();
        if (q === "")
            return panel.sections;
        return panel.sections.filter(s => {
            const name = String(s.name || "").toLowerCase();
            const keys = String(s.keys || "").toLowerCase();
            return name.indexOf(q) >= 0 || keys.indexOf(q) >= 0;
        });
    }

    spacing: 0

    RowLayout {
        id: body
        Layout.fillWidth: true
        spacing: 14

        implicitHeight: Math.max(sidebar.implicitHeight, pageScroll.height)

        // ── список разделов ─────────────────────────────────────────────────

        Column {
            id: sidebar
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: 210
            spacing: 2

            // Поиск по настройкам — та же кнопка, только с полем ввода:
            // фильтрует разделы, Enter открывает первый подходящий.
            TextField {
                id: searchField
                // боковая колонка — обычный Column, а не ColumnLayout, поэтому
                // ширину задаём так же, как у строк разделов
                width: sidebar.width
                height: 30
                placeholder: Lang.t("Поиск по настройкам")
                autoFocus: true
                onEdited: value => panel.query = value
                onAccepted: {
                    if (panel.shownSections.length > 0)
                        panel.section = panel.shownSections[0].key;
                }
            }

            Repeater {
                model: panel.shownSections

                delegate: Item {
                    id: entry
                    required property var modelData

                    width: sidebar.width
                    height: 30

                    readonly property bool active: panel.section === modelData.key
                    readonly property bool ready: modelData.ready

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: entry.active
                               ? Colors.selected
                               : (hover.containsMouse && entry.ready ? Colors.selected : "transparent")
                    }

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 9
                        text: entry.modelData.glyph
                        font.pixelSize: 13
                        color: entry.active
                               ? Colors.accent
                               : (entry.ready ? Colors.dim : Qt.alpha(Colors.dim, 0.45))
                    }

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 32
                        // длинные названия разделов не должны налезать на
                        // страницу справа: ширина по сайдбару + многоточие
                        anchors.right: parent.right
                        anchors.rightMargin: 9
                        elide: Text.ElideRight
                        text: entry.modelData.name
                        font.pixelSize: 12
                        color: entry.active
                               ? Colors.accent
                               : (entry.ready ? Colors.text : Qt.alpha(Colors.dim, 0.45))
                    }

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: 9
                        text: Lang.t("скоро")
                        font.pixelSize: 10
                        color: Qt.alpha(Colors.dim, 0.55)
                        visible: !entry.ready
                    }

                    MouseArea {
                        id: hover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: entry.ready ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: if (entry.ready)
                            panel.section = entry.modelData.key
                    }
                }
            }

            // пустой результат поиска — внутри колонки разделов, а не в общей
            // строке: иначе подпись забирает ширину у страницы справа
            Label {
                width: sidebar.width
                height: 34
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                visible: panel.query.trim() !== "" && panel.shownSections.length === 0
                text: Lang.t("Ничего не найдено")
                color: Colors.dim
                font.pixelSize: 11
                wrapMode: Text.WordWrap
            }
        }

        Rectangle {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: 1
            Layout.preferredHeight: body.implicitHeight
            color: Colors.border
        }

        // ── страница раздела ────────────────────────────────────────────────

        Flickable {
            id: pageScroll
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            Layout.preferredHeight: Math.min(Math.max(contentHeight, panel.pageMinHeight),
                                             panel.pageMaxHeight)
            contentWidth: width
            contentHeight: page.item ? page.item.implicitHeight : 0
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick

            Loader {
                id: page
                width: pageScroll.width
                height: item ? item.implicitHeight : 0

                sourceComponent: {
                    if (panel.section === "home")
                        return homePage;
                    if (panel.section === "appearance")
                        return appearancePage;
                    if (panel.section === "apps")
                        return appsPage;
                    if (panel.section === "language")
                        return languagePage;
                    if (panel.section === "bar")
                        return barPage;
                    if (panel.section === "sidebar")
                        return sidebarPage;
                    if (panel.section === "weather")
                        return weatherPage;
                    if (panel.section === "sound")
                        return soundPage;
                    if (panel.section === "animations")
                        return animationsPage;
                    if (panel.section === "keys")
                        return keysPage;
                    if (panel.section === "languages")
                        return languagesPage;
                    if (panel.section === "defaults")
                        return defaultsPage;
                    if (panel.section === "services")
                        return servicesPage;
                    return null;
                }
            }
        }
    }

    // новая страница — с начала
    onSectionChanged: pageScroll.contentY = 0

    Component {
        id: homePage
        HomePage {}
    }

    Component {
        id: appearancePage
        AppearancePage {}
    }

    Component {
        id: appsPage
        AppsPage {}
    }

    Component {
        id: languagePage
        LanguagePage {}
    }

    Component {
        id: barPage
        PanelPage {}
    }

    Component {
        id: sidebarPage
        SidebarPage {}
    }

    Component {
        id: soundPage
        SoundPage {}
    }

    Component {
        id: animationsPage
        AnimationsPage {}
    }

    Component {
        id: weatherPage
        WeatherPage {}
    }

    Component {
        id: keysPage
        KeysPage {}
    }

    Component {
        id: languagesPage
        LanguagesPage {}
    }

    Component {
        id: defaultsPage
        DefaultAppsPage {}
    }

    Component {
        id: servicesPage
        ServicesPage {}
    }
}
