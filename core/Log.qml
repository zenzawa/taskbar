// Log singleton — tagged console logging helper (spec §9 core/Log.qml).
// Keeps every log line prefixed and greppable: `qs` logs go to
// /run/user/<uid>/quickshell/by-id/<id>/log.qslog.
pragma Singleton

import Quickshell

Singleton {
    id: root

    readonly property string prefix: "[taskbar]"

    function log(scope, msg) {
        console.log(root.prefix + ":" + scope + "]", msg);
    }

    function warn(scope, msg) {
        console.warn(root.prefix + ":" + scope + "]", msg);
    }
}