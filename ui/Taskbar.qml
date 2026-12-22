import QtQuick
import qs.core
import qs.services

// The task list: a horizontal strip of tiles plus wheel cycling
// (spec §7.3). Tiles come straight from the shared TasksModel.
Item {
    id: bar

    ListView {
        id: list
        anchors.left: parent.left
        anchors.leftMargin: Config.padding
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: Config.thickness - 4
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
