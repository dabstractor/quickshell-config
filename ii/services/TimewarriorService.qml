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

    // Tag editing properties
    property string currentTimerId: ""
    property var tagHistory: []
    signal tagsUpdated(var oldTags, var newTags)
    signal tagUpdateFailed(string error)

    // Parse timew export JSON to detect active timer
    function parseTimerState(jsonText) {
        if (!jsonText || jsonText.trim().length === 0) {
            root.timerActive = false;
            root.currentTags = [];
            root.elapsedSeconds = 0;
            root.currentTimerId = "";
            return;
        }

        try {
            // timew export returns a JSON array
            const entries = JSON.parse(jsonText);

            if (!Array.isArray(entries) || entries.length === 0) {
                root.timerActive = false;
                root.currentTags = [];
                root.elapsedSeconds = 0;
                root.currentTimerId = "";
                return;
            }

            // Get the last entry (most recent - @1)
            const entry = entries[entries.length - 1];

            // If no "end" field, timer is active
            if (!entry.end) {
                root.timerActive = true;
                root.currentTags = entry.tags || [];
                root.startTime = entry.start || "";
                root.currentTimerId = entry.id || "";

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
                root.currentTimerId = "";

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

    // Get active timer information
    function getActiveTimer() {
        if (!root.timerActive) {
            return {
                active: false,
                timerId: null,
                tags: [],
                startTime: null,
                elapsedSeconds: 0
            };
        }

        return {
            active: true,
            timerId: root.currentTimerId,
            tags: [...root.currentTags],
            startTime: root.startTime,
            elapsedSeconds: root.elapsedSeconds
        };
    }

    // Get current timer ID
    function getCurrentTimerId() {
        return root.currentTimerId;
    }

    // Validate tag input string
    function validateTags(tagString) {
        if (!tagString || typeof tagString !== 'string') {
            return {
                isValid: false,
                errors: ['Invalid tag input: must be a non-empty string'],
                tags: []
            };
        }

        // Parse tags using same logic as input parsing
        const tags = parseTagInput(tagString);

        if (tags.length === 0) {
            return {
                isValid: false,
                errors: ['No valid tags found'],
                tags: []
            };
        }

        // Validate individual tags
        const errors = [];
        const validTagPattern = /^[^\s\n\r\t]+$/;

        for (let i = 0; i < tags.length; i++) {
            const tag = tags[i];

            if (!tag || tag.length === 0) {
                errors.push(`Tag ${i + 1}: Empty tag not allowed`);
                continue;
            }

            if (tag.length > 128) {
                errors.push(`Tag ${i + 1}: Tag too long (max 128 characters)`);
            }

            // Prevent shell injection by checking for dangerous characters
            if (/[;&|`$(){}[\]]/.test(tag)) {
                errors.push(`Tag ${i + 1}: Contains potentially dangerous characters`);
                continue;
            }

            if (!validTagPattern.test(tag)) {
                errors.push(`Tag ${i + 1}: Invalid characters - tags cannot contain whitespace`);
            }
        }

        return {
            isValid: errors.length === 0,
            errors: errors,
            tags: tags
        };
    }

    // Parse tag input (handle various separators)
    function parseTagInput(input) {
        if (!input || input.trim().length === 0) {
            return [];
        }

        // Handle various separators: spaces, commas, semicolons
        const separators = [/\s+/, /,/, /;/];
        let tags = [input];

        for (let separator of separators) {
            let newTags = [];
            for (let tag of tags) {
                newTags = newTags.concat(tag.split(separator));
            }
            tags = newTags;
        }

        // Filter out empty strings and trim whitespace
        return tags.filter(tag => tag && tag.trim().length > 0)
                  .map(tag => tag.trim());
    }

    // Modify timer tags
    function modifyTimerTags(timerId, newTags) {
        if (!root.timerActive) {
            const error = "No active timer to modify";
            console.error(`[TimewarriorService] ${error}`);
            root.tagUpdateFailed(error);
            return false;
        }

        if (!timerId || timerId.trim().length === 0) {
            const error = "Invalid timer ID";
            console.error(`[TimewarriorService] ${error}`);
            root.tagUpdateFailed(error);
            return false;
        }

        if (!newTags || !Array.isArray(newTags) || newTags.length === 0) {
            const error = "Invalid new tags array";
            console.error(`[TimewarriorService] ${error}`);
            root.tagUpdateFailed(error);
            return false;
        }

        // Sanitize tags - filter out empty or invalid tags
        const validTags = newTags.filter(tag => tag && tag.trim().length > 0);
        if (validTags.length === 0) {
            const error = "No valid tags provided";
            console.error(`[TimewarriorService] ${error}`);
            root.tagUpdateFailed(error);
            return false;
        }

        // Store old tags for signal emission
        const oldTags = [...root.currentTags];

        // Update tag history
        root.updateTagHistory(validTags);

        // Execute timew retag command to replace all tags on active timer
        // When there's an active timer, timew operates on it by default, no ID needed
        const command = `timew retag ${validTags.join(' ')}`;
        console.info(`[TimewarriorService] Replacing timer tags: ${command}`);

        tagModifyProcess.command[2] = command;
        tagModifyProcess.timerId = timerId;
        tagModifyProcess.oldTags = oldTags;
        tagModifyProcess.newTags = validTags;
        tagModifyProcess.running = true;

        return true;
    }

    // Update tag history for autocomplete
    function updateTagHistory(newTags) {
        for (let tag of newTags) {
            if (!root.tagHistory.includes(tag)) {
                root.tagHistory.push(tag);
            }
        }

        // Keep history size manageable (last 100 tags)
        if (root.tagHistory.length > 100) {
            root.tagHistory = root.tagHistory.slice(-100);
        }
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

    // Process to modify timer tags
    Process {
        id: tagModifyProcess
        command: ["bash", "-c", ""]
        property string timerId: ""
        property var oldTags: []
        property var newTags: []

        stdout: StdioCollector {
            onStreamFinished: {
                console.info("[TimewarriorService] Timer tags modified successfully");

                // Emit success signal
                root.tagsUpdated(tagModifyProcess.oldTags, tagModifyProcess.newTags);

                // Trigger immediate state refresh to get updated timer info
                root.refreshState();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0) {
                    console.error(`[TimewarriorService] Tag modification error: ${text}`);

                    // Extract common error patterns and provide user-friendly messages
                    let userError = text;
                    if (text.includes("does not exist")) {
                        userError = "Timer not found - it may have been stopped";
                    } else if (text.includes("No active timer")) {
                        userError = "No active timer found";
                    } else if (text.includes("Invalid")) {
                        userError = "Invalid timer ID or tags";
                    }

                    root.tagUpdateFailed(userError);
                }
            }
        }
    }
}
