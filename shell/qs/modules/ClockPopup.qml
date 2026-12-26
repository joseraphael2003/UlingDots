import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.components

PanelWindow {
    id: root

    property bool shown: false
    property bool morphReady: false
    property string activeTab: "focus"
    readonly property var tokens: Theme.component.clockPopup ?? {}
    readonly property real pad: tokens.pad ?? 12
    readonly property real gap: tokens.gap ?? 12
    readonly property real controlGap: tokens.controlGap ?? 8
    readonly property real controlHeight: tokens.controlHeight ?? 28
    readonly property real primaryButtonHeight: tokens.primaryButtonHeight ?? 32
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property real topOffset: (Theme.layout.island?.topGap ?? 6)
        + (Theme.layout.island?.height ?? 28) + (Theme.layout.popup?.gapBelowIsland ?? 8)
    readonly property int topShadowPad: Math.min(shadowBlur, Math.round(topOffset))
    readonly property int bottomShadowPad: shadowBlur + shadowOffsetY
    readonly property real screenWidth: screen?.width ?? (tokens.width ?? 360) + shadowBlur * 2
    readonly property real panelWidth: Math.min(tokens.width ?? 360, screenWidth - shadowBlur * 2)
    readonly property real panelMaxHeight: Math.max(1, (screen?.height ?? Infinity) - topOffset - bottomShadowPad)
    readonly property real surfaceHeight: Math.min(panelMaxHeight, tokens.surfaceHeight ?? 440)
    readonly property real anchorX: {
        const islands = ShellRegistry.islandsFor(screen?.name ?? "");
        return islands?.centreEnabled ? islands.clockCenterX : screenWidth / 2;
    }

    function formatOffsetHours(hours) {
        if (hours === null || hours === undefined || !isFinite(hours))
            return "";
        if (Math.abs(hours) < 0.001)
            return "0h";
        const sign = hours < 0 ? "\u2212" : "+";
        const abs = Math.abs(hours);
        const text = Math.abs(abs - Math.round(abs)) < 0.001
            ? String(Math.round(abs))
            : String(Number(abs.toFixed(2)));
        return sign + text + "h";
    }

    function open() {
        if (shown)
            return;
        if (!Timers.lastWakeOk)
            Timers.refreshWake();
        if (Timers.active)
            activeTab = "focus";
        shown = true;
        Qt.callLater(() => {
            if (contentLoader.item)
                contentLoader.item.focusTabs();
            else
                keyScope.forceActiveFocus();
        });
    }

    function close() {
        morphReady = false;
        shown = false;
    }
    function toggle() { shown ? close() : open(); }

    Component.onCompleted: ShellRegistry.clockPopup = root
    Component.onDestruction: {
        if (ShellRegistry.clockPopup === root)
            ShellRegistry.clockPopup = null;
    }

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-popup-clock"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors.top: true
    anchors.left: true
    margins.top: Math.round(topOffset) - topShadowPad
    margins.left: Math.round(Math.max(0, Math.min(screenWidth - implicitWidth, anchorX - implicitWidth / 2)))
    implicitWidth: Math.ceil(panelWidth + shadowBlur * 2)
    implicitHeight: Math.ceil(surfaceHeight + topShadowPad + bottomShadowPad)

    Region { id: emptyMask }
    Region { id: panelMask; item: panel }
    mask: shown ? panelMask : emptyMask

    HyprlandFocusGrab {
        active: root.visible && !Capture.active
        windows: [root]
        onCleared: root.close()
    }

    FocusScope {
        id: keyScope
        anchors.fill: parent
        Keys.onEscapePressed: root.close()

        RectangularShadow {
            anchors.fill: panel
            offset: Qt.vector2d(0, root.shadowOffsetY)
            blur: root.shadowBlur
            radius: panel.radius
            color: Theme.popupShadowColor
        }

        Rectangle {
            id: panel
            x: root.shadowBlur
            y: root.topShadowPad
            width: root.panelWidth
            height: contentLoader.item ? Math.min(root.surfaceHeight, Math.ceil(contentLoader.item.contentHeight)) : 1
            radius: Theme.radius.outer ?? 20
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline
            clip: true

            Behavior on height {
                enabled: root.morphReady
                NumberAnimation {
                    duration: Theme.motion.standard ?? 190
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.curve("enter")
                }
            }

            Loader {
                id: contentLoader
                anchors.fill: parent
                active: root.shown
                sourceComponent: clockContent
                onLoaded: {
                    if (root.shown) {
                        Qt.callLater(() => {
                            contentLoader.item?.focusTabs();
                            root.morphReady = true;
                        });
                    }
                }
            }
        }
    }

    Component {
        id: clockContent

        Flickable {
            id: scroll
            property bool editing: false
            onEditingChanged: {
                contentY = 0;
                if (root.morphReady)
                    tabFade.restart();
            }

            NumberAnimation {
                id: tabFade
                target: tabContent
                property: "opacity"
                from: 0.0
                to: 1.0
                duration: Theme.motion.quick ?? 140
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve("enter")
            }

            function focusTabs() {
                tabBar.focusActive();
            }

            function reveal(item) {
                const top = item.mapToItem(contentItem, 0, 0).y;
                if (top < contentY)
                    contentY = top;
                else if (top + item.height + root.pad > contentY + height)
                    contentY = Math.max(top + item.height + root.pad - height, 0);
                returnToBounds();
            }

            function editAlarm(alarm) {
                editing = true;
                editor.edit(alarm);
                Qt.callLater(() => {
                    if (scroll && scroll.editing)
                        scroll.reveal(editor);
                });
            }

            clip: true
            contentHeight: body.implicitHeight + root.pad * 2
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds

            property Item focusedControl: Window.activeFocusItem
            onFocusedControlChanged: {
                const control = focusedControl;
                for (let item = control; item; item = item.parent) {
                    if (item === body) {
                        Qt.callLater(() => {
                            if (scroll && control && control === scroll.focusedControl)
                                scroll.reveal(control);
                        });
                        break;
                    }
                }
            }

            Controls.ScrollBar.vertical: Controls.ScrollBar {
                id: outerBar
                policy: Controls.ScrollBar.AsNeeded
                visible: size < 0.999
                hoverEnabled: true
                width: root.tokens.scrollWidth ?? 4
                padding: 0
                background: null
                contentItem: Rectangle {
                    implicitWidth: root.tokens.scrollWidth ?? 4
                    radius: width / 2
                    color: Theme.color.textSecondary
                    opacity: outerBar.active || outerBar.hovered ? (root.tokens.scrollBarOpacity ?? 0.55) : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.motion.quick ?? 140 } }
                }
            }

            ColumnLayout {
                id: body
                x: root.pad
                y: root.pad
                width: scroll.width - root.pad * 2
                spacing: root.gap

                SegmentedControl {
                    id: tabBar
                    Layout.fillWidth: true
                    activeId: root.activeTab
                    model: [
                        { id: "focus", label: "Focus", dot: Timers.active },
                        { id: "alarms", label: "Alarms" },
                        { id: "world", label: "World" }
                    ]
                    onSelected: id => {
                        if (id === root.activeTab)
                            return;
                        if (id !== "alarms")
                            scroll.editing = false;
                        scroll.contentY = 0;
                        root.activeTab = id;
                        if (root.morphReady)
                            tabFade.restart();
                    }
                }

                TimersError {}

                ColumnLayout {
                    id: tabContent
                    Layout.fillWidth: true
                    spacing: 0

                // Focus tab
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: root.activeTab === "focus"
                    spacing: root.gap

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignHCenter
                        spacing: root.tokens.fieldLabelGap ?? 4

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: Timers.phaseLabel.toUpperCase() + (Timers.paused ? " · PAUSED" : "")
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: Timers.countdown
                            textFormat: Text.PlainText
                            color: Timers.paused ? Theme.color.textSecondary : Theme.color.text
                            font.family: Theme.font.display
                            font.pixelSize: Theme.fontSizes.display.hero ?? 56
                            font.features: ({ "tnum": 1 })
                            renderType: Text.NativeRendering
                        }

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: root.tokens.roundPipGap ?? 6

                            Repeater {
                                model: Timers.roundsPerCycle
                                delegate: LedDot {
                                    required property int index
                                    active: index + 1 <= Timers.round
                                    activeColor: index + 1 < Timers.round ? Theme.color.text : Theme.color.accent
                                }
                            }

                            Text {
                                Layout.leftMargin: root.tokens.fieldLabelGap ?? 4
                                text: `${Timers.round} / ${Timers.roundsPerCycle}`
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                            }
                        }
                    }

                    // Idle controls
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: !Timers.active
                        spacing: root.controlGap

                        HDivider {}

                        Repeater {
                            model: [
                                { label: "Work", forWork: true },
                                { label: "Break", forWork: false }
                            ]
                            delegate: RowLayout {
                                id: stepperRow
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.minimumHeight: root.controlHeight
                                spacing: root.controlGap

                                Text {
                                    Layout.fillWidth: true
                                    text: stepperRow.modelData.label
                                    textFormat: Text.PlainText
                                    color: Theme.color.text
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                }

                                SettingsStepper {
                                    label: stepperRow.modelData.label + " length"
                                    value: stepperRow.modelData.forWork ? Timers.workMinutes : Timers.breakMinutes
                                    minimum: 1
                                    maximum: Timers.maxMinutes
                                    suffix: " min"
                                    enabled: Timers.ready && !Timers.active
                                    onChanged: next => Timers.setLength(stepperRow.modelData.forWork, next)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: root.tokens.fieldLabelGap ?? 4
                            spacing: root.controlGap

                            SettingsAction {
                                Layout.fillWidth: true
                                text: "Start"
                                buttonHeight: root.primaryButtonHeight
                                variant: "primary"
                                border.width: activeFocus ? Theme.hairlineWidth : 0
                                border.color: Theme.color.text
                                enabled: Timers.ready
                                onClicked: Timers.start()
                            }

                            SettingsAction {
                                visible: Timers.phase !== "work" || Timers.round !== 1
                                iconName: "restart_alt"
                                variant: "ghost"
                                buttonHeight: root.primaryButtonHeight
                                Accessible.name: "Reset"
                                enabled: Timers.ready
                                onClicked: Timers.reset()
                            }
                        }
                    }

                    // Running controls
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: Timers.running
                        spacing: root.controlGap

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: root.tokens.progressGap ?? 4

                            Item {
                                id: progressWrap
                                readonly property real barPitch: Theme.dots.specs?.bar?.pitch ?? 4
                                readonly property real barDot: Theme.dots.specs?.bar?.size ?? 2
                                Layout.fillWidth: true
                                implicitHeight: barDot

                                DotGrid {
                                    anchors.centerIn: parent
                                    pitch: progressWrap.barPitch
                                    dotSize: progressWrap.barDot
                                    rows: 1
                                    cols: Math.max(1, Math.floor((progressWrap.width - progressWrap.barDot) / progressWrap.barPitch) + 1)
                                    revision: Timers.remainingSeconds
                                    lit: (x, y) => {
                                        const filled = Math.round(Timers.progress * cols);
                                        return x < filled ? (x === filled - 1 ? 2 : 1) : 0;
                                    }
                                }
                            }

                            Text {
                                Layout.alignment: Qt.AlignRight
                                visible: Timers.endsAtLabel.length > 0
                                text: `ENDS ${Timers.endsAtLabel}`
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                font.features: ({ "tnum": 1 })
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: root.controlGap

                            SettingsAction {
                                Layout.fillWidth: true
                                text: "Pause"
                                buttonHeight: root.primaryButtonHeight
                                variant: "primary"
                                border.width: activeFocus ? Theme.hairlineWidth : 0
                                border.color: Theme.color.text
                                enabled: Timers.ready
                                onClicked: Timers.pause()
                            }

                            SettingsAction {
                                iconName: "skip_next"
                                variant: "ghost"
                                buttonHeight: root.primaryButtonHeight
                                Accessible.name: "Skip phase"
                                enabled: Timers.ready
                                onClicked: Timers.skip()
                            }

                            SettingsAction {
                                iconName: "restart_alt"
                                variant: "ghost"
                                buttonHeight: root.primaryButtonHeight
                                Accessible.name: "Reset"
                                enabled: Timers.ready
                                onClicked: Timers.reset()
                            }
                        }
                    }

                    // Paused controls
                    RowLayout {
                        Layout.fillWidth: true
                        visible: Timers.paused
                        spacing: root.controlGap

                        SettingsAction {
                            Layout.fillWidth: true
                            text: "Resume"
                            buttonHeight: root.primaryButtonHeight
                            variant: "primary"
                            border.width: activeFocus ? Theme.hairlineWidth : 0
                            border.color: Theme.color.text
                            enabled: Timers.ready
                            onClicked: Timers.start()
                        }

                        SettingsAction {
                            text: "Reset"
                            variant: "ghost"
                            buttonHeight: root.primaryButtonHeight
                            enabled: Timers.ready
                            onClicked: Timers.reset()
                        }
                    }
                }

                // Alarms tab
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: root.activeTab === "alarms"
                    spacing: root.controlGap

                    ClockAlarmEditor {
                        id: editor
                        Layout.fillWidth: true
                        visible: scroll.editing
                        onFinished: {
                            scroll.editing = false;
                            if (Timers.alarms.length > 0)
                                addAlarm.forceActiveFocus();
                            else
                                emptyAddAlarm.forceActiveFocus();
                        }
                    }

                    // Empty state
                    Item {
                        Layout.fillWidth: true
                        visible: !scroll.editing && Timers.alarms.length === 0
                        implicitHeight: alarmsEmptyCol.implicitHeight + 2 * (root.tokens.emptyPadY ?? 20)

                        ColumnLayout {
                            id: alarmsEmptyCol
                            anchors.centerIn: parent
                            spacing: root.controlGap

                            Icon {
                                Layout.alignment: Qt.AlignHCenter
                                name: "alarm"
                                size: root.tokens.emptyIconSize ?? 32
                                color: Theme.color.textMuted
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "No alarms"
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            }

                            SettingsAction {
                                id: emptyAddAlarm
                                Layout.alignment: Qt.AlignHCenter
                                text: "Add alarm"
                                iconName: "add"
                                buttonHeight: root.controlHeight
                                enabled: Timers.ready
                                onClicked: scroll.editAlarm(null)
                            }
                        }
                    }

                    // List
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: !scroll.editing && Timers.alarms.length > 0
                        spacing: 0

                        Repeater {
                            model: ScriptModel {
                                values: Timers.alarms
                                objectProp: "id"
                            }
                            delegate: ColumnLayout {
                                id: alarmDelegate
                                required property var modelData
                                required property int index
                                readonly property var alarm: modelData
                                readonly property string nextIn: Timers.nextInLabel(alarm, ShellRegistry.now)
                                Layout.fillWidth: true
                                spacing: 0

                                HDivider { visible: alarmDelegate.index > 0 }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: root.controlGap

                                    Controls.AbstractButton {
                                        id: editButton
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: root.tokens.alarmRowHeight ?? 48
                                        hoverEnabled: true
                                        activeFocusOnTab: true
                                        Accessible.name: "Edit alarm " + alarmDelegate.alarm.time + (alarmDelegate.alarm.label ? ", " + alarmDelegate.alarm.label : "")
                                        Accessible.description: alarmDelegate.alarm.days.length
                                            ? alarmDelegate.alarm.days.map(day => Timers.dayNames[day - 1]).join(", ") : "Once"
                                        onClicked: scroll.editAlarm(alarmDelegate.alarm)
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        background: Rectangle {
                                            radius: Theme.radius.control ?? 8
                                            color: editButton.hovered || editButton.down ? Theme.color.hover : "transparent"
                                            border.width: editButton.visualFocus ? Theme.hairlineWidth : 0
                                            border.color: Theme.color.text
                                        }

                                        contentItem: RowLayout {
                                            spacing: root.controlGap

                                            Text {
                                                text: alarmDelegate.alarm.time
                                                textFormat: Text.PlainText
                                                color: alarmDelegate.alarm.enabled ? Theme.color.text : Theme.color.textMuted
                                                font.family: Theme.font.display
                                                font.pixelSize: root.tokens.alarmTimeSize ?? 22
                                                font.bold: true
                                                font.features: ({ "tnum": 1 })
                                                renderType: Text.NativeRendering
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: root.tokens.rowTextGap ?? 2

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: root.tokens.fieldLabelGap ?? 4

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: alarmDelegate.alarm.label || "Alarm"
                                                        textFormat: Text.PlainText
                                                        elide: Text.ElideRight
                                                        color: alarmDelegate.alarm.enabled ? Theme.color.text : Theme.color.textSecondary
                                                        font.family: Theme.font.ui
                                                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                                    }

                                                    Icon {
                                                        visible: alarmDelegate.alarm.wake === true
                                                        name: "bedtime"
                                                        size: root.tokens.wakeIconSize ?? 12
                                                        color: alarmDelegate.alarm.enabled ? Theme.color.textSecondary : Theme.color.textMuted
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: root.tokens.fieldLabelGap ?? 4

                                                    Repeater {
                                                        model: alarmDelegate.alarm.days.length > 0 ? Timers.dayLetters : []
                                                        delegate: Text {
                                                            required property int index
                                                            required property string modelData
                                                            text: modelData
                                                            textFormat: Text.PlainText
                                                            color: alarmDelegate.alarm.days.includes(index + 1) ? Theme.color.text : Theme.color.textMuted
                                                            font.family: Theme.font.mono
                                                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                                            Accessible.ignored: true
                                                        }
                                                    }

                                                    Text {
                                                        visible: alarmDelegate.alarm.days.length === 0
                                                        text: "Once"
                                                        textFormat: Text.PlainText
                                                        color: Theme.color.textMuted
                                                        font.family: Theme.font.mono
                                                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                                    }

                                                    Item { Layout.fillWidth: true }

                                                    Text {
                                                        visible: alarmDelegate.alarm.enabled && alarmDelegate.nextIn.length > 0
                                                        text: alarmDelegate.nextIn
                                                        textFormat: Text.PlainText
                                                        color: Theme.color.textMuted
                                                        font.family: Theme.font.mono
                                                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                                        font.features: ({ "tnum": 1 })
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    SettingsSwitch {
                                        label: "Enable alarm " + alarmDelegate.alarm.time
                                        checked: alarmDelegate.alarm.enabled
                                        onToggled: next => Timers.setAlarmEnabled(alarmDelegate.alarm.id, next)
                                    }
                                }
                            }
                        }
                    }

                    SettingsAction {
                        id: addAlarm
                        Layout.fillWidth: true
                        visible: !scroll.editing && Timers.alarms.length > 0
                        enabled: Timers.ready
                        buttonHeight: root.controlHeight
                        text: "Add alarm"
                        iconName: "add"
                        onClicked: scroll.editAlarm(null)
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: !scroll.editing && Timers.wakeHelperChecked
                            && ((Timers.wakeHelperPresent && !Timers.lastWakeOk)
                                || (!Timers.wakeHelperPresent && Timers.alarms.some(a => a.enabled && a.wake)))
                        spacing: root.controlGap

                        SettingsWarning {
                            message: Timers.wakeHelperPresent
                                ? "Wake from sleep couldn't be set"
                                : "Wake from sleep needs the uling-dots-wake system helper"
                        }

                        SettingsAction {
                            Layout.alignment: Qt.AlignRight
                            visible: Timers.wakeHelperPresent && !Timers.lastWakeOk
                            text: "Retry"
                            variant: "ghost"
                            buttonHeight: root.controlHeight
                            onClicked: Timers.refreshWake()
                        }
                    }
                }

                // World tab (read-only)
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: root.activeTab === "world"
                    spacing: root.controlGap

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.tokens.worldAnchorHeight ?? 28
                        spacing: root.controlGap

                        Text {
                            Layout.fillWidth: true
                            text: "LOCAL · " + WorldClock.utcOffsetLabel
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            font.features: ({ "tnum": 1 })
                        }

                        Text {
                            text: WorldClock.localTime
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.body ?? 12
                            font.features: ({ "tnum": 1 })
                        }
                    }

                    HDivider {}

                    Item {
                        Layout.fillWidth: true
                        visible: WorldClock.rows.length === 0
                        implicitHeight: worldEmptyCol.implicitHeight + 2 * (root.tokens.emptyPadY ?? 20)

                        ColumnLayout {
                            id: worldEmptyCol
                            anchors.centerIn: parent
                            spacing: root.controlGap

                            Icon {
                                Layout.alignment: Qt.AlignHCenter
                                name: "public"
                                size: root.tokens.emptyIconSize ?? 32
                                color: Theme.color.textMuted
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "No world clocks"
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            }
                        }
                    }

                    Flickable {
                        id: worldScroll
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(WorldClock.rows.length, root.tokens.worldMaxVisible ?? 5) * (root.tokens.worldRowHeight ?? 44)
                        visible: WorldClock.rows.length > 0
                        contentWidth: width
                        contentHeight: worldList.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true

                        Controls.ScrollBar.vertical: Controls.ScrollBar {
                            id: worldBar
                            policy: Controls.ScrollBar.AsNeeded
                            visible: size < 0.999
                            hoverEnabled: true
                            width: root.tokens.scrollWidth ?? 4
                            padding: 0
                            background: null
                            contentItem: Rectangle {
                                implicitWidth: root.tokens.scrollWidth ?? 4
                                radius: width / 2
                                color: Theme.color.textSecondary
                                opacity: worldBar.active || worldBar.hovered ? (root.tokens.scrollBarOpacity ?? 0.55) : 0
                                Behavior on opacity { NumberAnimation { duration: Theme.motion.quick ?? 140 } }
                            }
                        }

                        ColumnLayout {
                            id: worldList
                            width: worldScroll.width - (worldBar.visible ? worldBar.width + (root.tokens.fieldLabelGap ?? 4) : 0)
                            spacing: 0

                            Repeater {
                                model: WorldClock.rows
                                delegate: ColumnLayout {
                                    id: worldRow
                                    required property var modelData
                                    required property int index
                                    readonly property string dayWord: {
                                        if (modelData.offsetHours === null || modelData.offsetHours === undefined)
                                            return "";
                                        const shift = modelData.dayShift ?? 0;
                                        if (shift === 0)
                                            return "TODAY";
                                        if (shift === -1)
                                            return "YESTERDAY";
                                        if (shift === 1)
                                            return "TOMORROW";
                                        return (shift < 0 ? "\u2212" : "+") + Math.abs(shift) + " DAYS";
                                    }
                                    readonly property string offsetText: root.formatOffsetHours(modelData.offsetHours)
                                    Layout.fillWidth: true
                                    spacing: 0

                                    HDivider { visible: worldRow.index > 0 }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: (root.tokens.worldRowHeight ?? 44) - (worldRow.index > 0 ? Theme.hairlineWidth : 0)
                                        spacing: root.controlGap

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: root.tokens.rowTextGap ?? 2

                                            Text {
                                                Layout.fillWidth: true
                                                text: worldRow.modelData.label
                                                textFormat: Text.PlainText
                                                elide: Text.ElideRight
                                                color: Theme.color.text
                                                font.family: Theme.font.ui
                                                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                            }

                                            RowLayout {
                                                spacing: root.tokens.fieldLabelGap ?? 4

                                                Text {
                                                    visible: worldRow.dayWord.length > 0
                                                    text: worldRow.dayWord
                                                    textFormat: Text.PlainText
                                                    color: worldRow.modelData.dayShift !== 0 ? Theme.color.textSecondary : Theme.color.textMuted
                                                    font.family: Theme.font.mono
                                                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                                    font.features: ({ "tnum": 1 })
                                                }

                                                Text {
                                                    visible: worldRow.offsetText.length > 0
                                                    text: "· " + worldRow.offsetText
                                                    textFormat: Text.PlainText
                                                    color: Theme.color.textMuted
                                                    font.family: Theme.font.mono
                                                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                                    font.features: ({ "tnum": 1 })
                                                }
                                            }
                                        }

                                        Text {
                                            text: worldRow.modelData.time
                                            textFormat: Text.PlainText
                                            color: Theme.color.text
                                            font.family: Theme.font.display
                                            font.pixelSize: root.tokens.alarmTimeSize ?? 22
                                            font.bold: true
                                            font.features: ({ "tnum": 1 })
                                            renderType: Text.NativeRendering
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SettingsAction {
                        Layout.fillWidth: true
                        text: "Manage in Settings"
                        iconName: "tune"
                        buttonHeight: root.controlHeight
                        onClicked: {
                            root.close();
                            ShellRegistry.settingsWindow?.openPage("datetime");
                        }
                    }
                }
                }
            }
        }
    }
}
