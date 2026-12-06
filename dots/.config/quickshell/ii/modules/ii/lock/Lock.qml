pragma ComponentBehavior: Bound
import qs.modules.common.panels.lock
import Quickshell
import Quickshell.Hyprland

LockScreen {
    id: root

    lockSurface: LockSurface {
        context: root.context
    }
}
