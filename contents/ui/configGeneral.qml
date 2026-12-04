import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: configPage

    property alias cfg_station: stationCombo.currentValue
    property alias cfg_showPanelText: showPanelTextCheckBox.checked
    property alias cfg_showNotifications: showNotificationsCheckBox.checked
    property alias cfg_preferRomaji: preferRomajiCheckBox.checked
    property alias cfg_showExtraMetadata: showExtraMetadataCheckBox.checked
    
    property alias cfg_authMode: authModeCombo.currentIndex
    property alias cfg_jwtToken: jwtTokenField.text
    property alias cfg_username: usernameField.text
    property alias cfg_password: passwordField.text
    property alias cfg_mfaSecret: mfaSecretField.text

    QQC2.ComboBox {
        id: stationCombo
        Kirigami.FormData.label: i18n("Default Station:")
        textRole: "text"
        valueRole: "value"
        model: [
            { text: "J-Pop", value: "jpop" },
            { text: "K-Pop", value: "kpop" }
        ]
    }

    QQC2.CheckBox {
        id: showPanelTextCheckBox
        Kirigami.FormData.label: i18n("Panel Display:")
        text: i18n("Show track title in panel")
    }

    QQC2.CheckBox {
        id: showNotificationsCheckBox
        Kirigami.FormData.label: i18n("Notifications:")
        text: i18n("Show notification on track change")
    }

    QQC2.CheckBox {
        id: preferRomajiCheckBox
        Kirigami.FormData.label: i18n("Metadata:")
        text: i18n("Prefer Romaji for titles and artists")
    }
    
    QQC2.CheckBox {
        id: showExtraMetadataCheckBox
        text: i18n("Show anime source or album name")
    }

    Item { Kirigami.FormData.isSection: true }

    QQC2.ComboBox {
        id: authModeCombo
        Kirigami.FormData.label: i18n("Account Login:")
        model: [i18n("Manual Token (JWT)"), i18n("Auto Login (Recommended)")]
    }

    // --- MANUAL MODE UI ---
    Kirigami.InlineMessage {
        visible: authModeCombo.currentIndex === 0
        type: Kirigami.MessageType.Warning
        text: i18n("Manual tokens expire. Auto Login is handled automatically in the background.\n\nHow to get a manual token:\n1. Login at listen.moe\n2. Press F12 -> Application -> Local Storage\n3. Copy the 'token' value.")
        Layout.fillWidth: true
    }

    QQC2.TextField {
        id: jwtTokenField
        visible: authModeCombo.currentIndex === 0
        Kirigami.FormData.label: i18n("Token:")
        placeholderText: i18n("Paste JWT here")
        echoMode: TextInput.Password
        Layout.fillWidth: true
    }

    // --- AUTO LOGIN MODE UI ---
    Kirigami.InlineMessage {
        visible: authModeCombo.currentIndex === 1 && usernameField.text.trim() !== "" && jwtTokenField.text.trim() !== ""
        type: Kirigami.MessageType.Positive
        text: i18n("Logged in as: %1\n(Token automatically generated and saved)").arg(usernameField.text)
        Layout.fillWidth: true
    }
    
    QQC2.TextField {
        id: usernameField
        visible: authModeCombo.currentIndex === 1
        Kirigami.FormData.label: i18n("Username:")
        placeholderText: i18n("LISTEN.moe Username")
        Layout.fillWidth: true
    }

    QQC2.TextField {
        id: passwordField
        visible: authModeCombo.currentIndex === 1
        Kirigami.FormData.label: i18n("Password:")
        placeholderText: i18n("LISTEN.moe Password")
        echoMode: TextInput.Password
        Layout.fillWidth: true
    }

    QQC2.TextField {
        id: mfaSecretField
        visible: authModeCombo.currentIndex === 1
        Kirigami.FormData.label: i18n("2FA Secret:")
        placeholderText: i18n("2FA Master Key (Leave blank if none)")
        echoMode: TextInput.Password
        Layout.fillWidth: true
    }
}