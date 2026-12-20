// One notification, drawn the same way as a pop-up (Notifications.qml) and in the
// quick-settings list (QuickSettings.qml).
//   icon      the app's white Tide mark on a dark tile (marks/, via apply.py's gen/notify-icons);
//             a sender picture (chat avatars) gets the mark as a small badge instead;
//             apps without a mark show their own icon
//   text      app, time, title and up to 2 (list) or 4 (pop-up) lines of body
//   actions   the app's buttons, if it sent any besides the default one
// Click: the app's default action, or focus its window; then it is dismissed.
// Hover: ✕ in place of the time dismisses it; the bell-off beside it mutes the app.
// "Show more" shows a long body whole (and holds a pop-up). "N more" (list only) expands the
// app's group. Reply (apps that offer it): a field; Enter sends, Esc cancels.

import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications

Rectangle {
    id: card

    required property var n               // the Notification
    required property var store           // Notifications.qml
    property bool popup: false
    property int more: 0                  // further notifications from this app (list only)
    signal moreClicked()
    readonly property bool hovered: hover.hovered
    property bool expanded: false
    readonly property bool replying: card.n !== null && card.store.replyFor === card.n
    function startReply() { card.store.replyFor = card.n; replyInput.text = ""; replyInput.forceActiveFocus(); }
    function endReply() { if (card.store.replyFor === card.n) card.store.replyFor = null; }
    function sendReply() {
        if (replyInput.text.trim() !== "") card.n.sendInlineReply(replyInput.text);
        endReply();
    }
    Component.onDestruction: endReply()

    implicitHeight: body.implicitHeight + 20
    radius: 14
    color: popup ? Tide.glass : Qt.rgba(200/255, 235/255, 245/255, hovered ? 0.11 : 0.07)
    border.color: popup ? Tide.edge : "transparent"
    border.width: popup ? 1 : 0
    Behavior on color { ColorAnimation { duration: Tide.fast } }

    readonly property string mark: card.n ? card.store.markFor(card.n) : ""
    // a sender picture (image hint) is drawn round; an icon file passed as the app icon
    // (notify-send -i /path.png, a screenshot's thumbnail) arrives as an image://icon/ image
    // with no app icon, and goes in the tile instead
    readonly property bool iconAsImage: card.n !== null && card.n.image !== ""
        && (card.n.image === card.n.appIcon || card.n.image.startsWith("image://icon/"))
    readonly property string avatar: card.n && card.n.image && !iconAsImage ? card.n.image : ""
    // a picture file as the icon (a screenshot): fills the tile, cropped to it
    readonly property string thumb: iconAsImage && card.n.image.startsWith("image://icon//")
        ? "file://" + card.n.image.slice("image://icon/".length) : ""
    readonly property string appIcon: {
        if (!card.n || mark !== "" || avatar !== "" || thumb !== "") return "";
        const name = card.n.appIcon || card.n.desktopEntry || "";
        if (name.startsWith("/")) return "file://" + name;
        if (name.startsWith("file:") || name.startsWith("image:")) return name;
        return name ? Quickshell.iconPath(name, true) : "";
    }
    readonly property var buttons: card.n ? card.n.actions.filter(a => a.identifier !== "default" && a.text !== "") : []

    HoverHandler { id: hover }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: card.store.activate(card.n)
    }

    Column {
        id: body
        x: 10; y: 10
        width: card.width - 20
        spacing: 8

        Row {
            width: parent.width
            spacing: 10

            Item {      // icon
                width: 34; height: 34
                Rectangle {
                    anchors.fill: parent; radius: 10
                    visible: card.avatar === ""
                    color: Qt.rgba(11/255, 38/255, 48/255, 0.9)
                    border.color: Tide.line; border.width: 1
                    Image {
                        anchors.fill: parent; anchors.margins: 1
                        visible: card.mark !== ""
                        source: card.mark; fillMode: Image.PreserveAspectFit
                        smooth: true; asynchronous: true
                        sourceSize { width: 68; height: 68 }
                    }
                    IconImage {
                        anchors.centerIn: parent; implicitSize: 22
                        visible: card.mark === "" && card.appIcon !== ""
                        source: card.appIcon
                    }
                    ClippingRectangle {
                        anchors.fill: parent; anchors.margins: 1; radius: 9
                        visible: card.thumb !== ""
                        color: "transparent"
                        Image { anchors.fill: parent; source: card.thumb; fillMode: Image.PreserveAspectCrop
                                asynchronous: true; sourceSize { width: 96; height: 96 } }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: card.mark === "" && card.appIcon === "" && card.thumb === ""
                        text: String.fromCodePoint(0xE059)      // Lucide bell
                        color: Tide.fg; font { family: Tide.iconFont; pixelSize: 16 }
                    }
                }
                ClippingRectangle {
                    anchors.fill: parent; radius: 17
                    visible: card.avatar !== ""
                    color: "transparent"
                    Image { anchors.fill: parent; source: card.avatar; fillMode: Image.PreserveAspectCrop; asynchronous: true
                            sourceSize { width: 68; height: 68 } }
                }
                Rectangle {     // the app's mark as a badge on a sender picture
                    visible: card.avatar !== "" && card.mark !== ""
                    width: 18; height: 18; radius: 9
                    x: 20; y: 20
                    color: "#0b2630"; border.color: Tide.line; border.width: 1
                    Image { anchors.fill: parent; anchors.margins: 1; source: card.mark
                            fillMode: Image.PreserveAspectFit; sourceSize { width: 36; height: 36 } }
                }
            }

            Column {
                width: parent.width - 44
                spacing: 1
                Item {
                    width: parent.width; height: 16
                    Text {
                        anchors { left: parent.left; right: when.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        text: card.n ? card.store.appLabel(card.n) : ""
                        color: Tide.dim; elide: Text.ElideRight
                        font { family: Tide.font; pixelSize: 11; weight: Font.DemiBold }
                    }
                    Text {      // "5 min"; on hover the clock time, beside the ✕
                        id: when
                        anchors { right: parent.right; rightMargin: card.hovered ? 52 : 0; verticalCenter: parent.verticalCenter }
                        text: !card.n ? "" : card.hovered ? card.store.clockTime(card.n) : card.store.ago(card.n)
                        color: Tide.faint
                        font { family: Tide.font; pixelSize: 11 }
                    }
                    Rectangle {     // mute this app
                        anchors { right: parent.right; rightMargin: 24; verticalCenter: parent.verticalCenter }
                        visible: card.hovered
                        width: 20; height: 20; radius: 10
                        color: muteMouse.containsMouse ? Tide.hilite : Tide.control
                        Text { anchors.centerIn: parent; text: String.fromCodePoint(0xE05A); color: Tide.fg
                               font { family: Tide.iconFont; pixelSize: 11 } }
                        MouseArea { id: muteMouse; anchors.fill: parent; anchors.margins: -2; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor; onClicked: card.store.muteApp(card.n) }
                    }
                    Rectangle {     // dismiss
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        visible: card.hovered
                        width: 20; height: 20; radius: 10
                        color: xMouse.containsMouse ? Tide.hilite : Tide.control
                        Text { anchors.centerIn: parent; text: String.fromCodePoint(0xE1B2); color: Tide.fg
                               font { family: Tide.iconFont; pixelSize: 11 } }
                        MouseArea { id: xMouse; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor; onClicked: card.n.dismiss() }
                    }
                }
                Text {
                    width: parent.width
                    visible: text !== ""
                    text: card.n ? card.n.summary : ""
                    color: Tide.fg; elide: Text.ElideRight; maximumLineCount: 1
                    font { family: Tide.font; pixelSize: Tide.size; weight: Font.DemiBold }
                }
                Text {
                    id: bodyText
                    width: parent.width
                    visible: text !== ""
                    text: card.n ? card.n.body : ""
                    textFormat: Text.StyledText
                    color: Tide.soft; linkColor: Tide.accent
                    wrapMode: Text.Wrap; elide: Text.ElideRight
                    maximumLineCount: card.expanded ? 40 : card.popup ? 4 : 2
                    font { family: Tide.font; pixelSize: Tide.sizeSmall }
                    lineHeight: 1.1
                    onLinkActivated: (link) => Qt.openUrlExternally(link)
                }
                Text {      // a long body: show it whole
                    visible: bodyText.truncated || card.expanded
                    text: card.expanded ? "Show less" : "Show more"
                    color: showMouse.containsMouse ? Tide.fg : Tide.accent
                    font { family: Tide.font; pixelSize: 11; weight: Font.Medium }
                    MouseArea { id: showMouse; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor; onClicked: card.expanded = !card.expanded }
                }
            }
        }

        Row {       // the app's own buttons
            x: 44
            visible: card.buttons.length > 0 || (card.n !== null && card.n.hasInlineReply && !card.replying)
            spacing: 6
            Rectangle {     // inline reply (chat apps)
                visible: card.n !== null && card.n.hasInlineReply && !card.replying
                height: 26; radius: Tide.radiusControl
                width: replyLabel.implicitWidth + 20
                color: rMouse.containsMouse ? Tide.hilite : Tide.control
                Text { id: replyLabel; anchors.centerIn: parent; text: "Reply"; color: Tide.fg
                       font { family: Tide.font; pixelSize: Tide.sizeSmall } }
                MouseArea { id: rMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: card.startReply() }
            }
            Repeater {
                model: card.buttons
                delegate: Rectangle {
                    required property var modelData
                    height: 26; radius: Tide.radiusControl
                    width: label.implicitWidth + 20
                    color: aMouse.containsMouse ? Tide.hilite : Tide.control
                    Text { id: label; anchors.centerIn: parent; text: modelData.text; color: Tide.fg
                           font { family: Tide.font; pixelSize: Tide.sizeSmall } }
                    MouseArea { id: aMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: modelData.invoke() }   // closes it unless it's resident
                }
            }
        }

        Rectangle {     // the reply field
            x: 44; width: parent.width - 44; height: 32
            visible: card.replying
            radius: Tide.radiusControl
            color: Tide.control
            border.color: replyInput.activeFocus ? Tide.accentLine : "transparent"
            TextInput {
                id: replyInput
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                verticalAlignment: TextInput.AlignVCenter
                color: Tide.fg; selectionColor: Tide.accentLine
                font { family: Tide.font; pixelSize: Tide.sizeSmall }
                clip: true
                onAccepted: card.sendReply()
                Keys.onEscapePressed: card.endReply()
                Text { visible: !replyInput.text; anchors.verticalCenter: parent.verticalCenter
                       text: (card.n && card.n.inlineReplyPlaceholder) || "Reply, then Enter"
                       color: Tide.faint; font: replyInput.font }
            }
        }

        Text {      // the rest of this app's group, in the quick-settings list
            x: 44
            visible: card.more > 0
            text: card.more === 1 ? "1 more from " + (card.n ? card.store.appLabel(card.n) : "")
                                  : card.more + " more from " + (card.n ? card.store.appLabel(card.n) : "")
            color: moreMouse.containsMouse ? Tide.fg : Tide.dim
            font { family: Tide.font; pixelSize: 11 }
            MouseArea { id: moreMouse; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor; onClicked: card.moreClicked() }
        }
    }
}
