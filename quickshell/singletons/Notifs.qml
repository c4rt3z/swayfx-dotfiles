pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

// Всплывающие уведомления: quickshell сам выступает демоном уведомлений
// (org.freedesktop.Notifications), поэтому отдельный dunst/swaync не нужен.
//
// Здесь только приём и список живых тостов; как они выглядят и когда гаснут —
// toasts/ToastStack.qml. Приложение запускается один раз на сессию, а если
// оболочка перезапустится, keepOnReload сохранит очередь.
Item {
    id: root

    readonly property string home: Quickshell.env("HOME") ?? ""
    readonly property string dndScript: home + "/.config/quickshell/scripts/dnd.py"

    // живые тосты: { n: Notification, key: строка }
    property var live: []

    // история последних уведомлений — её показывает сайдбар
    property var history: []
    readonly property int maxHistory: 24

    // больше четырёх карточек одновременно держать незачем
    readonly property int maxVisible: 4

    // «не беспокоить»: тосты не всплывают, но в историю всё равно пишем
    property bool dnd: false
    property double dndUntil: 0

    function applyDnd(raw) {
        let data = null;
        try {
            data = JSON.parse((raw || "").trim() || "{}");
        } catch (e) {
            data = null;
        }
        if (!data || typeof data !== "object")
            return;
        const was = root.dnd;
        root.dnd = data.on === true;
        root.dndUntil = Number(data.until) || 0;
        if (root.dnd && !was)
            root.clear();
    }

    function refreshDnd() {
        if (!dndProc.running) {
            dndProc.command = ["python3", root.dndScript, "state"];
            dndProc.running = true;
        }
    }

    function toggleDnd() {
        if (dndAction.running)
            return;
        dndAction.command = ["python3", root.dndScript, "toggle"];
        dndAction.running = true;
    }

    Process {
        id: dndProc
        command: ["python3", root.dndScript, "state"]
        stdout: StdioCollector {
            onStreamFinished: root.applyDnd(text)
        }
    }

    Process {
        id: dndAction
        command: ["python3", root.dndScript, "toggle"]
        stdout: StdioCollector {
            onStreamFinished: root.applyDnd(text)
        }
    }

    FileView {
        path: root.home + "/.config/quickshell/dnd.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.applyDnd(typeof text === "function" ? text() : text)
    }

    Timer {
        interval: 30000
        repeat: true
        running: root.dnd && root.dndUntil > 0
        onTriggered: root.refreshDnd()
    }

    Component.onCompleted: root.refreshDnd()

    NotificationServer {
        id: server

        keepOnReload: true
        bodySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        actionsSupported: true

        onNotification: notification => root.push(notification)
    }

    function push(n) {
        if (!n)
            return;
        // в историю кладём текст: сам объект уведомления живёт недолго
        root.history = [{
            app: n.appName || "",
            summary: n.summary || "",
            body: n.body || "",
            time: Date.now()
        }].concat(root.history).slice(0, root.maxHistory);
        if (root.dnd) {
            // режим «не беспокоить»: карточку не показываем, сразу закрываем
            n.tracked = true;
            n.dismiss();
            return;
        }
        // помечаем «занято»: иначе сервер сам закроет уведомление по таймауту
        // раньше, чем мы успеем его показать
        n.tracked = true;
        const entry = { n: n, key: "n" + n.id + "-" + Date.now() };
        const list = root.live.filter(e => e.n !== n);
        list.unshift(entry);
        root.live = list.slice(0, root.maxVisible);
        n.closed.connect(function () {
            root.remove(n);
        });
    }

    // Уведомление сначала гаснет (этим занимается тост), и только потом
    // уходит из списка — иначе карточка исчезала бы мгновенно.
    function remove(n) {
        root.live = root.live.map(e => e.n === n
                                      ? Object.assign({}, e, { leaving: true })
                                      : e);
        leaveTimer.restart();
    }

    Timer {
        id: leaveTimer
        interval: 280
        repeat: false
        onTriggered: root.live = root.live.filter(e => !e.leaving);
    }

    // Esc в панелях и кнопка в тосте зовут это
    function drop(n) {
        root.remove(n);
        if (n)
            n.dismiss();
    }

    function clear() {
        const list = root.live.slice();
        root.live = [];
        for (const e of list)
            e.n.dismiss();
    }
}
