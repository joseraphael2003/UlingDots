pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    readonly property string helper: Quickshell.shellDir + "/../../scripts/settings-network.py"
    property var profiles: []
    property bool busy: false
    property string error: ""
    property string ticket: ""
    property int secondsLeft: 0
    property string trialState: "none"
    property string request: ""
    property var _output: null
    property int _exit: -1
    property string pendingInput: ""
    property var _pendingUser: null
    property bool _awaitingTrialEnd: false
    signal finished(string action, var result)

    function _dropPendingUser() {
        const pending = _pendingUser;
        _pendingUser = null;
        if (pending !== null)
            pending.payload = null;
    }

    function _launch(action, payload, preserveError) {
        busy = true;
        if (!preserveError && !_awaitingTrialEnd)
            error = "";
        request = action;
        _output = null;
        _exit = -1;
        pendingInput = JSON.stringify(payload) + "\n";
        worker.stdinEnabled = true;
        worker.command = ["python3", helper, action];
        worker.running = true;
    }

    function _start(action, payload, preserveError, userRequest) {
        if (userRequest) {
            _dropPendingUser();
            if (busy) {
                _pendingUser = { action: action, payload: payload, preserveError: !!preserveError };
            } else {
                _launch(action, payload, preserveError);
            }
            return;
        }
        // Polls and lists are disposable and must never queue ahead of a user action.
        if (busy || _pendingUser !== null)
            return;
        _launch(action, payload, preserveError);
    }

    function _startUser(action, payload) {
        _start(action, payload, false, true);
    }

    function _pendingUserValid(pending) {
        if (pending === null || pending.payload === null)
            return false;
        if (pending.action !== "keep" && pending.action !== "revert")
            return true;
        if (ticket.length === 0 || pending.payload.ticket !== ticket)
            return false;
        return trialState !== "none" && trialState !== "kept" && trialState !== "reverted" &&
                trialState !== "restoring" && trialState !== "restore-failed" && trialState !== "expired";
    }

    function _startPendingUser() {
        if (busy || _pendingUser === null)
            return;
        const pending = _pendingUser;
        if (!_pendingUserValid(pending)) {
            _dropPendingUser();
            return;
        }
        _pendingUser = null;
        try {
            _launch(pending.action, pending.payload, pending.preserveError);
        } finally {
            pending.payload = null;
        }
    }

    function refresh() { _start("list", {}, false, false); }
    function activate(uuid) { _startUser("activate", { uuid: uuid }); }
    function save(uuid, settings) { _startUser("save", { uuid: uuid, settings: settings }); }
    function addWifi(ssid, security, password) {
        _startUser("add-wifi", { ssid: ssid, security: security, password: password });
    }
    function forget(uuid) { _startUser("forget", { uuid: uuid }); }
    function keep() { if (ticket) _startUser("keep", { ticket: ticket }); }
    function revert() { if (ticket) _startUser("revert", { ticket: ticket }); }
    function checkTrial() { _startUser("trial", {}); }

    function _finish() {
        if (!busy || _exit < 0 || _output === null)
            return;
        const completedAction = request;
        const exitCode = _exit;
        const rawOutput = _output;
        busy = false;
        request = "";
        _output = null;
        _exit = -1;
        pendingInput = "";
        let result;
        try { result = JSON.parse(rawOutput); }
        catch (e) { result = { error: "The network helper did not return a result." }; }
        if (!result || typeof result !== "object")
            result = { error: "The network helper did not return a result." };
        let shouldRefresh = false;
        let trialNow = false;
        if (result.state === "expired" && (completedAction === "keep" || completedAction === "revert" || completedAction === "trial")) {
            _awaitingTrialEnd = true;
            secondsLeft = 0;
            trialState = "restoring";
            error = result.error || "The network trial expired; the original profile is being restored.";
            trialNow = true;
        } else if (exitCode !== 0 || result.error) {
            error = result.error || "The network request failed.";
        } else if (completedAction === "list") {
            profiles = result.profiles || [];
        } else if (completedAction === "save" && result.ticket) {
            _awaitingTrialEnd = false;
            error = "";
            ticket = result.ticket;
            trialState = result.state || "activating";
            secondsLeft = result.activationSeconds !== undefined ? result.activationSeconds : 20;
        } else if (completedAction === "trial") {
            trialState = result.state || "none";
            if (result.ticket)
                ticket = result.ticket;
            secondsLeft = result.secondsLeft !== undefined ? result.secondsLeft : 0;
            if (trialState === "none" || trialState === "kept" || trialState === "reverted") {
                if (_awaitingTrialEnd)
                    error = "";
                _awaitingTrialEnd = false;
                ticket = "";
                secondsLeft = 0;
                shouldRefresh = true;
            } else if (trialState === "restore-failed") {
                error = result.message || "The network trial could not be restored.";
                _awaitingTrialEnd = false;
                ticket = "";
                secondsLeft = 0;
                shouldRefresh = true;
            }
        } else if (completedAction === "keep" && result.state === "kept") {
            _awaitingTrialEnd = false;
            error = "";
            ticket = "";
            secondsLeft = 0;
            trialState = "kept";
        } else if (completedAction === "revert" && result.state === "restoring") {
            trialState = "restoring";
            secondsLeft = 0;
        }
        if (completedAction === "add-wifi" || completedAction === "activate" ||
                completedAction === "forget" || completedAction === "keep" ||
                completedAction === "revert" || (completedAction === "save" && !result.ticket))
            shouldRefresh = true;
        finished(completedAction, result);
        _startPendingUser();
        if (trialNow)
            _start("trial", {}, true, false);
        else if (shouldRefresh)
            _start("list", {}, true, false);
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.ticket.length > 0 || root._awaitingTrialEnd
        onTriggered: root._start("trial", {}, root._awaitingTrialEnd, false)
    }

    Process {
        id: worker
        stdout: StdioCollector {
            onStreamFinished: { root._output = text; root._finish(); }
        }
        onStarted: {
            write(root.pendingInput);
            root.pendingInput = "";
            stdinEnabled = false;
        }
        onExited: code => {
            root.pendingInput = "";
            root._exit = code;
            root._finish();
        }
    }

    Component.onCompleted: _start("trial", {}, false, false)
}
