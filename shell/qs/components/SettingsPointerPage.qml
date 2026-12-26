import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root
    spacing: Theme.component.settings?.sectionGap ?? 16

    readonly property bool canEdit: SettingsSystem.managed && Settings.ready && !SettingsSystem.confirming
    readonly property var devices: {
        const list = SettingsSystem.pointerDevices ?? [];
        const defaults = SettingsSystem.inputDefaults?.devices ?? ({});
        const overrides = Settings.inputOverrides?.devices ?? ({});
        function rank(device) {
            const name = String(device?.name ?? "");
            const configured = Object.prototype.hasOwnProperty.call(defaults, name)
                || Object.prototype.hasOwnProperty.call(overrides, name);
            if (configured)
                return 0;
            if (name.toLowerCase().includes("touchpad"))
                return 2;
            return 1;
        }
        return list.map((device, index) => ({ device, index, rank: rank(device) }))
            .sort((a, b) => a.rank !== b.rank ? a.rank - b.rank : a.index - b.index)
            .map(entry => entry.device);
    }
    readonly property var accelOptions: [
        { label: "Flat", value: "flat" },
        { label: "Adaptive", value: "adaptive" }
    ]

    function deviceLabel(device) {
        const raw = String(device?.name ?? "");
        const lower = raw.toLowerCase();
        // Clean noisy hardware IDs like "elan0415:00-04f3:3162-touchpad" or "etps/2-elantech-touchpad".
        const busMatch = raw.match(/^([a-z]+)[0-9a-f:_-]+-(mouse|touchpad)$/i);
        if (busMatch) {
            const vendor = busMatch[1].toUpperCase();
            const kind = busMatch[2].charAt(0).toUpperCase() + busMatch[2].slice(1).toLowerCase();
            return vendor + " " + kind;
        }
        let text = String(device?.label ?? raw).trim();
        // Remove bus prefixes like "Etps 2 " -> "ETPS/2 ".
        text = text.replace(/^Etps 2\b/i, "ETPS/2");
        text = text.replace(/\b2\.4g\b/gi, "2.4 GHz");
        // Collapse repeated vendor words such as "Razer Razer Ornata V3".
        const words = text.split(/\s+/);
        const deduped = [];
        for (let i = 0; i < words.length; ++i) {
            if (i === 0 || words[i].toLowerCase() !== words[i - 1].toLowerCase())
                deduped.push(words[i]);
        }
        text = deduped.join(" ").trim();
        if (!text)
            return lower.includes("touchpad") ? "Touchpad" : "Pointer device";
        return text;
    }

    function deviceKind(device) {
        const raw = String(device?.name ?? "").toLowerCase();
        if (raw.includes("touchpad"))
            return "Touchpad";
        if (raw.includes("mouse") || raw.includes("wireless"))
            return "Mouse";
        return "Pointer device";
    }

    function roundTenth(value) {
        return Math.round(Number(value) * 10) / 10;
    }

    SettingsWarning { message: !SettingsSystem.managed ? SettingsSystem.managedReason : "" }

    Repeater {
        model: root.devices
        delegate: SettingsSection {
            id: deviceSection
            required property var modelData
            readonly property string deviceName: String(modelData.name ?? "")
            readonly property string cleanLabel: root.deviceLabel(modelData)

            title: cleanLabel
            uppercaseTitle: false

            SettingsRow {
                label: "Pointer speed"
                note: root.deviceKind(deviceSection.modelData)
                divider: false

                SettingsSlider {
                    label: deviceSection.cleanLabel + " pointer speed"
                    enabled: root.canEdit
                    value: Number(SettingsSystem.deviceValue(deviceSection.deviceName, "sensitivity") ?? 0)
                    minimum: -1
                    maximum: 1
                    step: 0.1
                    format: v => Number(v).toFixed(1)
                    error: SettingsSystem.inputError
                    onCommitted: v => SettingsSystem.applyDevice(deviceSection.deviceName, "sensitivity", root.roundTenth(v))
                }
            }

            SettingsRow {
                label: "Acceleration"
                note: "Flat keeps speed constant; adaptive scales with movement"

                SettingsChoice {
                    label: deviceSection.cleanLabel + " acceleration"
                    enabled: root.canEdit
                    model: root.accelOptions
                    selectedValue: SettingsSystem.deviceValue(deviceSection.deviceName, "accelProfile") ?? "flat"
                    onSelected: next => SettingsSystem.applyDevice(deviceSection.deviceName, "accelProfile", next)
                }
            }
        }
    }

    SettingsSection {
        title: "Pointer devices"
        visible: SettingsSystem.managed && root.devices.length === 0

        SettingsRow {
            label: "No pointer devices detected"
            note: "Connected mice and touchpads will appear here."
            divider: false
        }
    }

    SettingsSection {
        title: "Mouse"

        SettingsRow {
            label: "Left-handed"
            note: "Swap primary and secondary mouse buttons"
            divider: false

            SettingsSwitch {
                label: "Left-handed mouse buttons"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("leftHanded")
                onToggled: next => SettingsSystem.applyInput("leftHanded", next)
            }
        }

        SettingsRow {
            label: "Natural scroll"

            SettingsSwitch {
                label: "Mouse natural scroll"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("mouseNaturalScroll")
                onToggled: next => SettingsSystem.applyInput("mouseNaturalScroll", next)
            }
        }

        SettingsRow {
            label: "Scroll speed"

            SettingsSlider {
                label: "Mouse scroll speed"
                enabled: root.canEdit
                value: Number(SettingsSystem.inputValue("mouseScrollFactor") ?? 1)
                minimum: 0.1
                maximum: 3
                step: 0.1
                format: v => Number(v).toFixed(1) + "×"
                error: SettingsSystem.inputError
                onCommitted: v => SettingsSystem.applyInput("mouseScrollFactor", root.roundTenth(v))
            }
        }
    }

    SettingsSection {
        title: "Touchpad"

        SettingsRow {
            label: "Natural scroll"
            divider: false

            SettingsSwitch {
                label: "Touchpad natural scroll"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("touchpadNaturalScroll")
                onToggled: next => SettingsSystem.applyInput("touchpadNaturalScroll", next)
            }
        }

        SettingsRow {
            label: "Scroll speed"

            SettingsSlider {
                label: "Touchpad scroll speed"
                enabled: root.canEdit
                value: Number(SettingsSystem.inputValue("touchpadScrollFactor") ?? 0.3)
                minimum: 0.1
                maximum: 3
                step: 0.1
                format: v => Number(v).toFixed(1) + "×"
                error: SettingsSystem.inputError
                onCommitted: v => SettingsSystem.applyInput("touchpadScrollFactor", root.roundTenth(v))
            }
        }

        SettingsRow {
            label: "Tap to click"

            SettingsSwitch {
                label: "Tap to click"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("tapToClick")
                onToggled: next => SettingsSystem.applyInput("tapToClick", next)
            }
        }

        SettingsRow {
            label: "Disable while typing"

            SettingsSwitch {
                label: "Disable touchpad while typing"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("disableWhileTyping")
                onToggled: next => SettingsSystem.applyInput("disableWhileTyping", next)
            }
        }

        SettingsRow {
            label: "Three-finger workspace swipe"

            SettingsSwitch {
                label: "Three-finger workspace swipe"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("workspaceSwipe")
                onToggled: next => SettingsSystem.applyInput("workspaceSwipe", next)
            }
        }
    }

    SettingsError { message: SettingsSystem.inputError }
}
