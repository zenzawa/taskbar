import QtQuick
import qs.core
import qs.services

// The task list: a horizontal strip of tiles plus wheel cycling
// (spec §7.3). Tiles come straight from the shared TasksModel.
Item {
    id: bar

    ListView {
        id: list
        // No bar padding: tiles run flush from the left edge and take the
        // full height of the taskbar (user request 2026-12-22).
        anchors.left: parent.left
        width: parent.width
        height: Config.thickness
        orientation: Qt.Horizontal
        spacing: Config.spacing
        clip: true
        interactive: false          // no drag-scrolling (stock doesn't either)
        model: TaskService.tasksModel
        delegate: TaskTile {}
    }

    WheelHandler {
        // magic number 15 for a common "one scroll" notch
        // (https://doc.qt.io/qt-6/qml-qtquick-wheelhandler.html#rotation-prop)
        onWheel: {
            if (Config.wheelAction !== "cycleTasks") return
            let increment = 0
            let r = rotation            // local copy: guarantees loop termination
            while (r >= 15) { r -= 15; increment++ }
            while (r <= -15) { r += 15; increment-- }
            rotation = r                // drain the accumulator (stock pattern)
            if (Config.wheelReverse) increment = -increment
            while (increment !== 0) {
                Actions.cycleTask(increment > 0)
                increment += increment < 0 ? 1 : -1
            }
        }
    }
}
