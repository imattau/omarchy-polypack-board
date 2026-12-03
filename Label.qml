import QtQuick
import qs.Commons
import qs.Commons as Commons

// Board text. Always plain: much of what is shown was written by agents.
Text {
    textFormat: Text.PlainText
    color: Commons.Color.menu.text
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.body
}
