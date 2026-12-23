// Free Sticky Notes – Einstellungsseite „Lyrics“ (Liedtext-Funktion: Online-Suche, Einbetten)
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: page

    property alias cfg_lyricsOnline: onlineBox.checked
    property alias cfg_lyricsEmbed: embedBox.checked

    ColumnLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 8

        Kirigami.FormData.label: i18n("Lyrics")

        QQC2.CheckBox {
            id: onlineBox
            text: i18n("Search online for lyrics (lrclib.net)")
        }

        QQC2.CheckBox {
            id: embedBox
            text: i18n("Embed found lyrics:")
            enabled: onlineBox.checked
        }

        QQC2.Label {
            Layout.fillWidth: true
            Layout.leftMargin: 28
            wrapMode: Text.WordWrap
            text: i18n("Writes lyrics found online into the audio file (ID3, Vorbis comment or MP4 tag) so they are found locally next time. Existing lyrics are only replaced after a content check (untimed by timed versions of the same lyrics).")
            opacity: 0.7
        }

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: i18n("The lyrics function is started per note via the music note symbol in the title bar (note must be empty). It shows the lyrics of the currently playing player (MPRIS) directly in the note.")
            opacity: 0.7
        }
    }
}
