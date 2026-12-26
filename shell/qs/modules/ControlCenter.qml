import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.components

// Control Center popup anchored below the right top island.
// Window height stays constant while open (surfaceHeight * textScale, growing once only if a
// page needs more); page changes prepare the incoming page at opacity 0, then morph panel height
// and crossfade in place with zero sliding and zero per-frame surface resizes.
PanelWindow {
    id: root

    property bool shown: false
    property string page: "main"
    property var navHistory: []

    readonly property real panelWidth: Theme.component.controlCenter?.width ?? 360
    readonly property real panelPad: Theme.component.controlCenter?.pad ?? 12
    readonly property real topOffset: (Theme.layout.island?.topGap ?? 6)
        + (Theme.layout.island?.height ?? 28)
        + (Theme.layout.popup?.gapBelowIsland ?? 8)
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property real dockClearance: (Theme.layout.dock?.height ?? 56)
        + (Theme.layout.dock?.bottomGap ?? 12)
        + 20
    readonly property real screenH: root.screen?.height ?? 1440
    readonly property real maxPanelHeight: Math.max(360, screenH - topOffset - dockClearance)
    readonly property real baseSurfaceHeight: Math.min(
        maxPanelHeight,
        Math.ceil((Theme.component.controlCenter?.surfaceHeight ?? 520) * Theme.textScale)
    )
    property real surfaceHeight: baseSurfaceHeight

    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property int topShadowPad: Math.min(shadowBlur, Math.round(topOffset))
    readonly property int rightShadowPad: Math.min(shadowBlur, Math.round(sideGap))
    readonly property int leftShadowPad: shadowBlur
    readonly property int bottomShadowPad: shadowBlur + shadowOffsetY

    function _validPage(p) {
        return ["main", "sound", "display", "network", "bluetooth", "power", "quiet", "nightlight"].includes(p)
            ? p
            : "main";
    }

    function _clampPanelHeight(h) {
        return Math.max(1, Math.min(maxPanelHeight, Math.ceil(h)));
    }

    function _ensureSurfaceRoom(neededHeight) {
        const clamped = _clampPanelHeight(neededHeight);
        if (clamped > surfaceHeight)
            surfaceHeight = clamped;
    }

    function open() {
        navHistory = [];
        page = "main";
        shown = true;
    }

    function openPage(name) {
        const target = _validPage(name);
        navHistory = target === "main" ? [] : ["main"];
        page = target;
        shown = true;
    }

    function close() {
        shown = false;
    }

    function toggle() {
        if (shown)
            close();
        else
            open();
    }

    function navigate(nextPage) {
        const target = _validPage(nextPage);
        if (target === page)
            return;
        navHistory = navHistory.concat([page]);
        page = target;
    }

    function goBack() {
        if (navHistory.length > 0) {
            const hist = navHistory.slice();
            const prev = hist.pop();
            navHistory = hist;
            page = _validPage(prev);
        } else {
            page = "main";
        }
    }

    // Stop effects immediately when leaving a page or closing; start Network queries
    // only after the morph ends (or once settled on direct open).
    function _stopLeftServiceEffects() {
        const isNet = shown && page === "network";
        const isBt = shown && page === "bluetooth";
        if (!isNet) {
            NetworkService.throughputActive = false;
            NetworkService.setScanning(false);
        }
        if (!isBt)
            BluetoothService.setDiscovering(false);
    }

    function _startActiveServiceEffects() {
        if (shown && page === "network") {
            NetworkService.throughputActive = true;
            NetworkService.refreshDetails();
            NetworkService.refreshVpn();
        }
    }

    onBaseSurfaceHeightChanged: {
        if (!shown)
            surfaceHeight = baseSurfaceHeight;
        else if (baseSurfaceHeight > surfaceHeight)
            surfaceHeight = baseSurfaceHeight;
    }

    onShownChanged: {
        _stopLeftServiceEffects();
        if (shown) {
            surfaceHeight = baseSurfaceHeight;
            Qt.callLater(() => keyScope.forceActiveFocus());
        } else {
            heightAnim.stop();
            if (contentLoader.item)
                contentLoader.item.resetTransientState();
            navHistory = [];
            page = "main";
            surfaceHeight = baseSurfaceHeight;
            maskItem.height = 1;
        }
    }

    onPageChanged: {
        _stopLeftServiceEffects();
        if (shown && contentLoader.item)
            contentLoader.item.requestPage(root.page);
    }

    Component.onCompleted: ShellRegistry.controlCenter = root
    Component.onDestruction: {
        NetworkService.throughputActive = false;
        NetworkService.setScanning(false);
        BluetoothService.setDiscovering(false);
        if (ShellRegistry.controlCenter === root)
            ShellRegistry.controlCenter = null;
    }

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore // placed by the shell; hypr reserves the island strip for windows
    WlrLayershell.namespace: "uling-dots-control-center"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        right: true
    }
    margins.top: Math.round(topOffset) - topShadowPad
    margins.right: Math.round(sideGap) - rightShadowPad
    implicitWidth: Math.ceil(panelWidth + leftShadowPad + rightShadowPad)
    implicitHeight: Math.ceil(surfaceHeight + topShadowPad + bottomShadowPad)

    // Input mask sits on its own item: set to max(start, target) when a morph starts,
    // and to the final height when it ends. Never follows panel.height per frame.
    Item {
        id: maskItem
        x: root.leftShadowPad
        y: root.topShadowPad
        width: root.panelWidth
        height: 1
    }

    Region { id: emptyMask }
    Region { id: panelMask; item: maskItem }
    mask: root.visible ? panelMask : emptyMask

    HyprlandFocusGrab {
        id: focusGrab
        active: root.visible && !Capture.active
        windows: [root]
        onCleared: root.close()
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.visible
        Keys.onEscapePressed: {
            if (root.page !== "main")
                root.goBack();
            else
                root.close();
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
            x: root.leftShadowPad
            y: root.topShadowPad
            width: root.panelWidth
            height: 1
            radius: Theme.radius.outer ?? 20
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline
            clip: true

            NumberAnimation {
                id: heightAnim
                target: panel
                property: "height"
                duration: Theme.motion.standard ?? 190
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve("enter")
                onFinished: {
                    if (contentLoader.item)
                        contentLoader.item.finishHeightMorph();
                }
            }

            Loader {
                id: contentLoader
                anchors.fill: parent
                active: root.shown
                sourceComponent: ccContent
            }
        }
    }

    Component {
        id: ccContent

        Item {
            id: contentRoot

            property Item currentSlot: null
            property Item outgoingSlot: null
            property Item preparingSlot: null
            property real _prepLastHeight: -1
            property int _prepFrames: 0
            property bool _liveRetargetPending: false
            property bool _initialSettled: false

            readonly property bool morphActive: heightAnim.running || fadeAnim.running

            function pageComponent(name) {
                switch (name) {
                case "": return null;
                case "sound": return soundPage;
                case "display": return displayPage;
                case "network": return networkPage;
                case "bluetooth": return bluetoothPage;
                case "power": return powerPage;
                case "quiet": return quietPage;
                case "nightlight": return nightLightPage;
                default: return mainPage;
                }
            }

            function _otherSlot(slot) {
                return slots.itemAt(1 - slot.index);
            }

            function _slotDesiredHeight(slot) {
                return root._clampPanelHeight((slot ? slot.pageHeight : 0) + root.panelPad * 2);
            }

            function _clearFocusIfInside(slot) {
                if (!slot)
                    return;
                for (let item = contentRoot.Window.activeFocusItem; item; item = item.parent) {
                    if (item === slot) {
                        keyScope.forceActiveFocus();
                        break;
                    }
                }
            }

            function _unloadSlot(slot) {
                if (!slot)
                    return;
                _clearFocusIfInside(slot);
                slot.opacity = 0;
                slot.pageName = "";
            }

            function _finishCrossfade() {
                if (outgoingSlot) {
                    const leaving = outgoingSlot;
                    outgoingSlot = null;
                    _unloadSlot(leaving);
                }
                if (currentSlot)
                    currentSlot.opacity = 1;
            }

            function _settleMorphAndCheckRetarget() {
                if (_liveRetargetPending && currentSlot && !preparingSlot) {
                    _liveRetargetPending = false;
                    const desired = _slotDesiredHeight(currentSlot);
                    if (Math.abs(desired - panel.height) > 0.5) {
                        _startHeightOnlyMorph(desired);
                        return;
                    }
                }
                if (!fadeAnim.running && !restoreFade.running && !preparingSlot) {
                    maskItem.height = panel.height;
                    root._startActiveServiceEffects();
                }
            }

            function finishHeightMorph() {
                _settleMorphAndCheckRetarget();
            }

            function _startHeightOnlyMorph(targetH) {
                _liveRetargetPending = false;
                root._ensureSurfaceRoom(targetH);
                maskItem.height = Math.max(panel.height, targetH);
                const dur = Theme.motion.standard ?? 190;
                if (dur <= 0 || Math.abs(panel.height - targetH) <= 0.5) {
                    heightAnim.stop();
                    panel.height = targetH;
                    maskItem.height = targetH;
                    if (!fadeAnim.running)
                        root._startActiveServiceEffects();
                    return;
                }
                heightAnim.stop();
                heightAnim.from = panel.height;
                heightAnim.to = targetH;
                heightAnim.start();
            }

            // Prepare the incoming page at opacity 0 while keeping the current page visible.
            function requestPage(name) {
                if (!currentSlot)
                    return;

                // If already preparing a page, simply replace the target in the same slot.
                if (preparingSlot) {
                    if (name === currentSlot.pageName && !outgoingSlot) {
                        // Returned to the already-visible page before morph started.
                        const cancelSlot = preparingSlot;
                        preparingSlot = null;
                        _prepLastHeight = -1;
                        _prepFrames = 0;
                        _unloadSlot(cancelSlot);

                        // Restore current page opacity if an earlier interruption left it partly faded.
                        const durIn = Theme.motion.quick ?? 140;
                        if (currentSlot.opacity < 0.999) {
                            if (durIn <= 0) {
                                restoreFade.stop();
                                currentSlot.opacity = 1;
                            } else {
                                restoreFade.stop();
                                restoreFade.target = currentSlot;
                                restoreFade.from = currentSlot.opacity;
                                restoreFade.to = 1;
                                restoreFade.duration = durIn;
                                restoreFade.start();
                            }
                        }
                        _onCurrentPageHeightChanged();
                        if (!heightAnim.running && !fadeAnim.running && !restoreFade.running) {
                            maskItem.height = panel.height;
                            root._startActiveServiceEffects();
                        }
                        return;
                    }
                    resetTransientState();
                    _prepLastHeight = -1;
                    _prepFrames = 0;
                    preparingSlot.opacity = 0;
                    preparingSlot.contentY = 0;
                    preparingSlot.pageName = name;
                    return;
                }

                if (currentSlot.pageName === name)
                    return;

                resetTransientState();
                keyScope.forceActiveFocus();

                // Interruption during an active morph: keep the incoming page (currentSlot)
                // fading from its current opacity as the new outgoing page, drop the oldest
                // leaving slot, and reuse that slot to prepare the new target.
                let prep;
                if (fadeAnim.running && outgoingSlot) {
                    fadeAnim.stop();
                    prep = outgoingSlot;
                    outgoingSlot = null;
                    _unloadSlot(prep);
                } else {
                    prep = _otherSlot(currentSlot);
                    _unloadSlot(prep);
                }

                prep.contentY = 0;
                prep.opacity = 0;
                prep.pageName = name;
                _prepLastHeight = -1;
                _prepFrames = 0;
                preparingSlot = prep;
            }

            function _beginPreparedMorph() {
                const next = preparingSlot;
                const old = currentSlot;
                if (!next || !old)
                    return;

                preparingSlot = null;
                _prepLastHeight = -1;
                _prepFrames = 0;
                _liveRetargetPending = false;

                // If an earlier interruption dropped a third page, the old slot stays outgoing
                // from whatever opacity it currently has.
                const targetH = _slotDesiredHeight(next);
                root._ensureSurfaceRoom(targetH);
                maskItem.height = Math.max(panel.height, targetH);

                outgoingSlot = old;
                currentSlot = next;

                const durStd = Theme.motion.standard ?? 190;
                const durOut = Theme.motion.instant ?? 80;
                const durIn = Theme.motion.quick ?? 140;

                if (durStd <= 0 && durOut <= 0 && durIn <= 0) {
                    heightAnim.stop();
                    fadeAnim.stop();
                    restoreFade.stop();
                    panel.height = targetH;
                    maskItem.height = targetH;
                    _finishCrossfade();
                    root._startActiveServiceEffects();
                    return;
                }

                restoreFade.stop();
                outFade.target = old;
                outFade.from = old.opacity;
                outFade.to = 0;
                outFade.duration = durOut;

                inFade.target = next;
                inFade.from = next.opacity;
                inFade.to = 1;
                inFade.duration = durIn;

                heightAnim.stop();
                heightAnim.from = panel.height;
                heightAnim.to = targetH;
                fadeAnim.restart();
                heightAnim.start();
            }

            // Called when the current page's implicitHeight changes due to live content.
            function _onCurrentPageHeightChanged() {
                if (!_initialSettled || !currentSlot)
                    return;
                if (preparingSlot)
                    return;
                const desired = _slotDesiredHeight(currentSlot);
                if (heightAnim.running || fadeAnim.running) {
                    _liveRetargetPending = true;
                    return;
                }
                if (Math.abs(desired - panel.height) > 0.5)
                    _startHeightOnlyMorph(desired);
            }

            // Typed Wi-Fi password and pending power confirmation of the current page.
            function resetTransientState() {
                const p = currentSlot ? currentSlot.page : null;
                if (p?.closePassword)
                    p.closePassword();
                if (p?.resetConfirm)
                    p.resetConfirm();
            }

            Component.onCompleted: {
                const first = slots.itemAt(0);
                first.opacity = 1;
                first.pageName = root.page;
                currentSlot = first;
                const initialH = _slotDesiredHeight(first);
                root._ensureSurfaceRoom(initialH);
                panel.height = initialH;
                maskItem.height = initialH;
                _initialSettled = true;
                root._startActiveServiceEffects();
            }

            // Wait until the prepared page has drawn at least one frame with a settled implicitHeight.
            FrameAnimation {
                running: contentRoot.preparingSlot !== null
                onTriggered: {
                    const prep = contentRoot.preparingSlot;
                    if (!prep || !prep.page)
                        return;
                    const h = prep.pageHeight;
                    if (h <= 0)
                        return;
                    if (contentRoot._prepLastHeight !== h) {
                        contentRoot._prepLastHeight = h;
                        contentRoot._prepFrames = 0;
                        return;
                    }
                    contentRoot._prepFrames++;
                    if (contentRoot._prepFrames >= 1)
                        contentRoot._beginPreparedMorph();
                }
            }

            ParallelAnimation {
                id: fadeAnim
                onFinished: {
                    contentRoot._finishCrossfade();
                    if (!heightAnim.running && !contentRoot.preparingSlot) {
                        if (contentRoot._liveRetargetPending) {
                            contentRoot._settleMorphAndCheckRetarget();
                        } else {
                            maskItem.height = panel.height;
                            root._startActiveServiceEffects();
                        }
                    }
                }

                NumberAnimation {
                    id: outFade
                    property: "opacity"
                    to: 0
                    duration: Theme.motion.instant ?? 80
                }
                NumberAnimation {
                    id: inFade
                    property: "opacity"
                    to: 1
                    duration: Theme.motion.quick ?? 140
                }
            }

            NumberAnimation {
                id: restoreFade
                property: "opacity"
                to: 1
                duration: Theme.motion.quick ?? 140
                onFinished: {
                    if (!heightAnim.running && !fadeAnim.running && !contentRoot.preparingSlot) {
                        if (contentRoot._liveRetargetPending) {
                            contentRoot._settleMorphAndCheckRetarget();
                        } else {
                            maskItem.height = panel.height;
                            root._startActiveServiceEffects();
                        }
                    }
                }
            }

            // Sits between the two slots during crossfade: the leaving page takes no more input.
            MouseArea {
                anchors.fill: parent
                z: 2
                visible: fadeAnim.running
                acceptedButtons: Qt.AllButtons
                hoverEnabled: true
                onWheel: wheel => wheel.accepted = true
            }

            Repeater {
                id: slots
                model: 2

                Flickable {
                    id: slot
                    required property int index
                    property string pageName: ""
                    readonly property Item page: pageLoader.item as Item
                    readonly property real pageHeight: page ? page.implicitHeight : 0

                    // Laid out at the page's final viewport height (capped at maxPanelHeight)
                    // so content is clipped by panel during morphs rather than relaid out per frame.
                    x: root.panelPad
                    y: root.panelPad
                    z: contentRoot.currentSlot === slot ? 3 : (contentRoot.outgoingSlot === slot ? 1 : 0)
                    width: root.panelWidth - root.panelPad * 2
                    height: Math.max(0, Math.min(root.maxPanelHeight, pageHeight + root.panelPad * 2) - root.panelPad * 2)
                    contentWidth: width
                    contentHeight: pageHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height

                    onPageHeightChanged: {
                        if (contentRoot.currentSlot === slot)
                            contentRoot._onCurrentPageHeightChanged();
                    }

                    Loader {
                        id: pageLoader
                        width: slot.width
                        sourceComponent: contentRoot.pageComponent(slot.pageName)
                    }
                }
            }

            Component {
                id: mainPage
                CcMainPage {
                    onNavigate: p => root.navigate(p)
                }
            }

            Component {
                id: soundPage
                CcSoundPage {
                    onBack: root.goBack()
                }
            }

            Component {
                id: displayPage
                CcDisplayPage {
                    onBack: root.goBack()
                    onNavigate: p => root.navigate(p)
                }
            }

            Component {
                id: networkPage
                CcNetworkPage {
                    onBack: root.goBack()
                    onReleaseFocus: keyScope.forceActiveFocus()
                }
            }

            Component {
                id: bluetoothPage
                CcBluetoothPage {
                    onBack: root.goBack()
                }
            }

            Component {
                id: powerPage
                CcPowerPage {
                    onBack: root.goBack()
                    onCloseShell: root.close()
                }
            }

            Component {
                id: quietPage
                CcQuietPage {
                    onBack: root.goBack()
                    onOpenNotifications: ShellRegistry.toggleOnly(ShellRegistry.notificationCenter)
                }
            }

            Component {
                id: nightLightPage
                CcNightLightPage {
                    onBack: root.goBack()
                }
            }
        }
    }
}
