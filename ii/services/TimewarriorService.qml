pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import QtQuick

import qs.modules.common

Singleton {
    id: root

    // Timer state properties
    property bool timerActive: false
    property var currentTags: []
    property int elapsedSeconds: 0
    property var lastUsedTags: []
    property var weekTags: []
    property string startTime: ""

    // Error handling
    property bool timewAvailable: true
    property string errorMessage: ""

    // Parse timew export JSON to detect active timer
    function parseTimerState(jsonText) {
        if (!jsonText || jsonText.trim().length === 0) {
            root.timerActive = false;
            root.currentTags = [];
            root.elapsedSeconds = 0;
            return;
        }

        try {
            // timew export returns a JSON array
            const entries = JSON.parse(jsonText);

            if (!Array.isArray(entries) || entries.length === 0) {
                root.timerActive = false;
                root.currentTags = [];
                root.elapsedSeconds = 0;
                return;
            }

            // Get the last entry (most recent - @1)
            const entry = entries[entries.length - 1];

            // If no "end" field, timer is active
            if (!entry.end) {
                root.timerActive = true;
                root.currentTags = entry.tags || [];
                root.startTime = entry.start || "";

                // Calculate elapsed time from start time
                if (entry.start) {
                    const startDate = parseTimewDate(entry.start);
                    const now = new Date();
                    root.elapsedSeconds = Math.floor((now - startDate) / 1000);
                } else {
                    root.elapsedSeconds = 0;
                }
            } else {
                // Timer is not active
                root.timerActive = false;
                root.currentTags = [];
                root.elapsedSeconds = 0;

                // Populate lastUsedTags with the most recent entry's tags (@1)
                if (entry.tags && entry.tags.length > 0) {
                    root.lastUsedTags = entry.tags;
                }
            }
        } catch (e) {
            console.error(`[TimewarriorService] Failed to parse timer state: ${e.message}`);
            root.timerActive = false;
            root.currentTags = [];
            root.elapsedSeconds = 0;
        }
    }

    // Parse Timewarrior ISO 8601 date format: YYYYMMDDTHHMMSSZ
    function parseTimewDate(dateStr) {
        // Format: 20240115T090000Z
        const year = parseInt(dateStr.substr(0, 4));
        const month = parseInt(dateStr.substr(4, 2)) - 1; // JS months are 0-based
        const day = parseInt(dateStr.substr(6, 2));
        const hour = parseInt(dateStr.substr(9, 2));
        const minute = parseInt(dateStr.substr(11, 2));
        const second = parseInt(dateStr.substr(13, 2));

        return new Date(Date.UTC(year, month, day, hour, minute, second));
    }

    // Parse week tags from timew export :week
    function parseWeekTags(jsonText) {
        if (!jsonText || jsonText.trim().length === 0) {
            root.weekTags = [];
            return;
        }

        try {
            // timew export returns a JSON array
            const entries = JSON.parse(jsonText);

            if (!Array.isArray(entries)) {
                root.weekTags = [];
                return;
            }

            const tagsSet = new Set();

            for (let i = 0; i < entries.length; i++) {
                const entry = entries[i];
                if (entry.tags && Array.isArray(entry.tags)) {
                    entry.tags.forEach(tag => tagsSet.add(tag));
                }
            }

            // Convert Set to Array
            root.weekTags = Array.from(tagsSet).sort();
        } catch (e) {
            console.error(`[TimewarriorService] Failed to parse week tags: ${e.message}`);
            root.weekTags = [];
        }
    }

    // Format elapsed time as HH:MM:SS
    function formatElapsedTime(seconds) {
        const hours = Math.floor(seconds / 3600);
        const minutes = Math.floor((seconds % 3600) / 60);
        const secs = seconds % 60;

        return `${String(hours).padStart(2, '0')}:${String(minutes).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
    }

    // Start a timer with the given tags
    function startTimer(tags) {
        if (!tags || tags.length === 0) {
            console.warn("[TimewarriorService] Cannot start timer without tags");
            return;
        }

        // Filter out empty tags
        const validTags = tags.filter(tag => tag && tag.trim().length > 0);
        if (validTags.length === 0) {
            console.warn("[TimewarriorService] Cannot start timer without valid tags");
            return;
        }

        const command = `timew start ${validTags.join(' ')}`;
        console.info(`[TimewarriorService] Starting timer: ${command}`);

        startProcess.command[2] = command;
        startProcess.running = true;
    }

    // Stop the current timer
    function stopTimer() {
        if (!root.timerActive) {
            console.info("[TimewarriorService] No active timer to stop");
            return;
        }

        // Save current tags to lastUsedTags before stopping
        root.lastUsedTags = [...root.currentTags];

        console.info("[TimewarriorService] Stopping timer");
        stopProcess.running = true;
    }

    // Refresh timer state (called after start/stop)
    function refreshState() {
        statePollerProcess.running = true;
    }

    // Check if timew binary exists
    Component.onCompleted: {
        checkTimewProcess.running = true;
    }

    // Process to check if timew exists
    Process {
        id: checkTimewProcess
        command: ["bash", "-c", "command -v timew"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0) {
                    root.timewAvailable = true;
                    console.info("[TimewarriorService] Timewarrior binary found");
                    // Initial state poll
                    root.refreshState();
                    // Initial week tags fetch
                    weekTagsProcess.running = true;
                } else {
                    root.timewAvailable = false;
                    root.errorMessage = "Timewarrior not found";
                    console.error("[TimewarriorService] Timewarrior binary not found");
                }
            }
        }
    }

    // Process to poll timer state
    Process {
        id: statePollerProcess
        command: ["timew", "export"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.parseTimerState(text);
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0) {
                    console.error(`[TimewarriorService] Timer state error: ${text}`);
                }
            }
        }
    }

    // Timer to poll state every 2 seconds
    Timer {
        id: statePoller
        running: root.timewAvailable
        repeat: true
        interval: 2000
        triggeredOnStart: false
        onTriggered: root.refreshState()
    }

    // Timer to increment elapsed seconds (only when active)
    Timer {
        id: elapsedTimer
        running: root.timerActive
        repeat: true
        interval: 1000
        onTriggered: {
            if (root.timerActive) {
                root.elapsedSeconds += 1;
            }
        }
    }

    // Process to fetch week tags
    Process {
        id: weekTagsProcess
        command: ["timew", "export", ":week"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.parseWeekTags(text);
                console.info(`[TimewarriorService] Week tags updated: ${root.weekTags.length} unique tags`);
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0) {
                    console.error(`[TimewarriorService] Week tags error: ${text}`);
                }
            }
        }
    }

    // Timer to refresh week tags every 5 minutes
    Timer {
        id: weekTagsRefreshTimer
        running: root.timewAvailable
        repeat: true
        interval: 300000 // 5 minutes
        triggeredOnStart: false
        onTriggered: weekTagsProcess.running = true
    }

    // Process to start timer
    Process {
        id: startProcess
        command: ["bash", "-c", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                console.info("[TimewarriorService] Timer started");
                // Trigger immediate state refresh
                root.refreshState();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0) {
                    console.error(`[TimewarriorService] Start error: ${text}`);
                }
            }
        }
    }

    // Process to stop timer
    Process {
        id: stopProcess
        command: ["timew", "stop"]
        stdout: StdioCollector {
            onStreamFinished: {
                console.info("[TimewarriorService] Timer stopped");
                // Trigger immediate state refresh
                root.refreshState();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0) {
                    console.error(`[TimewarriorService] Stop error: ${text}`);
                }
            }
        }
    }
}
