import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import qs.services

T.TextField {
    id: root

    property string fieldName: ""
    property string iconName: ""
    property bool clearable: false
    readonly property bool showClear: clearable && text.length > 0
    readonly property var metrics: Theme.component.settings ?? ({})

    implicitWidth: Math.round((metrics.fieldWidth ?? 192) * Theme.textScale)
    implicitHeight: metrics.controlHeight ?? metrics.searchHeight ?? 28
    leftPadding: (metrics.navPadX ?? 8) + (iconName ? glyph.implicitWidth + (metrics.controlGap ?? 8) : 0)
    rightPadding: (metrics.navPadX ?? 8) + (showClear ? clearBtn.width + (metrics.navGap ?? 4) : 0)
    topPadding: 0
    bottomPadding: 0
    verticalAlignment: TextInput.AlignVCenter
    activeFocusOnTab: true
    hoverEnabled: true
    selectByMouse: true
    font.family: Theme.font.ui
    font.pixelSize: Theme.fontSizes.ui.body ?? 13
    color: Theme.color.text
    placeholderTextColor: Theme.color.textSecondary
    selectionColor: Theme.color.accent
    selectedTextColor: Theme.color.textOnAccent
    Accessible.name: fieldName

    background: Rectangle {
        radius: Theme.radius.control ?? 8
        color: Theme.color.well
        border.width: Theme.hairlineWidth
        border.color: root.activeFocus ? Theme.color.accent : root.hovered ? Theme.color.hairlineFocus : Theme.color.hairline
    }

    Icon {
        id: glyph
        visible: root.iconName.length > 0
        anchors.left: parent.left
        anchors.leftMargin: root.metrics.navPadX ?? 8
        anchors.verticalCenter: parent.verticalCenter
        name: root.iconName
        size: Theme.iconSizes.menu ?? 16
        color: Theme.color.textSecondary
    }

    Item {
        id: clearBtn
        visible: root.showClear
        anchors.right: parent.right
        anchors.rightMargin: root.metrics.navGap ?? 4
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.iconSizes.menu ?? 16
        height: width
        Accessible.role: Accessible.Button
        Accessible.name: "Clear"

        Icon {
            anchors.centerIn: parent
            name: "close"
            size: Theme.iconSizes.menu ?? 16
            color: clearMouse.containsMouse ? Theme.color.text : Theme.color.textSecondary
        }

        MouseArea {
            id: clearMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.text = "";
                root.forceActiveFocus();
            }
        }
    }

    // Templates do not paint placeholder text without a style.
    Text {
        anchors.fill: parent
        anchors.leftMargin: root.leftPadding
        anchors.rightMargin: root.rightPadding
        visible: root.text.length === 0 && !root.preeditText
        text: root.placeholderText
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
        font: root.font
        color: root.placeholderTextColor
        elide: Text.ElideRight
    }
}
