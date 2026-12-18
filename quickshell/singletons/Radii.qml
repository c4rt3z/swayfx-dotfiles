pragma Singleton
import QtQuick

// Шкала скруглений. Значения — по роли элемента, а не «на глаз»:
//   xs   — тонкие полоски, метки и мелкие детали;
//   sm   — компактные элементы вроде флажков и кнопок-иконок;
//   md   — поля ввода, кнопки и строки списков;
//   lg   — карточки, плитки и вложенные блоки;
//   xl   — внешние панели и окна;
//   pill — круглые точки, ползунки и переключатели.
QtObject {
    readonly property int xs: 2
    readonly property int sm: 4
    readonly property int md: 6
    readonly property int lg: 8
    readonly property int xl: 10
    readonly property int pill: 999
}
