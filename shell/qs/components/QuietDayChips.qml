import QtQuick
import QtQuick.Layouts
import qs.services

// Shared Monday-Sunday day toggle chips for Quiet schedules (Settings and Control Center).
RowLayout {
    id: root

    property var days: [true, true, true, true, true, true, true]
    property bool controlsEnabled: true
    property bool fillWidth: false

    signal toggled(int index)

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property var dayShort: ["M", "T", "W", "T", "F", "S", "S"]
    readonly property var dayFull: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    spacing: metrics.navGap ?? 4

    Repeater {
        model: 7

        delegate: Rectangle {
            id: dayChip
            required property int index
            readonly property bool active: !!root.days?.[index]

            Layout.fillWidth: root.fillWidth
            implicitWidth: root.metrics.controlHeight ?? 28
            implicitHeight: root.metrics.controlHeight ?? 28
            radius: Theme.radius.control ?? 8
            color: active ? Theme.color.accent : (dayMouse.containsMouse ? Theme.color.hover : Theme.color.well)
            border.width: activeFocus || !active ? Theme.hairlineWidth : 0
            border.color: activeFocus ? Theme.color.text : Theme.color.hairline
            opacity: root.controlsEnabled ? 1.0 : 0.45
            activeFocusOnTab: root.controlsEnabled

            Accessible.role: Accessible.CheckBox
            Accessible.name: root.dayFull[index]
            Accessible.checked: active
            Accessible.onPressAction: if (root.controlsEnabled) root.toggled(dayChip.index)

            Keys.onSpacePressed: event => {
                if (root.controlsEnabled && !event.isAutoRepeat) {
                    event.accepted = true;
                    root.toggled(dayChip.index);
                }
            }
            Keys.onReturnPressed: event => {
                if (root.controlsEnabled && !event.isAutoRepeat) {
                    event.accepted = true;
                    root.toggled(dayChip.index);
                }
            }
            Keys.onEnterPressed: event => {
                if (root.controlsEnabled && !event.isAutoRepeat) {
                    event.accepted = true;
                    root.toggled(dayChip.index);
                }
            }

            Text {
                anchors.centerIn: parent
                text: root.dayShort[dayChip.index]
                textFormat: Text.PlainText
                color: dayChip.active ? Theme.color.textOnAccent : Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            }

            MouseArea {
                id: dayMouse
                anchors.fill: parent
                enabled: root.controlsEnabled
                hoverEnabled: true
                cursorShape: root.controlsEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.toggled(dayChip.index)
            }
        }
    }
}
