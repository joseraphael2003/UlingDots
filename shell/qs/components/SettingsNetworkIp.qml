import QtQuick
import QtQuick.Layouts
import qs.services

// Method and static address of one IP family. DNS lives in its own section of the editor.
SettingsSection {
    id: root

    required property int version
    required property var initial // { method, addresses, gateway, dns }

    property string method: initial.method
    readonly property bool manual: method === "manual"
    readonly property var first: initial.addresses[0] ?? null
    readonly property int maxPrefix: version === 4 ? 32 : 128

    readonly property string addressError: isAddress(address.text.trim()) ? "" : `Enter an IPv${version} address.`
    readonly property string prefixError: /^\d{1,3}$/.test(prefix.text.trim()) && Number(prefix.text) >= 1
        && Number(prefix.text) <= maxPrefix ? "" : `The prefix length is a number from 1 to ${maxPrefix}.`
    readonly property string gatewayError: !gateway.text.trim() || isAddress(gateway.text.trim())
        ? "" : `The gateway must be an IPv${version} address, or empty.`
    readonly property bool valid: !manual || !(addressError || prefixError || gatewayError)
    // A field reports its error once it has been left, or after a Save attempt.
    property bool addressLeft: false
    property bool prefixLeft: false
    property bool gatewayLeft: false
    readonly property string error: !manual ? "" : (addressLeft && addressError)
        || (prefixLeft && prefixError) || (gatewayLeft && gatewayError) || ""

    readonly property bool dirty: method !== initial.method || (manual
        && (address.text.trim() !== (first?.address ?? "") || prefix.text.trim() !== String(first?.prefix ?? "")
            || gateway.text.trim() !== initial.gateway))

    function isAddress(text) {
        const octet = "(25[0-5]|2[0-4]\\d|1\\d\\d|[1-9]?\\d)";
        const v4 = new RegExp(`^${octet}(\\.${octet}){3}$`);
        if (version === 4)
            return v4.test(text);
        // An IPv4 tail stands for the last two groups.
        const tail = text.slice(text.lastIndexOf(":") + 1);
        if (tail.includes("."))
            text = v4.test(tail) ? text.slice(0, -tail.length) + "0:0" : "";
        const halves = text.split("::");
        if (halves.length > 2)
            return false;
        const groups = [].concat(...halves.map(half => half ? half.split(":") : []));
        return groups.every(g => /^[0-9a-fA-F]{1,4}$/.test(g))
            && (halves.length === 2 ? groups.length < 8 : groups.length === 8);
    }

    function revealErrors() {
        addressLeft = prefixLeft = gatewayLeft = true;
    }

    // What to send, or null while this family is untouched. Further addresses are kept.
    function changes() {
        if (!dirty)
            return null;
        if (!manual)
            return { method, addresses: [], gateway: "" };
        return {
            method,
            addresses: [{ address: address.text.trim(), prefix: Number(prefix.text) }]
                .concat(initial.addresses.slice(1)),
            gateway: gateway.text.trim()
        };
    }

    title: "IPv" + version

    SettingsRow {
        label: "Method"
        note: root.method === "auto" || root.manual || root.method === "disabled" ? "" : "Currently: " + root.method
        divider: false
        SegmentedControl {
            Layout.preferredWidth: Math.round((root.metrics.fieldWidth ?? 192) * Theme.textScale)
            model: [{ id: "auto", label: "Automatic" }, { id: "manual", label: "Manual" }]
                .concat(root.version === 6 ? [{ id: "disabled", label: "Off" }] : [])
            activeId: root.method
            onSelected: id => root.method = id
        }
    }

    SettingsRow {
        label: "Address"
        visible: root.manual
        note: root.initial.addresses.length > 1 ? `${root.initial.addresses.length - 1} more kept unchanged` : ""
        SettingsField {
            id: address
            fieldName: `IPv${root.version} address`
            text: root.first?.address ?? ""
            onActiveFocusChanged: if (!activeFocus) root.addressLeft = true
        }
    }

    SettingsRow {
        label: "Prefix length"
        visible: root.manual
        SettingsField {
            id: prefix
            fieldName: `IPv${root.version} prefix length`
            implicitWidth: root.metrics.stepValueWidth ?? 56
            text: String(root.first?.prefix ?? "")
            onActiveFocusChanged: if (!activeFocus) root.prefixLeft = true
        }
    }

    SettingsRow {
        label: "Gateway"
        visible: root.manual
        SettingsField {
            id: gateway
            fieldName: `IPv${root.version} gateway`
            placeholderText: "Optional"
            text: root.initial.gateway
            onActiveFocusChanged: if (!activeFocus) root.gatewayLeft = true
        }
    }
}
