import QtQuick
import QtQuick.Layouts
import qs.services

// Night Light drill-in page (manual only — no schedule, no Off-until-tomorrow, no settings link).
ColumnLayout {
    id: root

    signal back()

    spacing: Theme.component.controlCenter?.gap ?? 12

    PageHeader {
        Layout.fillWidth: true
        title: "Night Light"
        onBackClicked: root.back()

        ToggleSwitch {
            visible: Display.nightLightAvailable
            checked: Display.nightLightEnabled
            onToggled: next => Display.setNightLightEnabled(next)
        }
    }

    HDivider {}

    Text {
        visible: !Display.nightLightAvailable
        Layout.fillWidth: true
        text: "Night Light isn't available."
        textFormat: Text.PlainText
        color: Theme.color.textSecondary
        font.family: Theme.font.ui
        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
        lineHeight: 1.25
        renderType: Text.NativeRendering
    }

    // Color temperature dot slider (direct on surface)
    ColumnLayout {
        visible: Display.nightLightAvailable
        Layout.fillWidth: true
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 2
            Layout.rightMargin: 2

            Text {
                Layout.fillWidth: true
                text: "COLOR TEMPERATURE"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Text {
                text: `${Display.nightLightTemp} K`
                textFormat: Text.PlainText
                color: Display.nightLightEnabled ? Theme.color.text : Theme.color.textSecondary
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }

        ValueSlider {
            Layout.fillWidth: true
            rows: Theme.component.controlCenter?.sliderRowsPrimary ?? 3
            minValue: Display.minKelvin
            maxValue: Display.maxKelvin
            step: 100
            value: Display.nightLightTemp
            onMoved: k => Display.setNightLightTemp(k)
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 2
            Layout.rightMargin: 2

            Text {
                text: `${Display.minKelvin} K · WARM`
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Item { Layout.fillWidth: true }

            Text {
                text: `${Display.maxKelvin} K · DAYLIGHT`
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
}
