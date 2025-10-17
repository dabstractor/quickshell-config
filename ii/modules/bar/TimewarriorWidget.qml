import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Item {
    id: root

    implicitWidth: content.implicitWidth
    implicitHeight: Appearance.sizes.baseBarHeight

    // Global shortcuts
    GlobalShortcut {
        name: "timewarriorStartOrStop"
        description: "Start timer or stop current timer"

        onPressed: {
            if (TimewarriorService.timerActive) {
                TimewarriorService.stopTimer();
            } else {
                inputPopup.open();
            }
        }
    }

    GlobalShortcut {
        name: "timewarriorOpenInput"
        description: "Open timer input dialog"

        onPressed: {
            inputPopup.open();
        }
    }

    GlobalShortcut {
        name: "timewarriorEditTags"
        description: "Edit tags on current timer"

        onPressed: {
            if (TimewarriorService.timerActive) {
                tagEditPopup.open();
            }
        }
    }

    // IPC handler for command line access
    IpcHandler {
        target: "timewarrior"

        function startOrStop(): void {
            if (TimewarriorService.timerActive) {
                TimewarriorService.stopTimer();
            } else {
                inputPopup.open();
            }
        }

        function openInput(): void {
            inputPopup.open();
        }

        function editTags(): void {
            if (!TimewarriorService.timerActive) {
                console.warn("[TimewarriorWidget] Cannot edit tags: no active timer");
                return;
            }

            tagEditPopup.open();
        }
    }

    // Input popup window (like a sidebar)
    Scope {
        PanelWindow {
            id: inputPopup
            visible: false
            width: 500
            height: 60
            color: "transparent"

            exclusiveZone: 0
            WlrLayershell.namespace: "quickshell:timewarriorInput"

            property var targetScreen: root.QsWindow?.window?.screen

            anchors {
                left: true
                top: true
            }

            margins {
                left: (targetScreen?.width ?? 1920) / 2 - width / 2
                top: (targetScreen?.height ?? 1080) / 2 - height / 2
            }

            function open() {
                inputPopup.visible = true;
            }

            function close() {
                inputPopup.visible = false;
            }

            HyprlandFocusGrab {
                id: focusGrab
                windows: [ inputPopup ]
                active: inputPopup.visible
                onCleared: () => {
                    if (!active) inputPopup.close();
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 5
                color: Appearance.colors.colLayer2
                radius: Appearance.rounding.full
                border.color: Appearance.colors.colOutlineVariant
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    TextField {
                        id: tagsInput
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        text: TimewarriorService.lastUsedTags.length > 0
                            ? TimewarriorService.lastUsedTags.join(' ')
                            : ""
                        placeholderText: "Timer tags..."
                        background: Item {}

                        Material.theme: Material.System
                        Material.accent: Appearance.m3colors.m3primary
                        Material.primary: Appearance.m3colors.m3primary
                        Material.foreground: Appearance.m3colors.m3onSurface

                        font {
                            family: Appearance.font.family.main
                            pixelSize: Appearance.font.pixelSize.normal
                        }

                        color: Appearance.colors.colOnLayer2
                        selectedTextColor: Appearance.m3colors.m3onSecondaryContainer
                        selectionColor: Appearance.colors.colSecondaryContainer
                        placeholderTextColor: Appearance.m3colors.m3outline

                        Keys.onReturnPressed: startTimerAction()
                        Keys.onEnterPressed: startTimerAction()
                        Keys.onEscapePressed: inputPopup.close()

                        function startTimerAction() {
                            if (text.trim().length > 0) {
                                const tags = text.trim().split(/\s+/);
                                TimewarriorService.startTimer(tags);
                                text = "";
                                inputPopup.close();
                            }
                        }
                    }

                    // Cancel button
                    RippleButton {
                        implicitWidth: 36
                        implicitHeight: 36

                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colLayer3
                        colBackgroundHover: Appearance.colors.colLayer3Hover
                        colRipple: Appearance.colors.colLayer3Active

                        onPressed: {
                            inputPopup.close();
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: Appearance.font.pixelSize.large
                            color: Appearance.colors.colOnLayer2
                        }
                    }

                    // Start button
                    RippleButton {
                        implicitWidth: 36
                        implicitHeight: 36

                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colPrimaryContainer
                        colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                        colRipple: Appearance.colors.colPrimaryContainerActive

                        onPressed: {
                            tagsInput.startTimerAction();
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "play_arrow"
                            iconSize: Appearance.font.pixelSize.large
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                    }
                }
            }

            onVisibleChanged: {
                if (visible) {
                    // Reset text to last used tags when opening
                    if (TimewarriorService.lastUsedTags.length > 0) {
                        tagsInput.text = TimewarriorService.lastUsedTags.join(' ');
                    }
                    tagsInput.forceActiveFocus();
                    tagsInput.selectAll();
                }
            }
        }

        // Tag edit popup window
        Scope {
            PanelWindow {
                id: tagEditPopup
                visible: false
                width: 500
                height: validationError.visible ? 85 : 60
                color: "transparent"

                Behavior on height {
                    NumberAnimation {
                        duration: Appearance.animation.elementMoveFast.duration
                        easing.type: Appearance.animation.elementMoveFast.type
                    }
                }

                exclusiveZone: 0
                WlrLayershell.namespace: "quickshell:timewarriorTagEdit"

                property var targetScreen: root.QsWindow?.window?.screen

                anchors {
                    left: true
                    top: true
                }

                margins {
                    left: (targetScreen?.width ?? 1920) / 2 - width / 2
                    top: (targetScreen?.height ?? 1080) / 2 - height / 2 + 80 // Offset below input popup
                }

                function open() {
                    tagEditPopup.visible = true;
                }

                function close() {
                    tagEditPopup.visible = false;
                }

                HyprlandFocusGrab {
                    id: tagEditFocusGrab
                    windows: [ tagEditPopup ]
                    active: tagEditPopup.visible
                    onCleared: () => {
                        if (!active) tagEditPopup.close();
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 5
                    color: Appearance.colors.colLayer2
                    radius: Appearance.rounding.full
                    border.color: Appearance.colors.colOutlineVariant
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 8

                        TextField {
                            id: tagEditInput
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            text: TimewarriorService.currentTags.join(' ')
                            placeholderText: "edit current tags..."
                            background: Item {}

                            Material.theme: Material.System
                            Material.accent: Appearance.m3colors.m3primary
                            Material.primary: Appearance.m3colors.m3primary
                            Material.foreground: Appearance.m3colors.m3onSurface

                            font {
                                family: Appearance.font.family.main
                                pixelSize: Appearance.font.pixelSize.normal
                            }

                            color: Appearance.colors.colOnLayer2
                            selectedTextColor: Appearance.m3colors.m3onSecondaryContainer
                            selectionColor: Appearance.colors.colSecondaryContainer
                            placeholderTextColor: Appearance.m3colors.m3outline

                            Keys.onReturnPressed: updateTagsAction()
                            Keys.onEnterPressed: updateTagsAction()
                            Keys.onEscapePressed: tagEditPopup.close()

                            function updateTagsAction() {
                                if (text.trim().length > 0) {
                                    const validation = TimewarriorService.validateTags(text);
                                    if (validation.isValid) {
                                        const timerId = TimewarriorService.getCurrentTimerId();
                                        TimewarriorService.modifyTimerTags(timerId, validation.tags);
                                        tagEditPopup.close();
                                    } else {
                                        // Show validation error
                                        validationError.text = validation.errors.join('; ');
                                        validationError.visible = true;
                                    }
                                }
                            }

                            onTextChanged: {
                                validationError.visible = false;
                            }
                        }

                        // Cancel button
                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36

                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colLayer3
                            colBackgroundHover: Appearance.colors.colLayer3Hover
                            colRipple: Appearance.colors.colLayer3Active

                            onPressed: {
                                tagEditPopup.close();
                            }

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: Appearance.font.pixelSize.large
                                color: Appearance.colors.colOnLayer2
                            }
                        }

                        // Save button
                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36

                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colPrimaryContainer
                            colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                            colRipple: Appearance.colors.colPrimaryContainerActive

                            onPressed: {
                                tagEditInput.updateTagsAction();
                            }

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "save"
                                iconSize: Appearance.font.pixelSize.large
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }
                    }

                    // Validation error display
                    Text {
                        id: validationError
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.margins: 8
                        visible: false

                        color: Appearance.colors.colError
                        font.family: Appearance.font.family.main
                        font.pixelSize: Appearance.font.pixelSize.small
                        wrapMode: Text.WordWrap
                    }
                }

                onVisibleChanged: {
                    if (visible) {
                        tagEditInput.text = TimewarriorService.currentTags.join(' ');
                        tagEditInput.forceActiveFocus();
                        tagEditInput.selectAll();
                    }
                }
            }
        }
    }

    // Main content switcher
    Item {
        id: content
        anchors.fill: parent

        // Idle state: Button to open input popup
        Loader {
            id: idleLoader
            anchors.fill: parent
            active: !TimewarriorService.timerActive && TimewarriorService.timewAvailable
            visible: active

            sourceComponent: Component {
                RippleButton {
                    anchors.fill: parent
                    implicitWidth: 120
                    implicitHeight: Appearance.sizes.baseBarHeight - 8

                    buttonRadius: Appearance.rounding.small
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer1Hover
                    colRipple: Appearance.colors.colLayer1Active

                    onPressed: {
                        inputPopup.open();
                    }

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 8

                        MaterialSymbol {
                            text: "timer"
                            iconSize: Appearance.font.pixelSize.large
                            color: Appearance.colors.colOnLayer1
                        }

                        Text {
                            text: "Start"
                            color: Appearance.colors.colOnLayer1
                            font.family: Appearance.font.family.main
                            font.pixelSize: Appearance.font.pixelSize.normal
                        }
                    }
                }
            }
        }

        // Active state: Timer display
        Loader {
            id: activeLoader
            anchors.fill: parent
            active: TimewarriorService.timerActive
            visible: active

            sourceComponent: Component {
                MouseArea {
                    id: timerMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor

                    onClicked: {
                        TimewarriorService.stopTimer();
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: timerMouseArea.containsMouse
                            ? Appearance.colors.colPrimaryHover
                            : Appearance.colors.colPrimary
                        radius: Appearance.rounding.small

                        Behavior on color {
                            ColorAnimation {
                                duration: Appearance.animation.elementMoveFast.duration
                                easing.type: Appearance.animation.elementMoveFast.type
                                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 8

                            StyledText {
                                id: elapsedText
                                Layout.alignment: Qt.AlignVCenter
                                font.pixelSize: Appearance.font.pixelSize.large
                                font.weight: Font.Medium
                                font.family: Appearance.font.family.monospace
                                color: Appearance.colors.colOnPrimary
                                text: TimewarriorService.formatElapsedTime(TimewarriorService.elapsedSeconds)
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignVCenter
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnPrimary
                                text: TimewarriorService.currentTags.join(' ')
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            RippleButton {
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: 24
                                implicitHeight: 24

                                buttonRadius: Appearance.rounding.full
                                colBackground: "transparent"
                                colBackgroundHover: Appearance.colors.colPrimaryHover
                                colRipple: Appearance.colors.colPrimaryActive
                                visible: timerMouseArea.containsMouse

                                onPressed: {
                                    tagEditPopup.open();
                                }

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "edit"
                                    iconSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnPrimary
                                }
                            }

                            MaterialSymbol {
                                Layout.alignment: Qt.AlignVCenter
                                text: "schedule"
                                iconSize: Appearance.font.pixelSize.normal
                                color: Appearance.colors.colOnPrimary
                                opacity: timerMouseArea.containsMouse ? 1.0 : 0.7

                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Appearance.animation.elementMoveFast.duration
                                        easing.type: Appearance.animation.elementMoveFast.type
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Error state: Timewarrior not found
        Loader {
            id: errorLoader
            anchors.fill: parent
            active: !TimewarriorService.timewAvailable
            visible: active

            sourceComponent: Component {
                RowLayout {
                    anchors.fill: parent
                    spacing: 6

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignVCenter
                        text: "warning"
                        iconSize: Appearance.font.pixelSize.large
                        color: Appearance.colors.colError
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignVCenter
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colError
                        text: "Timewarrior not found"
                    }
                }
            }
        }
    }

    // Connections to TimewarriorService for tag update feedback
    Connections {
        target: TimewarriorService

        function onTagsUpdated(oldTags, newTags) {
            console.info(`[TimewarriorWidget] Tags updated: "${oldTags.join(' ')}" -> "${newTags.join(' ')}"`);
        }

        function onTagUpdateFailed(error) {
            console.warn(`[TimewarriorWidget] Tag update failed: ${error}`);
        }
    }
}
