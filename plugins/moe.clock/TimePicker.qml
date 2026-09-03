import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "Model.js" as Model

Rectangle {
  id: timePicker
  width: Style.space(280)
  height: Style.space(350)
  radius: Style.cornerRadius > 0 ? Style.space(14) : 0
  color: Qt.darker(Color.background, 1.18)
  border.width: Style.spacing.hairline
  border.color: Util.alpha(Color.accent, 0.4)

  property color foreground: Style.bar.primaryText
  property color accent: Color.accent
  property string fontFamily: ""
  property bool use12Hour: true

  property int selectedHour: 5
  property int selectedMinute: 0
  property string selectedMeridiem: "PM"
  property string clockMode: "hours" // "hours" or "minutes"

  readonly property int dialDiameter: Style.space(210)
  readonly property int ringRadius: Style.space(80)

  readonly property string time24: {
    var h = selectedHour
    if (selectedMeridiem === "PM" && h < 12) h += 12
    else if (selectedMeridiem === "AM" && h === 12) h = 0
    var hh = (h < 10 ? "0" : "") + h
    var mm = (selectedMinute < 10 ? "0" : "") + selectedMinute
    return hh + ":" + mm
  }

  readonly property string formattedTime: Model.formatDisplayTime(time24, use12Hour)

  signal timeSelected(string time24, string displayTime)
  signal clearRequested()
  signal cancelled()

  function setTime(timeStr) {
    var norm = Model.parseTimeString(timeStr)
    if (norm) {
      var parts = norm.split(":")
      var h24 = parseInt(parts[0], 10)
      var min = parseInt(parts[1], 10)
      selectedMinute = min
      selectedMeridiem = h24 >= 12 ? "PM" : "AM"
      var h12 = h24 % 12
      selectedHour = (h12 === 0 ? 12 : h12)
    } else {
      var now = new Date()
      var nh = now.getHours()
      var nm = Math.round(now.getMinutes() / 5) * 5
      if (nm >= 60) { nm = 0; nh = (nh + 1) % 24 }
      selectedMinute = nm
      selectedMeridiem = nh >= 12 ? "PM" : "AM"
      var nh12 = nh % 12
      selectedHour = (nh12 === 0 ? 12 : nh12)
    }
    clockMode = "hours"
  }

  Column {
    anchors.fill: parent
    anchors.margins: Style.space(14)
    spacing: Style.space(12)

    // Digital time header: [ HH ] : [ MM ]  [ AM / PM ]
    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: Style.space(10)

      // Digits row
      Row {
        spacing: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter

        // Hour box
        Rectangle {
          width: Style.space(52)
          height: Style.space(38)
          radius: Style.cornerRadius > 0 ? Style.space(6) : 0
          color: timePicker.clockMode === "hours"
            ? Style.selectionFillFor(timePicker.foreground, timePicker.accent)
            : "transparent"
          border.width: Style.spacing.hairline
          border.color: timePicker.clockMode === "hours"
            ? timePicker.accent
            : Style.normalBorderFor(timePicker.foreground, timePicker.accent)

          Behavior on color { ColorAnimation { duration: 80 } }

          Text {
            anchors.centerIn: parent
            text: (timePicker.selectedHour < 10 ? "0" : "") + timePicker.selectedHour
            color: timePicker.clockMode === "hours" ? timePicker.accent : timePicker.foreground
            font.family: timePicker.fontFamily
            font.pixelSize: Style.font.title
            font.bold: true
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: timePicker.clockMode = "hours"
            onWheel: function(wheel) {
              if (wheel.angleDelta.y > 0) {
                var nh = timePicker.selectedHour + 1
                if (nh > 12) nh = 1
                timePicker.selectedHour = nh
              } else if (wheel.angleDelta.y < 0) {
                var nh2 = timePicker.selectedHour - 1
                if (nh2 < 1) nh2 = 12
                timePicker.selectedHour = nh2
              }
            }
          }
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          text: ":"
          color: timePicker.foreground
          font.family: timePicker.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
        }

        // Minute box
        Rectangle {
          width: Style.space(52)
          height: Style.space(38)
          radius: Style.cornerRadius > 0 ? Style.space(6) : 0
          color: timePicker.clockMode === "minutes"
            ? Style.selectionFillFor(timePicker.foreground, timePicker.accent)
            : "transparent"
          border.width: Style.spacing.hairline
          border.color: timePicker.clockMode === "minutes"
            ? timePicker.accent
            : Style.normalBorderFor(timePicker.foreground, timePicker.accent)

          Behavior on color { ColorAnimation { duration: 80 } }

          Text {
            anchors.centerIn: parent
            text: (timePicker.selectedMinute < 10 ? "0" : "") + timePicker.selectedMinute
            color: timePicker.clockMode === "minutes" ? timePicker.accent : timePicker.foreground
            font.family: timePicker.fontFamily
            font.pixelSize: Style.font.title
            font.bold: true
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: timePicker.clockMode = "minutes"
            onWheel: function(wheel) {
              if (wheel.angleDelta.y > 0) {
                timePicker.selectedMinute = (timePicker.selectedMinute + 1) % 60
              } else if (wheel.angleDelta.y < 0) {
                timePicker.selectedMinute = (timePicker.selectedMinute - 1 + 60) % 60
              }
            }
          }
        }
      }

      // AM / PM vertical switch
      Column {
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(3)

        Rectangle {
          width: Style.space(40)
          height: Style.space(17)
          radius: Style.cornerRadius > 0 ? Style.space(4) : 0
          color: timePicker.selectedMeridiem === "AM"
            ? timePicker.accent
            : "transparent"
          border.width: Style.spacing.hairline
          border.color: timePicker.selectedMeridiem === "AM"
            ? timePicker.accent
            : Style.normalBorderFor(timePicker.foreground, timePicker.accent)

          Behavior on color { ColorAnimation { duration: 80 } }

          Text {
            anchors.centerIn: parent
            text: "AM"
            color: timePicker.selectedMeridiem === "AM" ? "#ffffff" : timePicker.foreground
            font.family: timePicker.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: timePicker.selectedMeridiem === "AM"
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: timePicker.selectedMeridiem = "AM"
          }
        }

        Rectangle {
          width: Style.space(40)
          height: Style.space(17)
          radius: Style.cornerRadius > 0 ? Style.space(4) : 0
          color: timePicker.selectedMeridiem === "PM"
            ? timePicker.accent
            : "transparent"
          border.width: Style.spacing.hairline
          border.color: timePicker.selectedMeridiem === "PM"
            ? timePicker.accent
            : Style.normalBorderFor(timePicker.foreground, timePicker.accent)

          Behavior on color { ColorAnimation { duration: 80 } }

          Text {
            anchors.centerIn: parent
            text: "PM"
            color: timePicker.selectedMeridiem === "PM" ? "#ffffff" : timePicker.foreground
            font.family: timePicker.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: timePicker.selectedMeridiem === "PM"
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: timePicker.selectedMeridiem = "PM"
          }
        }
      }
    }

    // Circular clock dial face
    Item {
      id: dialFace
      anchors.horizontalCenter: parent.horizontalCenter
      width: timePicker.dialDiameter
      height: timePicker.dialDiameter

      // Dial face background track
      Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: Qt.rgba(timePicker.foreground.r, timePicker.foreground.g, timePicker.foreground.b, 0.05)
        border.width: Style.spacing.hairline
        border.color: Qt.rgba(timePicker.foreground.r, timePicker.foreground.g, timePicker.foreground.b, 0.08)
      }

      // Needle Hand & Selection Thumb
      Item {
        id: needleArm
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.verticalCenter
        width: 2
        height: timePicker.ringRadius
        transformOrigin: Item.Bottom
        rotation: timePicker.clockMode === "hours"
          ? ((timePicker.selectedHour % 12) * 30)
          : (timePicker.selectedMinute * 6)

        Behavior on rotation {
          RotationAnimation {
            duration: 110
            direction: RotationAnimation.Shortest
          }
        }

        // Needle line
        Rectangle {
          anchors.fill: parent
          color: timePicker.accent
        }

        // Selection thumb circle at outer end
        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.verticalCenter: parent.top
          width: Style.space(32)
          height: Style.space(32)
          radius: Style.space(16)
          color: timePicker.accent
          z: 1
        }
      }

      // Center pin
      Rectangle {
        anchors.centerIn: parent
        width: Style.space(8)
        height: Style.space(8)
        radius: Style.space(4)
        color: timePicker.accent
        z: 4
      }

      // 12 Number positions on the dial
      Repeater {
        model: 12

        Item {
          id: numberItem
          required property int index
          readonly property real angleRad: index * (Math.PI / 6)
          readonly property int numValue: index === 0 ? 12 : index
          readonly property int minuteValue: index * 5
          readonly property bool isSelected: timePicker.clockMode === "hours"
            ? (timePicker.selectedHour === numValue)
            : (Math.abs(timePicker.selectedMinute - minuteValue) <= 2 || (index === 0 && (timePicker.selectedMinute >= 58 || timePicker.selectedMinute <= 2)))

          width: Style.space(28)
          height: Style.space(28)
          x: (dialFace.width / 2) + Math.sin(angleRad) * timePicker.ringRadius - (width / 2)
          y: (dialFace.height / 2) - Math.cos(angleRad) * timePicker.ringRadius - (height / 2)
          z: 3

          Text {
            anchors.centerIn: parent
            text: timePicker.clockMode === "hours"
              ? String(numberItem.numValue)
              : (numberItem.index === 0 ? "00" : (numberItem.minuteValue < 10 ? ("0" + numberItem.minuteValue) : String(numberItem.minuteValue)))
            color: numberItem.isSelected
              ? "#ffffff"
              : Qt.darker(timePicker.foreground, 1.15)
            font.family: timePicker.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: numberItem.isSelected
          }
        }
      }

      // Drag & Click MouseArea on the dial
      MouseArea {
        id: dialMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        z: 10

        function handleMouse(mx, my, isRelease) {
          var cx = width / 2
          var cy = height / 2
          var dx = mx - cx
          var dy = my - cy
          var dist = Math.sqrt(dx * dx + dy * dy)
          if (dist < 8) return

          // Angle from 12 o'clock in degrees clockwise (0 to 360)
          var rad = Math.atan2(dy, dx) + Math.PI / 2
          if (rad < 0) rad += 2 * Math.PI
          var deg = rad * 180 / Math.PI

          if (timePicker.clockMode === "hours") {
            var step = Math.round(deg / 30) % 12
            timePicker.selectedHour = (step === 0 ? 12 : step)
            if (isRelease) {
              timePicker.clockMode = "minutes"
            }
          } else {
            var min = Math.round(deg / 6) % 60
            timePicker.selectedMinute = min
          }
        }

        onPressed: function(mouse) {
          handleMouse(mouse.x, mouse.y, false)
        }
        onPositionChanged: function(mouse) {
          if (pressed) {
            handleMouse(mouse.x, mouse.y, false)
          }
        }
        onReleased: function(mouse) {
          handleMouse(mouse.x, mouse.y, true)
        }

        onWheel: function(wheel) {
          if (wheel.angleDelta.y > 0) {
            if (timePicker.clockMode === "hours") {
              var nh = timePicker.selectedHour + 1
              if (nh > 12) nh = 1
              timePicker.selectedHour = nh
            } else {
              timePicker.selectedMinute = (timePicker.selectedMinute + 5) % 60
            }
          } else if (wheel.angleDelta.y < 0) {
            if (timePicker.clockMode === "hours") {
              var nh2 = timePicker.selectedHour - 1
              if (nh2 < 1) nh2 = 12
              timePicker.selectedHour = nh2
            } else {
              timePicker.selectedMinute = (timePicker.selectedMinute - 5 + 60) % 60
            }
          }
        }
      }
    }

    // Bottom action buttons: [ All day ] [ Cancel ] [ Set ]
    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: Style.space(8)

      Rectangle {
        width: Style.space(70)
        height: Style.space(26)
        radius: Style.cornerRadius
        color: clearBtnMouse.containsMouse ? Style.hoverFillFor(timePicker.foreground, timePicker.accent) : "transparent"
        border.width: Style.spacing.hairline
        border.color: Style.normalBorderFor(timePicker.foreground, timePicker.accent)

        Text {
          anchors.centerIn: parent
          text: "All day"
          color: Qt.darker(timePicker.foreground, 1.4)
          font.family: timePicker.fontFamily
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          id: clearBtnMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: timePicker.clearRequested()
        }
      }

      Rectangle {
        width: Style.space(64)
        height: Style.space(26)
        radius: Style.cornerRadius
        color: cancelBtnMouse.containsMouse ? Style.hoverFillFor(timePicker.foreground, timePicker.accent) : "transparent"
        border.width: Style.spacing.hairline
        border.color: Style.normalBorderFor(timePicker.foreground, timePicker.accent)

        Text {
          anchors.centerIn: parent
          text: "Cancel"
          color: Qt.darker(timePicker.foreground, 1.4)
          font.family: timePicker.fontFamily
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          id: cancelBtnMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: timePicker.cancelled()
        }
      }

      Rectangle {
        width: Style.space(64)
        height: Style.space(26)
        radius: Style.cornerRadius
        color: timePicker.accent

        Text {
          anchors.centerIn: parent
          text: "Set"
          color: "#ffffff"
          font.family: timePicker.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: timePicker.timeSelected(timePicker.time24, timePicker.formattedTime)
        }
      }
    }
  }
}
