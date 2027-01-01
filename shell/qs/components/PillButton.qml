import QtQuick
import QtQuick.Layouts
import qs.services

// Control button / pill matching .btn, .btn-primary, .btn-ghost, and .btn-pill.
Rectangle {
    id: root

    property string text: ""
    property string iconName: ""
    property real iconSize: Theme.iconSizes.menu ?? 16
    property real iconFill: Theme.t.icon?.axes?.FILL ?? 0
    property string variant: "default" // "default" | "primary" | "ghost"
    property bool pill: false
    property bool active: false
    property bool danger: false
    property bool enabled: true
    property real buttonHeight: pill
        ? (Theme.component.button?.pillHeight ?? 24)
        : (Theme.component.button?.height ?? 28)
    property real padX: pill
        ? (Theme.component.button?.pillPadX ?? 10)
        : (Theme.component.button?.padX ?? 12)
    readonly property bool hovered: mouse.containsMouse
    readonly property bool isPrimary: variant === "primary" || active

    signal clicked()

    implicitHeight: buttonHeight
    implicitWidth: (text.length === 0 && iconName.length > 0)
        ? implicitHeight
        : (contentRow.implicitWidth + padX * 2)
    radius: pill ? (Theme.radius.pill ?? 999) : (Theme.radius.control ?? 8)
    opacity: 1.0

    activeFocusOnTab: enabled
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: if (enabled) clicked()

    Keys.onSpacePressed: event => {
        if (enabled && !event.isAutoRepeat) {
            clicked();
            event.accepted = true;
        }
    }
    Keys.onReturnPressed: event => {
        if (enabled && !event.isAutoRepeat) {
            clicked();
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: event => {
        if (enabled && !event.isAutoRepeat) {
            clicked();
            event.accepted = true;
        }
    }

    color: {
        if (!enabled)
            return variant === "ghost" ? "transparent" : Theme.color.tile;
        if (isPrimary)
            return hovered ? Theme.color.accentHover : Theme.color.accent;
        if (variant === "ghost")
            return hovered ? Theme.color.hover : "transparent";
        return hovered ? Theme.color.hover : Theme.color.tile;
    }
    border.width: (!enabled && variant === "ghost") ? 0 : (isPrimary && enabled ? (activeFocus ? Theme.hairlineWidth : 0) : Theme.hairlineWidth)
    border.color: !enabled
        ? (variant === "ghost" ? "transparent" : Theme.color.hairline)
        : activeFocus
            ? (isPrimary ? Theme.color.text : Theme.color.accent)
            : (isPrimary ? "transparent" : (danger ? Theme.color.error : Theme.color.hairline))

    Behavior on color {
        ColorAnimation {
            duration: Theme.motion.instant ?? 80
        }
    }

    RowLayout {
        id: contentRow
        anchors.centerIn: parent
        spacing: Theme.component.button?.gap ?? 6

        Icon {
            visible: root.iconName.length > 0
            name: root.iconName
            size: root.iconSize
            fill: root.iconFill
            color: !root.enabled
                ? Theme.color.textMuted
                : root.isPrimary
                    ? Theme.color.textOnAccent
                    : root.danger
                        ? Theme.color.error
                        : root.variant === "ghost"
                            ? (root.hovered ? Theme.color.text : Theme.color.textSecondary)
                            : Theme.color.text
        }

        Text {
            visible: root.text.length > 0
            text: root.text
            textFormat: Text.PlainText
            color: !root.enabled
                ? Theme.color.textMuted
                : root.isPrimary
                    ? Theme.color.textOnAccent
                    : root.danger
                        ? Theme.color.errorText
                        : root.variant === "ghost"
                            ? (root.hovered ? Theme.color.text : Theme.color.textSecondary)
                            : Theme.color.text
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            font.features: ({ "tnum": 1 })
            lineHeight: 1.0
            renderType: Text.NativeRendering
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        // Buttons take no focus from the mouse, so a value still being typed is stored first.
        // If it is refused, the click only shows why.
        property bool refused: false
        onPressed: refused = root.Window.activeFocusItem?.commitTyped?.() === false
        onClicked: if (!refused) root.clicked()
    }
}
