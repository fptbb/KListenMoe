import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtMultimedia
import QtWebSockets
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

import "../code/totp.js" as TOTP

PlasmoidItem {
    id: root

    property string currentStation: Plasmoid.configuration.station || "jpop"
    property string streamUrl: currentStation === "kpop" ? "https://listen.moe/kpop/stream" : "https://listen.moe/stream"
    property string wsUrl: currentStation === "kpop" ? "wss://listen.moe/kpop/gateway_v2" : "wss://listen.moe/gateway_v2"

    property int currentSongId: 0
    property string currentTitle: i18n("Waiting for track info...")
    property string currentArtist: ""
    property string currentSourceInfo: ""
    property string currentCoverUrl: ""
    property bool currentIsFavorited: false
    
    property double songEndTimeMs: 0
    property int songDuration: 0
    property int songElapsed: 0

    property bool isPlaying: player.playbackState === MediaPlayer.PlayingState
    property bool showHistory: false
    property var trackNotification: null
    
    // Global Feedback System
    property string feedbackText: ""
    property bool showFeedback: false

    toolTipMainText: currentStation === "kpop" ? "LISTEN.moe (K-Pop)" : "LISTEN.moe (J-Pop)"
    toolTipSubText: isPlaying ? (currentArtist ? (currentArtist + " - " + currentTitle) : currentTitle) : i18n("Stopped")

    ListModel { id: historyModel }
    TextEdit { id: clipboardHelper; visible: false }

    Component.onCompleted: {
        try {
            root.trackNotification = Qt.createQmlObject(
                'import QtQuick; import org.kde.knotifications; Notification { eventId: "notification"; title: "LISTEN.moe"; iconName: "media-playback-start" }',
                root, "DynamicNotification"
            );
        } catch (e) {
            console.warn("KListenMoe: org.kde.knotifications is not installed.");
        }
        
        if (Plasmoid.configuration.authMode == 1 && Plasmoid.configuration.jwtToken.trim() === "") {
            root.performAutoLogin();
        }
    }
    
    Connections {
        target: Plasmoid.configuration
        function onAuthModeChanged() {
            if (Plasmoid.configuration.authMode == 1 && Plasmoid.configuration.jwtToken.trim() === "") {
                root.performAutoLogin();
            }
        }
    }

    Timer { 
        id: feedbackTimer; 
        interval: 2000; 
        repeat: false; 
        onTriggered: root.showFeedback = false 
    }
    
    Timer { id: progressTimer; interval: 1000; repeat: true; running: root.isPlaying && root.songDuration > 0; onTriggered: root.updateProgress() }

    function showMessage(msg, duration) {
        root.feedbackText = msg;
        root.showFeedback = true;
        feedbackTimer.interval = duration || 2500;
        feedbackTimer.restart();
    }

    // --- AUTO LOGIN BACKGROUND LOGIC ---
    function performAutoLogin(callback) {
        if (Plasmoid.configuration.authMode != 1) return;
        
        var user = Plasmoid.configuration.username.trim();
        var pass = Plasmoid.configuration.password;
        
        if (!user || !pass) {
            showMessage(i18n("AutoLogin Failed: Missing Username/Password"), 4000);
            if (callback) callback(false);
            return;
        }

        showMessage(i18n("Logging in..."), 4000);

        var xhr = new XMLHttpRequest();
        xhr.open("POST", "https://listen.moe/graphql");
        xhr.setRequestHeader("Content-Type", "application/json");

        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status === 200) {
                    var resp = JSON.parse(xhr.responseText);
                    
                    if (resp.errors && resp.errors.length > 0) {
                        showMessage(i18n("Login Error: ") + resp.errors[0].message, 5000);
                        if (callback) callback(false);
                        return;
                    }
                    
                    var loginData = resp.data && resp.data.login;
                    if (loginData) {
                        if (loginData.mfa) {
                            var secret = Plasmoid.configuration.mfaSecret.trim();
                            if (secret) {
                                var mfaCode = TOTP.generate(secret);
                                root.performMfaLogin(loginData.token, mfaCode, callback);
                            } else {
                                showMessage(i18n("Login Failed: 2FA Secret required!"), 5000);
                                if (callback) callback(false);
                            }
                        } else if (loginData.token) {
                            Plasmoid.configuration.jwtToken = loginData.token;
                            showMessage(i18n("Login Successful!"), 2000);
                            if (callback) callback(true);
                        }
                    } else {
                        showMessage(i18n("Login Error: No data returned"), 4000);
                        if (callback) callback(false);
                    }
                } else {
                    showMessage(i18n("Login HTTP Error: ") + xhr.status, 4000);
                    if (callback) callback(false);
                }
            }
        }
        var payload = {
            operationName: "login",
            query: "mutation login($username: String!, $password: String!) { login(username: $username, password: $password) { token mfa } }",
            variables: { username: user, password: pass }
        };
        xhr.send(JSON.stringify(payload));
    }

    function performMfaLogin(tempToken, mfaCode, callback) {
        showMessage(i18n("Verifying 2FA..."), 4000);
        
        var xhr = new XMLHttpRequest();
        xhr.open("POST", "https://listen.moe/graphql");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.setRequestHeader("Authorization", "Bearer " + tempToken);

        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status === 200) {
                    var resp = JSON.parse(xhr.responseText);
                    if (resp.errors && resp.errors.length > 0) {
                        showMessage(i18n("2FA Error: ") + resp.errors[0].message, 5000);
                        if (callback) callback(false);
                        return;
                    }
                    var token = resp.data && resp.data.loginMFA && resp.data.loginMFA.token;
                    if (token) {
                        Plasmoid.configuration.jwtToken = token;
                        showMessage(i18n("Login Successful!"), 2000);
                        if (callback) callback(true);
                    } else {
                        showMessage(i18n("2FA Error: No token returned"), 4000);
                        if (callback) callback(false);
                    }
                } else {
                    showMessage(i18n("2FA HTTP Error: ") + xhr.status, 4000);
                    if (callback) callback(false);
                }
            }
        }
        var payload = {
            operationName: "loginMFA",
            query: "mutation loginMFA($token: String!) { loginMFA(token: $token) { token } }",
            variables: { token: mfaCode }
        };
        xhr.send(JSON.stringify(payload));
    }

    // --- GRAPHQL API REQUESTS ---
    function toggleFavorite(songId, isRetry) {
        var token = Plasmoid.configuration.jwtToken.trim();
        var isAuto = Plasmoid.configuration.authMode === 1;

        if (!token && isAuto && !isRetry) {
            performAutoLogin(function(success) { 
                if (success) root.toggleFavorite(songId, true); 
            });
            return;
        } else if (!token) { 
            showMessage(i18n("Not logged in. Check settings."), 4000);
            return; 
        }

        var xhr = new XMLHttpRequest();
        xhr.open("POST", "https://listen.moe/graphql");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.setRequestHeader("Authorization", "Bearer " + token);

        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status === 200) {
                    var response = JSON.parse(xhr.responseText);
                    if (response.errors && response.errors.length > 0) {
                        var isAuthError = response.errors.some(e => e.message.toLowerCase().indexOf("unauthorized") !== -1 || e.message.toLowerCase().indexOf("unauthenticated") !== -1);
                        if (isAuthError && isAuto && !isRetry) {
                            performAutoLogin(function(success) { 
                                if (success) root.toggleFavorite(songId, true); 
                            });
                        } else {
                            showMessage(i18n("API Error: ") + response.errors[0].message, 5000);
                        }
                    } else {
                        if (songId === root.currentSongId) root.currentIsFavorited = !root.currentIsFavorited;
                        showMessage(root.currentIsFavorited ? i18n("Added to Favorites!") : i18n("Removed from Favorites"));
                    }
                } else if (xhr.status === 401 || xhr.status === 403) {
                     if (isAuto && !isRetry) {
                        performAutoLogin(function(success) { 
                            if (success) root.toggleFavorite(songId, true); 
                        });
                     } else {
                         showMessage(i18n("Token Expired. Check settings."), 4000);
                     }
                } else {
                     showMessage(i18n("HTTP Error: ") + xhr.status, 4000);
                }
            }
        }
        
        var payload = {
            operationName: "favoriteSong",
            query: "mutation favoriteSong($id: Int!) { favoriteSong(id: $id) { id } }",
            variables: { id: songId }
        };
        xhr.send(JSON.stringify(payload));
    }

    function checkFavorite(songId, isRetry) {
        var token = Plasmoid.configuration.jwtToken.trim();
        var isAuto = Plasmoid.configuration.authMode === 1;

        if (!token && isAuto && !isRetry) {
            performAutoLogin(function(success) { 
                if (success) root.checkFavorite(songId, true); 
            });
            return;
        } else if (!token) { 
            root.currentIsFavorited = false;
            return; 
        }

        var xhr = new XMLHttpRequest();
        xhr.open("POST", "https://listen.moe/graphql");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.setRequestHeader("Authorization", "Bearer " + token);

        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status === 200) {
                    var response = JSON.parse(xhr.responseText);
                    if (response.errors) {
                        var isAuthError = response.errors.some(e => e.message.toLowerCase().indexOf("unauthorized") !== -1 || e.message.toLowerCase().indexOf("unauthenticated") !== -1);
                        if (isAuthError && isAuto && !isRetry) {
                            performAutoLogin(function(success) { 
                                if (success) root.checkFavorite(songId, true); 
                            });
                        }
                    } else if (response.data && response.data.checkFavorite) {
                        root.currentIsFavorited = response.data.checkFavorite.indexOf(songId) !== -1;
                    }
                }
            }
        }
        
        var payload = {
            operationName: "checkFavorite",
            query: "query checkFavorite($songs: [Int!]!) { checkFavorite(songs: $songs) }",
            variables: { songs: [songId] }
        };
        xhr.send(JSON.stringify(payload));
    }

    // --- METADATA AND HELPERS ---
    function getPreferredName(item) {
        if (!item) return "";
        var romaji = item.nameRomaji || item.titleRomaji || "";
        var nativeName = item.name || item.title || "";
        return Plasmoid.configuration.preferRomaji ? (romaji ? romaji : nativeName) : (nativeName ? nativeName : romaji);
    }

    function extractSongData(song) {
        var t = getPreferredName(song) || i18n("Unknown Title");
        var artistArr = [];
        if (song.artists && song.artists.length > 0) {
            for (var i = 0; i < song.artists.length; i++) {
                var aName = getPreferredName(song.artists[i]);
                if (aName) artistArr.push(aName);
            }
        }
        var a = artistArr.join(", ");
        var src = "";
        if (Plasmoid.configuration.showExtraMetadata) {
            if (song.sources && song.sources.length > 0) src = getPreferredName(song.sources[0]);
            else if (song.albums && song.albums.length > 0) src = getPreferredName(song.albums[0]);
        }
        return { id: song.id || 0, title: t, artist: a, source: src, text: (a ? (a + " - " + t) : t) };
    }

    function parseTime(timeStr) {
        if (!timeStr) return 0;
        var str = String(timeStr).trim();
        var cleaned = str.replace(/(\.\d{3})\d+/, "$1");
        if (!cleaned.endsWith("Z") && !cleaned.match(/[+-]\d{2}:?\d{2}$/)) cleaned += "Z";
        var parsed = Date.parse(cleaned);
        if (!isNaN(parsed)) return parsed;

        var match = cleaned.match(/^(\d{4})[-/](\d{1,2})[-/](\d{1,2})[T\s](\d{1,2}):(\d{1,2}):(\d{1,2})(?:\.(\d+))?/);
        if (match) {
            var year = parseInt(match[1], 10), month = parseInt(match[2], 10) - 1, day = parseInt(match[3], 10);
            var hour = parseInt(match[4], 10), min = parseInt(match[5], 10), sec = parseInt(match[6], 10);
            var msStr = match[7] ? match[7] : "0";
            return new Date.UTC(year, month, day, hour, min, sec, parseInt((msStr + "000").substring(0, 3), 10));
        }
        return 0;
    }

    function updateProgress() {
        if (root.songDuration > 0 && root.songEndTimeMs > 0) {
            var remainingSec = (root.songEndTimeMs - Date.now()) / 1000;
            var elapsedSec = Math.floor(root.songDuration - remainingSec);
            root.songElapsed = Math.max(0, Math.min(elapsedSec, root.songDuration));
        } else {
            root.songElapsed = 0;
        }
    }

    function formatTime(seconds) {
        if (isNaN(seconds) || seconds < 0) return "0:00";
        var m = Math.floor(seconds / 60), s = Math.floor(seconds % 60);
        return m + ":" + (s < 10 ? "0" : "") + s;
    }

    function copyText(textToCopy) {
        if (!textToCopy) return;
        clipboardHelper.text = textToCopy;
        clipboardHelper.selectAll();
        clipboardHelper.copy();
        showMessage(i18n("Copied to clipboard!"));
    }

    AudioOutput {
        id: audioOutput
        volume: Plasmoid.configuration.volume
        muted: Plasmoid.configuration.muted
    }

    MediaPlayer {
        id: player
        audioOutput: audioOutput
    }

    function togglePlayback() {
        if (player.playbackState === MediaPlayer.PlayingState) {
            player.stop();
            player.source = "";
        } else {
            player.source = root.streamUrl;
            player.play();
        }
    }

    function switchStation(station) {
        if (root.currentStation === station) return;
        var wasPlaying = root.isPlaying;
        if (wasPlaying) { player.stop(); player.source = ""; }
        root.songDuration = 0;
        root.songElapsed = 0;
        root.currentStation = station;
        if (wasPlaying) { player.source = root.streamUrl; player.play(); }
    }

    WebSocket {
        id: listenSocket
        url: root.wsUrl
        active: root.isPlaying

        onStatusChanged: {
            if (status === WebSocket.Closed || status === WebSocket.Error) heartbeatTimer.stop();
        }

        onTextMessageReceived: (message) => {
            try {
                var msg = JSON.parse(message);
                if (msg.op === 0 && msg.d && msg.d.heartbeat) {
                    heartbeatTimer.interval = msg.d.heartbeat;
                    heartbeatTimer.start();
                }

                if (msg.op === 1 && msg.d && msg.d.song) {
                    var song = msg.d.song;
                    var songData = extractSongData(song);
                    
                    var isNewSong = (root.currentSongId !== songData.id);
                    root.currentSongId = songData.id;
                    root.currentTitle = songData.title;
                    root.currentArtist = songData.artist;
                    root.currentSourceInfo = songData.source;
                    
                    if (isNewSong && root.isPlaying && Plasmoid.configuration.showNotifications && root.currentTitle !== "") {
                        if (root.trackNotification) {
                            root.trackNotification.text = root.currentArtist ? (root.currentArtist + " - " + root.currentTitle) : root.currentTitle;
                            root.trackNotification.sendEvent();
                        }
                    }
                    
                    if (Plasmoid.configuration.authMode === 1 || Plasmoid.configuration.jwtToken.trim() !== "") {
                        root.checkFavorite(root.currentSongId, false);
                    } else {
                        root.currentIsFavorited = false;
                    }

                    root.songDuration = song.duration || 0;
                    root.songEndTimeMs = root.parseTime(msg.d.startTime || song.startTime || "");
                    root.updateProgress();

                    var coverFile = song.albums && song.albums.length > 0 ? (song.albums[0].image || song.albums[0].cover) : "";
                    if (!coverFile) coverFile = song.image || song.cover || "";
                    root.currentCoverUrl = coverFile ? ("https://cdn.listen.moe/covers/" + coverFile) : "";

                    historyModel.clear();
                    if (msg.d.lastPlayed) {
                        for (var j = 0; j < msg.d.lastPlayed.length; j++) {
                            historyModel.append(extractSongData(msg.d.lastPlayed[j]));
                        }
                    }
                }
            } catch (e) {}
        }
    }

    Timer {
        id: heartbeatTimer
        repeat: true
        running: false
        onTriggered: {
            if (listenSocket.status === WebSocket.Open) listenSocket.sendTextMessage(JSON.stringify({ "op": 9 }));
        }
    }

    compactRepresentation: RowLayout {
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents.ToolButton {
            icon.name: "media-playback-start"
            onClicked: root.expanded = !root.expanded
        }

        MouseArea {
            visible: Plasmoid.configuration.showPanelText && root.isPlaying
            Layout.preferredWidth: Kirigami.Units.gridUnit * 12
            Layout.fillHeight: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = !root.expanded
            clip: true

            Item {
                id: marqueeContainer
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.rightMargin: Kirigami.Units.smallSpacing
                clip: true

                PlasmaComponents.Label {
                    id: panelLabel
                    text: root.currentArtist ? (root.currentArtist + " - " + root.currentTitle) : root.currentTitle
                    anchors.verticalCenter: parent.verticalCenter
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    
                    onImplicitWidthChanged: {
                        if (implicitWidth <= marqueeContainer.width) x = 0;
                    }

                    SequentialAnimation on x {
                        loops: Animation.Infinite
                        running: panelLabel.implicitWidth > marqueeContainer.width

                        PauseAnimation { duration: 1500 }
                        NumberAnimation {
                            from: 0
                            to: Math.min(0, marqueeContainer.width - panelLabel.implicitWidth)
                            duration: Math.max(0, panelLabel.implicitWidth - marqueeContainer.width) * 30
                        }
                        PauseAnimation { duration: 1500 }
                        NumberAnimation {
                            to: 0
                            duration: Math.max(0, panelLabel.implicitWidth - marqueeContainer.width) * 30
                        }
                    }
                }
            }
        }
    }

    fullRepresentation: ColumnLayout {
        id: fullLayout
        Layout.minimumWidth: Kirigami.Units.gridUnit * 16
        Layout.preferredWidth: Kirigami.Units.gridUnit * 18
        spacing: Kirigami.Units.mediumSpacing

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Kirigami.Units.largeSpacing

            QQC2.Button {
                text: "J-Pop"
                highlighted: root.currentStation === "jpop"
                onClicked: root.switchStation("jpop")
            }

            PlasmaComponents.Label {
                text: root.currentStation === "kpop" ? i18n("K-Pop") : i18n("J-Pop")
                font.bold: true
                color: Kirigami.Theme.highlightColor
                Layout.alignment: Qt.AlignHCenter
                Layout.minimumWidth: Kirigami.Units.gridUnit * 4
                horizontalAlignment: Text.AlignHCenter
            }

            QQC2.Button {
                text: "K-Pop"
                highlighted: root.currentStation === "kpop"
                onClicked: root.switchStation("kpop")
            }
        }

        Rectangle {
            Layout.preferredWidth: Kirigami.Units.gridUnit * 7
            Layout.preferredHeight: Kirigami.Units.gridUnit * 7
            Layout.alignment: Qt.AlignHCenter
            color: Kirigami.Theme.alternateBackgroundColor
            radius: 6
            clip: true

            Image {
                id: coverImage
                anchors.fill: parent
                source: root.currentCoverUrl
                fillMode: Image.PreserveAspectCrop
                visible: status === Image.Ready && root.currentCoverUrl !== ""
            }

            Kirigami.Icon {
                anchors.centerIn: parent
                source: "audio-x-generic"
                implicitWidth: Kirigami.Units.iconSizes.large
                implicitHeight: Kirigami.Units.iconSizes.large
                visible: root.currentCoverUrl === "" || coverImage.status !== Image.Ready
            }
        }

        ColumnLayout {
            id: trackColumn
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents.Label {
                text: root.showFeedback ? root.feedbackText : (root.currentTitle || " ")
                font.bold: true
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
                elide: Text.ElideRight
                maximumLineCount: 1
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
                
                // Color highlight to grab attention when logging in or showing errors
                color: root.showFeedback ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
            }

            PlasmaComponents.Label {
                text: root.currentArtist || " "
                opacity: (root.currentArtist !== "" && !root.showFeedback) ? 0.8 : 0.0
                elide: Text.ElideRight
                maximumLineCount: 1
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
            }

            PlasmaComponents.Label {
                text: root.currentSourceInfo || " "
                opacity: (root.currentSourceInfo !== "" && !root.showFeedback) ? 0.6 : 0.0
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                elide: Text.ElideRight
                maximumLineCount: 1
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
                visible: Plasmoid.configuration.showExtraMetadata
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    var fullTrackStr = root.currentArtist ? (root.currentArtist + " - " + root.currentTitle) : root.currentTitle;
                    root.copyText(fullTrackStr);
                }
                PlasmaComponents.ToolTip { text: i18n("Click to copy track info") }
            }
        }
        
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            opacity: root.songDuration > 0 ? 1.0 : 0.3

            QQC2.ProgressBar {
                Layout.fillWidth: true
                from: 0
                to: root.songDuration > 0 ? root.songDuration : 1
                value: root.songElapsed
            }

            RowLayout {
                Layout.fillWidth: true

                PlasmaComponents.Label {
                    text: root.formatTime(root.songElapsed)
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    opacity: 0.7
                }

                Item { Layout.fillWidth: true }

                PlasmaComponents.Label {
                    text: root.formatTime(root.songDuration)
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    opacity: 0.7
                }
            }
        }

        PlasmaComponents.ToolButton {
            icon.name: root.isPlaying ? "media-playback-pause" : "media-playback-start"
            implicitWidth: Kirigami.Units.iconSizes.large * 2
            implicitHeight: Kirigami.Units.iconSizes.large * 2
            Layout.alignment: Qt.AlignHCenter
            onClicked: root.togglePlayback()
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents.ToolButton {
                icon.name: "media-playback-start"
                PlasmaComponents.ToolTip { text: i18n("Search on YouTube Music") }
                onClicked: Qt.openUrlExternally("https://music.youtube.com/search?q=" + encodeURIComponent(root.currentArtist ? (root.currentArtist + " " + root.currentTitle) : root.currentTitle))
            }

            PlasmaComponents.ToolButton {
                icon.name: "internet-services"
                PlasmaComponents.ToolTip { text: i18n("Search on Spotify") }
                onClicked: Qt.openUrlExternally("https://open.spotify.com/search/" + encodeURIComponent(root.currentArtist ? (root.currentArtist + " " + root.currentTitle) : root.currentTitle))
            }

            PlasmaComponents.ToolButton {
                icon.name: "favorite"
                PlasmaComponents.ToolTip { text: i18n("Open LISTEN.moe") }
                onClicked: Qt.openUrlExternally("https://listen.moe")
            }

            PlasmaComponents.ToolButton {
                icon.name: "love"
                checkable: true
                checked: root.currentIsFavorited
                visible: (Plasmoid.configuration.authMode === 1 || Plasmoid.configuration.jwtToken !== "") && root.currentSongId > 0
                PlasmaComponents.ToolTip { text: root.currentIsFavorited ? i18n("Remove from Favorites") : i18n("Add to Favorites") }
                onClicked: root.toggleFavorite(root.currentSongId, false)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            MouseArea {
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: Kirigami.Units.iconSizes.small
                cursorShape: Qt.PointingHandCursor
                onClicked: Plasmoid.configuration.muted = !Plasmoid.configuration.muted
                
                Kirigami.Icon {
                    anchors.fill: parent
                    source: Plasmoid.configuration.muted || Plasmoid.configuration.volume === 0 ? "audio-volume-muted" : "audio-volume-high"
                }
            }

            QQC2.Slider {
                id: volumeSlider
                Layout.fillWidth: true
                from: 0.0
                to: 1.0
                value: Plasmoid.configuration.volume
                onMoved: {
                    Plasmoid.configuration.volume = value;
                    if (value > 0) Plasmoid.configuration.muted = false;
                }
            }
        }

        QQC2.Button {
            text: root.showHistory ? i18n("Hide History") : i18n("Recent Tracks (%1)").arg(historyModel.count)
            icon.name: "view-history"
            Layout.alignment: Qt.AlignHCenter
            onClicked: root.showHistory = !root.showHistory
            visible: historyModel.count > 0
        }

        ColumnLayout {
            visible: root.showHistory
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            Repeater {
                model: historyModel
                delegate: RowLayout {
                    required property int id
                    required property string artist
                    required property string title
                    required property string source
                    required property string text

                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        
                        PlasmaComponents.Label {
                            text: artist ? (artist + " - " + title) : title
                            elide: Text.ElideRight
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                            Layout.fillWidth: true
                        }
                        
                        PlasmaComponents.Label {
                            text: source
                            visible: source !== "" && Plasmoid.configuration.showExtraMetadata
                            elide: Text.ElideRight
                            opacity: 0.6
                            font.pointSize: Kirigami.Theme.smallFont.pointSize * 0.9
                            Layout.fillWidth: true
                        }
                    }

                    PlasmaComponents.ToolButton {
                        icon.name: "love"
                        visible: (Plasmoid.configuration.authMode === 1 || Plasmoid.configuration.jwtToken !== "") && id > 0
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: Kirigami.Units.iconSizes.small
                        PlasmaComponents.ToolTip { text: i18n("Toggle Favorite") }
                        onClicked: root.toggleFavorite(id, false)
                    }

                    PlasmaComponents.ToolButton {
                        icon.name: "edit-copy"
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: Kirigami.Units.iconSizes.small
                        PlasmaComponents.ToolTip { text: i18n("Copy track") }
                        onClicked: root.copyText(text)
                    }
                }
            }
        }
    }
}
