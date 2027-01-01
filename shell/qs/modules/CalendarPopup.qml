import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.components

// Monday-first month calendar and read-only day agenda, centered below the top island.
PanelWindow {
    id: root

    property bool shown: false
    property bool morphReady: false
    property int monthDir: 0
    signal monthChanged()
    signal dayChanged()
    property int viewYear: new Date().getFullYear()
    property int viewMonth: new Date().getMonth() // 0..11

    readonly property date todayDate: ShellRegistry.now
    readonly property int todayYear: todayDate.getFullYear()
    readonly property int todayMonth: todayDate.getMonth()
    readonly property int todayDay: todayDate.getDate()
    property date selectedDate: todayDate

    readonly property real panelWidth: Theme.component.calendar?.width ?? 360
    readonly property real panelPad: Theme.component.calendar?.pad ?? 12
    readonly property real panelGap: Theme.component.calendar?.gap ?? 12
    readonly property real headerPadX: Theme.component.calendar?.headerPadX ?? 2
    readonly property real headerGap: Theme.component.calendar?.headerGap ?? 8
    readonly property real navBtnSize: Theme.component.calendar?.navBtnSize ?? 24
    readonly property real navGap: Theme.component.calendar?.navGap ?? 4
    readonly property real weekPillHeight: Theme.component.calendar?.weekPillHeight ?? 18
    readonly property real weekPillPadX: Theme.component.calendar?.weekPillPadX ?? 6
    readonly property real weekPillTextOffsetY: Theme.component.calendar?.weekPillTextOffsetY ?? -1
    readonly property real weekColWidth: Theme.component.calendar?.weekColWidth ?? 24
    readonly property real dowHeight: Theme.component.calendar?.dowHeight ?? 20
    readonly property real dayHeight: Math.round((Theme.component.calendar?.dayHeight ?? 32) * Math.max(1, Theme.textScale))
    readonly property real dayNumberOffsetY: Theme.textScale > 1.05 ? -3 : (Theme.component.calendar?.dayNumberOffsetY ?? -2)
    readonly property real gridGap: Theme.component.calendar?.gridGap ?? 4
    readonly property real eventDotSize: Theme.component.calendar?.eventDotSize ?? 3
    readonly property real eventDotGap: Theme.component.calendar?.eventDotGap ?? 2
    readonly property real eventDotInset: Theme.component.calendar?.eventDotInset ?? 3
    readonly property real rangeLineHeight: Theme.component.calendar?.rangeLineHeight ?? 2
    readonly property real rangeLineGap: Theme.component.calendar?.rangeLineGap ?? 1
    readonly property real rangeLineEndInset: Theme.component.calendar?.rangeLineEndInset ?? 3
    readonly property real rangeBandGap: Theme.component.calendar?.rangeBandGap ?? 2
    readonly property real rangeBandHeight: (rangeLineHeight + rangeLineGap) * 2
    readonly property real agendaGap: Theme.component.calendar?.agendaGap ?? 8
    readonly property real agendaRowHeight: Theme.component.calendar?.agendaRowHeight ?? 28
    readonly property real agendaStripeWidth: Theme.component.calendar?.agendaStripeWidth ?? 2
    readonly property real agendaStripeInset: Theme.component.calendar?.agendaStripeInset ?? 4
    readonly property int agendaMaxRows: Theme.component.calendar?.agendaMaxRows ?? 4
    readonly property real agendaTimeWidth: Math.round((Theme.component.calendar?.agendaTimeWidth ?? 76) * Math.max(1, Theme.textScale))
    readonly property real agendaTagMaxWidth: Theme.component.calendar?.agendaTagMaxWidth ?? 104
    readonly property real agendaScrollWidth: Theme.component.calendar?.agendaScrollWidth ?? 2
    readonly property real agendaScrollMinHeight: Theme.component.calendar?.agendaScrollMinHeight ?? 12
    readonly property int refreshStaleMs: Theme.component.calendar?.refreshStaleMs ?? 900000

    readonly property real topOffset: (Theme.layout.island?.topGap ?? 6)
        + (Theme.layout.island?.height ?? 28)
        + (Theme.layout.popup?.gapBelowIsland ?? 8)
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property int topShadowPad: Math.min(shadowBlur, Math.round(topOffset))
    readonly property int bottomShadowPad: shadowBlur + shadowOffsetY
    // The window keeps one height; only the panel inside it eases. Taller content scrolls.
    readonly property real panelMaxHeight: Math.max(1, (screen?.height ?? Infinity) - topOffset - bottomShadowPad)
    readonly property real surfaceHeight: Math.min(panelMaxHeight,
        (Theme.component.calendar?.surfaceHeight ?? 504) * Theme.textScale)

    function isoWeekNumber(dateObj) {
        const d = new Date(Date.UTC(dateObj.getFullYear(), dateObj.getMonth(), dateObj.getDate()));
        const dayNum = d.getUTCDay() || 7;
        d.setUTCDate(d.getUTCDate() + 4 - dayNum);
        const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
        return Math.ceil((((d - yearStart) / 86400000) + 1) / 7);
    }

    readonly property int todayIsoWeek: isoWeekNumber(todayDate)
    readonly property string monthTitle: Qt.formatDate(new Date(viewYear, viewMonth, 1), "MMMM yyyy")
    readonly property var monthWeeks: {
        const firstOfMonth = new Date(viewYear, viewMonth, 1);
        const firstDow = (firstOfMonth.getDay() + 6) % 7; // Mon=0 .. Sun=6
        const daysInMonth = new Date(viewYear, viewMonth + 1, 0).getDate();
        const totalCells = Math.ceil((firstDow + daysInMonth) / 7) * 7;
        const rowCount = totalCells / 7;
        const startDate = new Date(viewYear, viewMonth, 1 - firstDow);

        const rows = [];
        for (let r = 0; r < rowCount; r++) {
            const rowFirst = new Date(startDate.getFullYear(), startDate.getMonth(), startDate.getDate() + r * 7);
            const wk = isoWeekNumber(rowFirst);
            let rowHasToday = false;
            const days = [];
            for (let c = 0; c < 7; c++) {
                const d = new Date(rowFirst.getFullYear(), rowFirst.getMonth(), rowFirst.getDate() + c);
                const inMonth = d.getFullYear() === viewYear && d.getMonth() === viewMonth;
                const isToday = d.getFullYear() === todayYear && d.getMonth() === todayMonth && d.getDate() === todayDay;
                if (isToday)
                    rowHasToday = true;
                days.push({
                    date: d,
                    inMonth,
                    isToday
                });
            }
            rows.push({
                week: wk,
                isCurrentWeek: rowHasToday,
                days
            });
        }
        return rows;
    }

    function goToday() {
        const now = new Date();
        _show(new Date(now.getFullYear(), now.getMonth(), now.getDate()));
    }

    function stepMonth(delta) {
        const d = new Date(viewYear, viewMonth + delta, 1);
        _show(d.getFullYear() === todayYear && d.getMonth() === todayMonth
            ? new Date(todayYear, todayMonth, todayDay)
            : d);
    }

    function _show(date) {
        monthDir = Math.sign((date.getFullYear() - viewYear) * 12 + date.getMonth() - viewMonth);
        viewYear = date.getFullYear();
        viewMonth = date.getMonth();
        selectedDate = date;
        if (monthDir !== 0)
            monthChanged();
    }

    function open() {
        goToday();
        const updatedAt = Date.parse(CalendarEvents.updated);
        if (isNaN(updatedAt) || Date.now() - updatedAt > refreshStaleMs)
            CalendarEvents.refresh();
        shown = true;
    }

    onSelectedDateChanged: dayChanged()

    function close() {
        morphReady = false;
        shown = false;
    }

    function toggle() {
        if (shown)
            close();
        else
            open();
    }

    onShownChanged: {
        if (shown)
            Qt.callLater(() => keyScope.forceActiveFocus());
    }

    Component.onCompleted: ShellRegistry.calendarPopup = root
    Component.onDestruction: {
        if (ShellRegistry.calendarPopup === root)
            ShellRegistry.calendarPopup = null;
    }

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-popup-calendar"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors.top: true
    margins.top: Math.round(topOffset) - topShadowPad
    implicitWidth: Math.ceil(panelWidth + shadowBlur * 2)
    implicitHeight: Math.ceil(surfaceHeight + topShadowPad + bottomShadowPad)

    Region { id: emptyMask }
    Region { id: panelMask; item: panel }
    mask: root.visible ? panelMask : emptyMask

    HyprlandFocusGrab {
        id: focusGrab
        active: root.visible && !Capture.active
        windows: [root]
        onCleared: {
            if (root.shown)
                root.close();
        }
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.visible
        Keys.onPressed: ev => {
            if (ev.key === Qt.Key_Escape) {
                ev.accepted = true;
                root.close();
            } else if (ev.key === Qt.Key_Left) {
                ev.accepted = true;
                root.stepMonth(-1);
            } else if (ev.key === Qt.Key_Right) {
                ev.accepted = true;
                root.stepMonth(1);
            } else if (ev.key === Qt.Key_Home) {
                ev.accepted = true;
                root.goToday();
            }
        }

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
            color: Theme.color.panel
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
                sourceComponent: calContent
                onLoaded: Qt.callLater(() => { root.morphReady = root.shown; })
            }
        }
    }

    Component {
        id: calContent

        Flickable {
            id: content
            contentHeight: mainCol.implicitHeight + root.panelPad * 2
            interactive: contentHeight > root.surfaceHeight
            boundsBehavior: Flickable.StopAtBounds
            readonly property var selectedEvents: {
                CalendarEvents._byDay;
                const date = root.selectedDate;
                return CalendarEvents.eventsOn(date.getFullYear(), date.getMonth(), date.getDate());
            }

            Connections {
                target: root
                enabled: root.morphReady
                function onMonthChanged() { monthAnim.restart(); }
                function onDayChanged() { agendaAnim.restart(); }
            }

            ParallelAnimation {
                id: monthAnim
                NumberAnimation {
                    target: monthShift
                    property: "x"
                    from: root.monthDir * (Theme.component.calendar?.monthShift ?? 14)
                    to: 0
                    duration: Theme.motion.quick ?? 140
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.curve("enter")
                }
                NumberAnimation {
                    targets: [monthTitle, monthGrid]
                    property: "opacity"
                    from: Theme.component.calendar?.refreshOpacity ?? 0.35
                    to: 1
                    duration: Theme.motion.quick ?? 140
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.curve("enter")
                }
            }

            NumberAnimation {
                id: agendaAnim
                target: agenda
                property: "opacity"
                from: Theme.component.calendar?.refreshOpacity ?? 0.35
                to: 1
                duration: Theme.motion.quick ?? 140
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve("enter")
            }

            ColumnLayout {
                id: mainCol
                x: root.panelPad
                y: root.panelPad
                width: root.panelWidth - root.panelPad * 2
                spacing: root.panelGap

                // Header: Month YYYY (click to return to today) + W## pill | < Today >
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: root.headerPadX
                    Layout.rightMargin: root.headerPadX
                    spacing: root.headerGap

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: root.headerGap

                        Text {
                            id: monthTitle
                            Layout.alignment: Qt.AlignVCenter
                            text: root.monthTitle
                            textFormat: Text.PlainText
                            color: titleMouse.containsMouse ? Theme.color.text : Theme.color.text
                            font.family: Theme.font.hero
                            font.pixelSize: Theme.fontSizes.heading
                            verticalAlignment: Text.AlignVCenter
                            lineHeight: 1.0
                            renderType: Text.NativeRendering

                            MouseArea {
                                id: titleMouse
                                anchors.fill: parent
                                anchors.margins: -(Theme.layout.island?.hitOverhang ?? 4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.goToday()
                            }
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            implicitHeight: root.weekPillHeight
                            implicitWidth: wkPillText.implicitWidth + root.weekPillPadX * 2
                            radius: Theme.radius.pill ?? 999
                            color: Theme.color.tile
                            border.width: Theme.hairlineWidth
                            border.color: Theme.color.hairline

                            Text {
                                id: wkPillText
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: root.weekPillTextOffsetY
                                text: `W${root.todayIsoWeek}`
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                verticalAlignment: Text.AlignVCenter
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: root.navGap

                        Repeater {
                            model: [
                                { icon: "chevron_left", delta: -1 },
                                { icon: "today", delta: 0 },
                                { icon: "chevron_right", delta: 1 }
                            ]

                            Loader {
                                required property var modelData
                                sourceComponent: modelData.delta === 0 ? todayBtnComp : navBtnComp

                                Component {
                                    id: navBtnComp

                                    Rectangle {
                                        readonly property bool hovered: navMouse.containsMouse
                                        width: root.navBtnSize
                                        height: root.navBtnSize
                                        radius: Theme.radius.control ?? 8
                                        color: hovered ? Theme.color.hover : Theme.color.tile
                                        border.width: Theme.hairlineWidth
                                        border.color: Theme.color.hairline

                                        Behavior on color {
                                            ColorAnimation { duration: Theme.motion.instant ?? 80 }
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            name: modelData.icon
                                            size: Theme.iconSizes.menu ?? 16
                                            color: parent.hovered ? Theme.color.text : Theme.color.textSecondary
                                        }

                                        MouseArea {
                                            id: navMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.stepMonth(modelData.delta)
                                        }
                                    }
                                }

                                Component {
                                    id: todayBtnComp

                                    PillButton {
                                        text: "Today"
                                        pill: true
                                        onClicked: root.goToday()
                                    }
                                }
                            }
                        }
                    }
                }

                HDivider {}

                // Month Grid (WK + MO..SU, Monday-first)
                ColumnLayout {
                    id: monthGrid
                    Layout.fillWidth: true
                    spacing: root.gridGap
                    transform: Translate { id: monthShift }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.gridGap

                        Repeater {
                            model: ["WK", "MO", "TU", "WE", "TH", "FR", "SA", "SU"]

                            Text {
                                required property string modelData
                                required property int index
                                Layout.preferredWidth: index === 0 ? root.weekColWidth : 0
                                Layout.fillWidth: index > 0
                                Layout.preferredHeight: root.dowHeight
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: modelData
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }
                    }

                    Repeater {
                        model: root.monthWeeks

                        RowLayout {
                            id: wkRow
                            required property var modelData

                            readonly property var rangeMarkers: {
                                CalendarEvents._byDay;
                                const days = modelData.days;
                                const byDay = [];
                                let continuing = {};
                                for (let dayIndex = 0; dayIndex < days.length; dayIndex++) {
                                    const date = days[dayIndex].date;
                                    const ranges = CalendarEvents.rangesOn(date.getFullYear(), date.getMonth(), date.getDate());
                                    if (ranges.length === 0) {
                                        byDay.push(ranges);
                                        continuing = {};
                                        continue;
                                    }
                                    const occupied = [false, false];
                                    const markers = [];

                                    // Reserve continuing lanes before placing newly visible ranges.
                                    for (const range of ranges) {
                                        const previous = range.rangeStart ? null : continuing[range.category]?.pop();
                                        const marker = {
                                            category: range.category,
                                            lane: previous ? previous.lane : -1,
                                            joinsLeft: !!previous,
                                            joinsRight: false,
                                            roundLeft: !previous && (range.rangeStart || dayIndex > 0),
                                            roundRight: range.rangeEnd || dayIndex < days.length - 1,
                                            ends: range.rangeEnd
                                        };
                                        if (previous) {
                                            occupied[marker.lane] = true;
                                            previous.joinsRight = true;
                                            previous.roundRight = false;
                                        }
                                        markers.push(marker);
                                    }

                                    const visibleMarkers = [];
                                    for (const marker of markers) {
                                        if (marker.lane < 0) {
                                            const lane = occupied.indexOf(false);
                                            if (lane < 0)
                                                continue;
                                            occupied[lane] = true;
                                            marker.lane = lane;
                                        }
                                        visibleMarkers.push(marker);
                                    }
                                    byDay.push(visibleMarkers);

                                    // Same-category ranges retain service order across days.
                                    continuing = {};
                                    for (let i = visibleMarkers.length - 1; i >= 0; i--) {
                                        const marker = visibleMarkers[i];
                                        if (!marker.ends) {
                                            const queue = continuing[marker.category] ?? (continuing[marker.category] = []);
                                            queue.push(marker);
                                        }
                                    }
                                }
                                return byDay;
                            }

                            Layout.fillWidth: true
                            spacing: root.gridGap

                            Text {
                                Layout.preferredWidth: root.weekColWidth
                                Layout.preferredHeight: root.dayHeight - root.rangeBandHeight - root.rangeBandGap
                                Layout.alignment: Qt.AlignTop
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                topPadding: 0
                                text: String(wkRow.modelData.week)
                                textFormat: Text.PlainText
                                color: wkRow.modelData.isCurrentWeek ? Theme.color.textSecondary : Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }

                            Repeater {
                                model: wkRow.modelData.days

                                Item {
                                    id: dayCell
                                    required property var modelData
                                    required property int index
                                    readonly property date date: modelData.date
                                    readonly property bool selected: date.getTime() === root.selectedDate.getTime()
                                    readonly property var categories: {
                                        CalendarEvents._byDay;
                                        return CalendarEvents.categoriesOn(date.getFullYear(), date.getMonth(), date.getDate());
                                    }

                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 0
                                    Layout.preferredHeight: root.dayHeight

                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.Button
                                    Accessible.name: Qt.formatDate(date, "dddd, MMMM d, yyyy")
                                    Accessible.description: categories.length > 0 || wkRow.rangeMarkers[index].length > 0 ? "Has events" : ""
                                    Accessible.selected: selected
                                    Accessible.onPressAction: root.selectedDate = date
                                    Keys.onReturnPressed: root.selectedDate = date
                                    Keys.onEnterPressed: root.selectedDate = date
                                    Keys.onSpacePressed: root.selectedDate = date

                                    Rectangle {
                                        anchors {
                                            top: parent.top
                                            left: parent.left
                                            right: parent.right
                                            bottom: rangeBand.top
                                            bottomMargin: root.rangeBandGap
                                        }
                                        radius: Theme.radius.control ?? 8
                                        color: dayCell.modelData.isToday ? Theme.color.accent
                                            : (dayMouse.containsMouse || dayMouse.pressed ? Theme.color.hover : "transparent")
                                        border.width: dayCell.selected || dayCell.activeFocus ? Theme.hairlineWidth : 0
                                        border.color: dayCell.modelData.isToday ? Theme.color.textOnAccent
                                            : (dayCell.activeFocus ? Theme.color.text : Theme.color.textSecondary)

                                        Text {
                                            anchors.centerIn: parent
                                            anchors.verticalCenterOffset: root.dayNumberOffsetY
                                            text: String(dayCell.date.getDate())
                                            textFormat: Text.PlainText
                                            color: dayCell.modelData.isToday
                                                ? Theme.color.textOnAccent
                                                : (dayCell.modelData.inMonth ? Theme.color.text : Theme.color.textSecondary)
                                            font.family: Theme.font.mono
                                            font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                            font.features: ({ "tnum": 1 })
                                            lineHeight: 1.0
                                            renderType: Text.NativeRendering
                                            Accessible.ignored: true
                                        }

                                        Row {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.bottom: parent.bottom
                                            anchors.bottomMargin: root.eventDotInset
                                            spacing: root.eventDotGap

                                            Repeater {
                                                model: Math.min(3, dayCell.categories.length)

                                                Rectangle {
                                                    required property int index
                                                    width: root.eventDotSize
                                                    height: width
                                                    radius: width / 2
                                                    color: dayCell.modelData.isToday
                                                        ? Theme.color.textOnAccent
                                                        : (Theme.color.calendar[dayCell.categories[index]] ?? "transparent")
                                                }
                                            }
                                        }
                                    }

                                    Item {
                                        id: rangeBand
                                        anchors {
                                            left: parent.left
                                            right: parent.right
                                            bottom: parent.bottom
                                        }
                                        height: root.rangeBandHeight

                                        Repeater {
                                            model: wkRow.rangeMarkers[dayCell.index]

                                            Rectangle {
                                                required property var modelData
                                                readonly property real rightInset: modelData.joinsRight ? -root.gridGap / 2
                                                    : (modelData.roundRight ? root.rangeLineEndInset : 0)

                                                x: modelData.joinsLeft ? -root.gridGap / 2
                                                    : (modelData.roundLeft ? root.rangeLineEndInset : 0)
                                                y: modelData.lane * (root.rangeLineHeight + root.rangeLineGap)
                                                width: rangeBand.width - x - rightInset
                                                height: root.rangeLineHeight
                                                topLeftRadius: modelData.roundLeft ? height / 2 : 0
                                                bottomLeftRadius: topLeftRadius
                                                topRightRadius: modelData.roundRight ? height / 2 : 0
                                                bottomRightRadius: topRightRadius
                                                color: Theme.color.calendar[modelData.category] ?? "transparent"
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: dayMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            keyScope.forceActiveFocus(Qt.MouseFocusReason);
                                            root.selectedDate = dayCell.date;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                HDivider {}

                ColumnLayout {
                    id: agenda
                    Layout.fillWidth: true
                    spacing: root.gridGap

                    AgendaLabel {
                        id: agendaHeading
                        Layout.fillWidth: true
                        text: Qt.formatDate(root.selectedDate, "ddd, MMM d").toUpperCase()
                        color: agendaList.activeFocus ? Theme.color.text : Theme.color.textSecondary
                        font.underline: agendaList.activeFocus
                        font.letterSpacing: font.pixelSize * (Theme.tracking.label ?? 0.08)
                    }

                    AgendaLabel {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.agendaRowHeight
                        visible: content.selectedEvents.length === 0
                        text: "NO EVENTS"
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(content.selectedEvents.length, root.agendaMaxRows) * root.agendaRowHeight
                        visible: content.selectedEvents.length > 0

                        ListView {
                            id: agendaList
                            readonly property bool overflowing: count > root.agendaMaxRows

                            anchors.fill: parent
                            clip: true
                            model: content.selectedEvents
                            interactive: overflowing
                            boundsBehavior: Flickable.StopAtBounds
                            activeFocusOnTab: overflowing
                            Accessible.name: agendaHeading.text
                            onModelChanged: positionViewAtBeginning()

                            Keys.onPressed: ev => {
                                let offset;
                                switch (ev.key) {
                                case Qt.Key_Up: offset = -root.agendaRowHeight; break;
                                case Qt.Key_Down: offset = root.agendaRowHeight; break;
                                case Qt.Key_PageUp: offset = -height; break;
                                case Qt.Key_PageDown: offset = height; break;
                                default: return;
                                }
                                contentY = Math.max(originY, Math.min(contentY + offset, originY + contentHeight - height));
                                ev.accepted = true;
                            }

                            delegate: RowLayout {
                                id: eventRow
                                required property var modelData

                                width: ListView.view.width - (ListView.view.overflowing ? root.agendaGap + root.agendaScrollWidth : 0)
                                height: root.agendaRowHeight
                                spacing: root.agendaGap

                                Rectangle {
                                    Layout.preferredWidth: root.agendaStripeWidth
                                    Layout.preferredHeight: eventRow.height - root.agendaStripeInset * 2
                                    Layout.alignment: Qt.AlignVCenter
                                    color: Theme.color.calendar[eventRow.modelData.category] ?? "transparent"
                                }

                                Item {
                                    id: timeSlot
                                    Layout.preferredWidth: root.agendaTimeWidth
                                    Layout.fillHeight: true

                                    AgendaLabel {
                                        width: timeSlot.width
                                        height: eventRow.modelData.isRange ? timeSlot.height / 2 : timeSlot.height
                                        text: eventRow.modelData.isRange
                                            ? `DAY ${eventRow.modelData.rangeDay}/${eventRow.modelData.rangeDays}`
                                            : (eventRow.modelData.allDay ? "ALL DAY"
                                                : TimeFormat.time(new Date(eventRow.modelData.start)))
                                    }

                                    AgendaLabel {
                                        anchors.bottom: parent.bottom
                                        width: timeSlot.width
                                        height: timeSlot.height / 2
                                        visible: eventRow.modelData.isRange
                                        text: eventRow.modelData.untilLabel
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: eventRow.modelData.title.replace(/[\r\n]+/g, " ")
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    color: Theme.color.text
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                    renderType: Text.NativeRendering
                                }

                                AgendaLabel {
                                    Layout.preferredWidth: Math.min(implicitWidth, root.agendaTagMaxWidth)
                                    Layout.maximumWidth: root.agendaTagMaxWidth
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignRight
                                    text: eventRow.modelData.tag
                                }
                            }
                        }

                        Rectangle {
                            id: agendaThumb
                            visible: agendaList.overflowing
                            anchors.right: parent.right
                            width: root.agendaScrollWidth
                            height: Math.min(parent.height, Math.max(root.agendaScrollMinHeight,
                                Math.round(agendaList.visibleArea.heightRatio * parent.height)))
                            y: agendaList.overflowing && agendaList.visibleArea.heightRatio < 1
                                ? Math.round(agendaList.visibleArea.yPosition / (1 - agendaList.visibleArea.heightRatio)
                                    * (parent.height - height))
                                : 0
                            radius: width / 2
                            color: Theme.color.textSecondary
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.agendaGap
                    visible: CalendarEvents.error.length > 0 || CalendarEvents.errors.length > 0

                    AgendaLabel {
                        text: "!"
                        color: Theme.color.warningText
                        Accessible.ignored: true
                    }

                    AgendaLabel {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        elide: Text.ElideMiddle
                        text: CalendarEvents.error.length > 0
                            ? CalendarEvents.error
                            : (CalendarEvents.errors.length > 0
                                ? CalendarEvents.errors.map(feed => feed.name.toUpperCase()).join(", ")
                                    + (CalendarEvents.errors.length === 1 ? " · FEED UNAVAILABLE" : " · FEEDS UNAVAILABLE")
                                : "")
                    }
                }
            }
        }
    }
}
