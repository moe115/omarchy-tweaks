import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// The clock's calendar popup: a month grid with ISO week numbers, built to
// sit beside the weather panel — same hero-over-detail composition, same
// spacing scale, same small-caps labels.
//
// BarWidget.qml owns the bar label and hands this panel the button to
// anchor against.
Panel {
  id: root
  moduleName: "moe.clock"
  ipcTarget: "moe.clock"
  manageIpc: false

  property var anchorItem: null

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel. Everything the bar identifies a panel by has to be that
  // widget: the popout coordinator (and with it the open-panel dot under the
  // pill) compares against `slot.activeItem`, and switchPanelFrom looks the
  // slot up the same way.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // ---- Today. SystemClock keeps this honest across midnight so the
  //      highlight rolls over without the panel being reopened.
  property date today: new Date()
  readonly property string todayKey: Model.keyForDate(today)

  // Selected date for viewing and adding notes. Defaults to today.
  property date selectedDate: today
  property string selectedDateKey: todayKey
  readonly property string selectedDateLabel: Qt.formatDate(selectedDate, selectedDate.getFullYear() === today.getFullYear() ? "dddd, MMMM d" : "dddd, MMMM d, yyyy")

  // Calendar notes & events state & persistence
  readonly property string notesFilePath: Quickshell.env("HOME") + "/.local/state/omarchy/calendar-notes.json"
  property var notesData: ({})
  property int notesRevision: 0
  readonly property var selectedDayNotes: root.notesRevision >= 0 ? Model.notesForDate(root.notesData, root.selectedDateKey) : []

  // Detect 12h vs 24h preference from bar settings
  readonly property bool use12HourTime: {
    if (root.bar && root.bar.settings && root.bar.settings.clockFormat) {
      var fmt = String(root.bar.settings.clockFormat)
      return fmt.indexOf("ap") !== -1 || fmt.indexOf("AP") !== -1 || fmt.indexOf("h:") !== -1 || fmt.indexOf("hh:") !== -1
    }
    return false
  }

  // Editing and focus state for notes & events
  property string editingNoteId: ""
  property Item activeInput: null

  function hasNotes(key) {
    var _rev = notesRevision
    return Model.hasNotes(notesData, key)
  }

  function notesTooltipFor(key) {
    var list = Model.notesForDate(notesData, key)
    return Model.notesTooltipPreview(list, root.use12HourTime)
  }

  function selectDate(year, month, day) {
    var d = new Date(year, month, day)
    selectedDate = d
    selectedDateKey = Model.dateKey(year, month, day)
    cancelEditingNote()
    if (year !== root.viewYear || month !== root.viewMonth) {
      root.viewYear = year
      root.viewMonth = month
    }
  }

  function scheduleReminderTimer(noteId, dateKey, time, text) {
    if (!time || !dateKey) return
    var safeId = String(noteId || "").replace(/[^a-zA-Z0-9_-]/g, "_")
    var parts = dateKey.split("-")
    var timeParts = time.split(":")
    if (parts.length !== 3 || timeParts.length !== 2) return
    var eventDate = new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10), parseInt(timeParts[0], 10), parseInt(timeParts[1], 10), 0)
    if (eventDate.getTime() <= Date.now()) return

    var spec = dateKey + " " + time + ":00"
    var displayTime = Model.formatDisplayTime(time, root.use12HourTime)
    var headline = "Calendar Reminder • " + displayTime

    Quickshell.execDetached([
      "bash", "-c",
      "systemctl --user stop omarchy-cal-" + safeId + ".timer 2>/dev/null || true; " +
      "systemctl --user reset-failed omarchy-cal-" + safeId + ".timer 2>/dev/null || true; " +
      "systemd-run --user --quiet --collect --on-calendar=\"" + spec + "\" --unit=omarchy-cal-" + safeId + " " +
      "bash -c '/usr/bin/omarchy-notification-send -g 󰃭 -u normal \"" + headline.replace(/"/g, '\\"') + "\" \"" + String(text || "Event reminder").replace(/"/g, '\\"') + "\"; canberra-gtk-play -i message 2>/dev/null || true'"
    ])
  }

  function cancelReminderTimer(noteId) {
    var safeId = String(noteId || "").replace(/[^a-zA-Z0-9_-]/g, "_")
    Quickshell.execDetached([
      "bash", "-c",
      "systemctl --user stop omarchy-cal-" + safeId + ".timer 2>/dev/null || true; " +
      "systemctl --user reset-failed omarchy-cal-" + safeId + ".timer 2>/dev/null || true"
    ])
  }

  function notifyReminderScheduled(time, text, dateLabel) {
    var displayTime = Model.formatDisplayTime(time, root.use12HourTime)
    var msg = (text ? (text + " • ") : "") + dateLabel
    Quickshell.execDetached([
      "/usr/bin/omarchy-notification-send",
      "-g", "󰃭",
      "-u", "low",
      "Reminder set for " + displayTime,
      msg
    ])
  }

  function loadNotes(raw) {
    notesData = Model.parseNotes(raw)
    notesRevision++
    // Sync future timers
    for (var k in notesData) {
      var arr = notesData[k]
      if (Array.isArray(arr)) {
        for (var i = 0; i < arr.length; i++) {
          if (arr[i].time && arr[i].remind !== false) {
            scheduleReminderTimer(arr[i].id, k, arr[i].time, arr[i].text)
          }
        }
      }
    }
  }

  function saveNotes() {
    notesFile.setText(JSON.stringify(notesData, null, 2) + "\n")
    notesRevision++
  }

  function addEventForDate(key, text, time, remind) {
    var trimmed = String(text || "").trim()
    if (!trimmed || !key) return null
    var res = Model.addEvent(notesData, key, trimmed, time, remind)
    notesData = res.map
    saveNotes()
    if (res.event && res.event.time) {
      scheduleReminderTimer(res.event.id, key, res.event.time, res.event.text)
      notifyReminderScheduled(res.event.time, res.event.text, root.selectedDateLabel)
    }
    return res.event
  }

  function addNoteForDate(key, text) {
    var parsed = Model.extractTimeAndTitle(text, "")
    return addEventForDate(key, parsed.title, parsed.time, true)
  }

  function addNote(text) {
    return addNoteForDate(selectedDateKey, text)
  }

  function saveEditedEvent(noteId, newText, newTime) {
    var res = Model.updateEvent(notesData, selectedDateKey, noteId, newText, newTime, true)
    notesData = res.map
    saveNotes()
    cancelReminderTimer(noteId)
    if (res.event && res.event.time) {
      scheduleReminderTimer(res.event.id, selectedDateKey, res.event.time, res.event.text)
      notifyReminderScheduled(res.event.time, res.event.text, root.selectedDateLabel)
    }
    cancelEditingNote()
  }

  function saveEditedNote(noteId, newText) {
    var parsed = Model.extractTimeAndTitle(newText, "")
    saveEditedEvent(noteId, parsed.title, parsed.time)
  }

  function deleteNote(noteId) {
    cancelReminderTimer(noteId)
    notesData = Model.deleteNote(notesData, selectedDateKey, noteId)
    saveNotes()
  }

  property string pendingTime: ""
  property string editSelectedTime: ""
  property bool timePickerModalOpen: false
  property string timePickerTarget: "new"

  function openTimePickerForNew() {
    timePickerTarget = "new"
    timePickerComponent.setTime(pendingTime)
    timePickerModalOpen = true
  }

  function openTimePickerForEdit(currentTime) {
    timePickerTarget = "edit"
    timePickerComponent.setTime(currentTime || "")
    timePickerModalOpen = true
  }

  function closeTimePicker() {
    timePickerModalOpen = false
    if (keyCatcher) keyCatcher.forceActiveFocus()
  }

  function startEditingNote(noteId) {
    editingNoteId = noteId
    for (var i = 0; i < selectedDayNotes.length; i++) {
      if (selectedDayNotes[i].id === noteId) {
        editSelectedTime = selectedDayNotes[i].time || ""
        break
      }
    }
  }

  function cancelEditingNote() {
    editingNoteId = ""
    editSelectedTime = ""
    if (activeInput) activeInput = null
  }

  // The month on screen. Stepping moves this and nothing else: the grid is
  // a read-out, not a picker, so there is no per-day cursor to keep in sync.
  property int viewYear: today.getFullYear()
  property int viewMonth: today.getMonth()

  readonly property date viewDate: new Date(viewYear, viewMonth, 1)
  readonly property bool viewingCurrentMonth: viewYear === today.getFullYear() && viewMonth === today.getMonth()

  // Pinned to today, not to the month being browsed — stepping through the
  // calendar does not change how much of the year is gone.
  readonly property real yearDone: Model.yearProgress(today.getFullYear(), today.getMonth(), today.getDate())
  readonly property int yearDonePercent: Model.yearProgressPercent(today.getFullYear(), today.getMonth(), today.getDate())

  // Memento mori, for anyone who goes looking: double-tapping the year bar
  // asks for a birth year and a life expectancy, and a second bar tracks one
  // against the other. A birth year rather than an age, so it keeps counting
  // on its own. Without one the bar stays hidden.
  readonly property int birthYear: Model.parseBirthYear(setting("birthYear", 0), today.getFullYear())
  readonly property int age: Model.ageFromBirthYear(birthYear, today.getFullYear())
  readonly property int lifeExpectancy: Model.parseLifeExpectancy(setting("lifeExpectancy", 0))
  readonly property real lifeDone: Model.lifeProgress(age, lifeExpectancy)
  readonly property int lifeDonePercent: Model.lifeProgressPercent(age, lifeExpectancy)
  property bool editingLife: false

  // Unset falls through to the locale's own first day, so a fresh install
  // starts out matching the rest of the desktop rather than a hardcoded
  // convention. Clicking the grid's "W" heading writes the choice back to
  // shell.json.
  readonly property int weekStart: Model.normalizedWeekStart(setting("weekStartDay", null), Qt.locale().firstDayOfWeek)
  // The interface is English throughout, so day names are not taken from the
  // system locale. Where the week starts still is: that is a regional
  // convention rather than a translation, and it stays overridable above.
  readonly property var labelLocale: Qt.locale("en_US")
  readonly property string nextWeekStartLabel: labelLocale.dayName(Model.toggledWeekStart(weekStart), Locale.LongFormat)
  readonly property var weekdays: Model.weekdayOrder(weekStart)
  readonly property var weeks: Model.monthGrid(viewYear, viewMonth, weekStart, todayKey)


  // Guarded so the widget renders before the bar is injected (the bar-widget
  // contract instantiates it bare).
  readonly property color contentForeground: bar ? bar.foreground : Color.foreground
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property int cellWidth: Style.space(52)
  readonly property int cellHeight: Style.space(34)
  readonly property int cellSpacing: Style.space(2)
  readonly property int weekColumnWidth: Style.space(32)
  readonly property int gutterWidth: Style.space(14)

  function open() {
    refresh()
    root.controller.show()
    // Set after showing, not before: showing hands the popout coordinator
    // over, which closes whichever panel was open, and that close clears the
    // shared flag. Deferring means the panel taking over always wins, while
    // a handoff to a panel that does not manage the flag still leaves it
    // cleared rather than stuck on.
    Qt.callLater(function() {
      if (root.opened) setCenterHoverRevealSuppressed(true)
    })
  }

  function close() {
    setCenterHoverRevealSuppressed(false)
    // Dismissing the panel mid-edit would otherwise leave the inputs up,
    // waiting behind a closed popup for the next time it opens.
    if (root.editingLife) root.cancelEditingLife()
    root.cancelEditingNote()
    root.closeTimePicker()
    root.pendingTime = ""
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  // Summoning by hotkey moves no pointer, so a hover the bar was still
  // holding must not keep the center indicators revealed behind the panel.
  function setCenterHoverRevealSuppressed(value) {
    if (root.bar && typeof root.bar.setCenterHoverRevealSuppressed === "function")
      root.bar.setCenterHoverRevealSuppressed(value)
    else if (root.bar && "centerHoverRevealSuppressed" in root.bar)
      root.bar.centerHoverRevealSuppressed = value
  }

  function refresh() {
    root.today = new Date()
    root.goToToday()
  }

  function goToToday() {
    root.viewYear = today.getFullYear()
    root.viewMonth = today.getMonth()
    root.selectDate(today.getFullYear(), today.getMonth(), today.getDate())
  }

  function moveMonth(delta) {
    var next = Model.stepMonth(viewYear, viewMonth, delta)
    root.viewYear = next.year
    root.viewMonth = next.month
  }

  function moveYear(delta) {
    moveMonth(delta * 12)
  }

  // Applied locally first so the panel redraws on the click itself; the
  // shell.json write comes back through the bar as the same value. With no
  // writable entry (the widget is not in the layout) it stays a session-only
  // preference rather than doing nothing. The host widget builds its own
  // entry when the label format is cycled, so it has to be kept in step or
  // it would write this key straight back out from a stale copy.
  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]

    root.settings = entry
    if (root.hostWidget && "settings" in root.hostWidget) root.hostWidget.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function setWeekStart(day) {
    var next = Model.normalizedWeekStart(day, root.weekStart)
    if (next === root.weekStart) return
    persistSettings({ weekStartDay: Model.weekStartSettingName(next) })
  }

  function startEditingLife() {
    root.editingLife = true
    Qt.callLater(function() {
      bornField.text = root.birthYear > 0 ? String(root.birthYear) : ""
      expectancyField.text = String(root.lifeExpectancy)
      bornField.selectAll()
      bornField.forceActiveFocus()
    })
  }

  function cancelEditingLife() {
    root.editingLife = false
    Qt.callLater(function() { if (keyCatcher) keyCatcher.forceActiveFocus() })
  }

  // Shared by both fields: Tab hops to the other one, Enter commits the pair,
  // Escape drops the lot.
  function handleLifeKey(event, other) {
    if (event.key === Qt.Key_Escape) {
      root.cancelEditingLife()
      event.accepted = true
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.commitLife()
      event.accepted = true
    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      other.selectAll()
      other.forceActiveFocus()
      event.accepted = true
    }
  }

  // Double-tapping the life bar puts it away again. The expectancy stays in
  // the config so setting a birth year again brings your own number back
  // rather than the default.
  function clearLife() {
    if (root.birthYear <= 0) return
    persistSettings({ birthYear: 0 })
  }

  function commitLife() {
    var born = Model.parseBirthYear(bornField.text, today.getFullYear())
    var span = Model.parseLifeExpectancy(expectancyField.text)
    if (born !== root.birthYear || span !== root.lifeExpectancy)
      persistSettings({ birthYear: born, lifeExpectancy: span })
    cancelEditingLife()
  }

  function toggleWeekStart() {
    setWeekStart(Model.toggledWeekStart(root.weekStart))
  }

  // English short day names, matching the rest of the interface.
  function weekdayLabel(weekday) {
    return String(labelLocale.dayName(weekday, Locale.ShortFormat)).toUpperCase()
  }

  SystemClock {
    id: clock
    precision: SystemClock.Minutes
    onDateChanged: {
      if (Model.keyForDate(clock.date) === String(root.todayKey)) return
      var followToday = root.viewingCurrentMonth
      root.today = clock.date
      if (followToday) root.goToToday()
    }
  }

  Process {
    id: ensureStateDirProc
    command: ["mkdir", "-p", Quickshell.env("HOME") + "/.local/state/omarchy"]
  }

  FileView {
    id: notesFile
    path: root.notesFilePath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.loadNotes(text())
    onLoadFailed: root.loadNotes("{}")
    onFileChanged: reload()
  }

  Component.onCompleted: {
    ensureStateDirProc.running = true
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: true
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(560))
    contentHeight: panel.fittedContentHeight(calendarColumn.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.editingLife || (root.activeInput !== null) || (root.editingNoteId !== "") || root.timePickerModalOpen
      onMoveRequested: function(dx, dy) {
        if (root.timePickerModalOpen) return
        if (dx !== 0) root.moveMonth(dx)
        if (dy !== 0) root.moveYear(dy)
      }
      onActivateRequested: {
        if (!root.timePickerModalOpen) root.goToToday()
      }
      onCloseRequested: {
        if (root.timePickerModalOpen) {
          root.closeTimePicker()
        } else {
          root.close()
        }
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "[") root.moveMonth(-1)
        else if (t === "]") root.moveMonth(1)
        else if (t === "{") root.moveYear(-1)
        else if (t === "}") root.moveYear(1)
        else if (t === "t" || t === "T") root.goToToday()
        else if (t === "w" || t === "W") root.toggleWeekStart()
      }

      Flickable {
        id: calendarScroll
        anchors.fill: parent
        contentWidth: calendarColumn.width
        contentHeight: calendarColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height || contentWidth > width

        Column {
          id: calendarColumn
          // Never narrower than the grid. The popup width is capped to what
          // the screen allows, and a fixed seven-column grid would otherwise
          // lose its last days off the edge instead of scrolling.
          width: Math.max(calendarScroll.width, gridColumn.width)
          spacing: Style.space(8)

          // ---- Hero: today, centered. Once the view has stepped back
          //      it is also the way home — clicking the date you are
          //      looking for beats hunting for a reset button.
          Item {
            width: parent.width
            height: heroRow.height

            Row {
              id: heroRow
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(22)

              Text {
                // Baseline-aligned, not center-aligned: "July 26" carries a
                // descender, so centering the two boxes leaves the icon
                // sitting visibly low against the digits.
                anchors.baseline: heroDate.baseline
                text: "󰃭"
                color: heroMouse.containsMouse
                  ? Style.hoverStateColor(root.contentForeground, Color.accent)
                  : root.contentForeground
                font.family: root.contentFontFamily
                // Decorative, and deliberately outside the Style.font.*
                // scale. Sized so the glyph reads at the cap height of the
                // date beside it rather than towering over it.
                font.pixelSize: 48
              }

              Text {
                id: heroDate
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.formatDate(root.today, "MMMM d")
                color: heroMouse.containsMouse
                  ? Style.hoverStateColor(root.contentForeground, Color.accent)
                  : root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: 52
                font.bold: true
              }
            }

            MouseArea {
              id: heroMouse
              x: heroRow.x
              y: heroRow.y
              width: heroRow.width
              height: heroRow.height
              enabled: !root.viewingCurrentMonth
              hoverEnabled: enabled
              cursorShape: Qt.PointingHandCursor
              onClicked: root.goToToday()

              PanelToolTip {
                visible: heroMouse.containsMouse
                text: "Back to today"
                fontFamily: root.contentFontFamily
              }
            }
          }

          // ---- Year progress, doubling as the rule under the hero:
          //      a plain hairline said nothing, and whole days done
          //      over days in the year says the same thing louder.
          Item {
            width: parent.width
            height: yearBlock.y + yearBlock.height

            Item {
              id: yearBlock
              y: Style.space(6)
              anchors.horizontalCenter: parent.horizontalCenter
              width: gridColumn.width
              height: Math.max(yearLabel.implicitHeight, Style.space(10))

              TapHandler {
                enabled: !root.editingLife
                onDoubleTapped: root.startEditingLife()
              }

              Row {
                visible: root.editingLife
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(10)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: "BORN"
                  color: Qt.darker(root.contentForeground, 1.5)
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.letterSpacing: 1
                }

                TextField {
                  id: bornField
                  width: Style.space(70)
                  anchors.verticalCenter: parent.verticalCenter
                  placeholderText: "year"
                  foreground: root.contentForeground
                  font.family: root.contentFontFamily
                  inputMethodHints: Qt.ImhDigitsOnly

                  Keys.onPressed: function(event) { root.handleLifeKey(event, expectancyField) }
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.verticalCenterOffset: 0
                  leftPadding: Style.space(6)
                  text: "LIVE TO"
                  color: Qt.darker(root.contentForeground, 1.5)
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.letterSpacing: 1
                }

                TextField {
                  id: expectancyField
                  width: Style.space(60)
                  anchors.verticalCenter: parent.verticalCenter
                  placeholderText: "90"
                  foreground: root.contentForeground
                  font.family: root.contentFontFamily
                  inputMethodHints: Qt.ImhDigitsOnly

                  Keys.onPressed: function(event) { root.handleLifeKey(event, bornField) }
                }
              }

              Text {
                id: yearLabel
                visible: !root.editingLife
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.today.getFullYear()
                color: Qt.darker(root.contentForeground, 1.5)
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 1
              }

              Text {
                id: yearPercent
                visible: !root.editingLife
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.yearDonePercent + "%"
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Rectangle {
                id: yearTrack
                visible: !root.editingLife
                anchors.left: yearLabel.right
                anchors.right: yearPercent.left
                anchors.leftMargin: Style.space(12)
                anchors.rightMargin: Style.space(12)
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(6)
                radius: Style.cornerRadius > 0 ? height / 2 : 0
                color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)

                Rectangle {
                  width: Math.round(parent.width * root.yearDone)
                  height: parent.height
                  radius: parent.radius
                  color: Style.selectedStateColor(root.contentForeground, Color.accent)

                  Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                }
              }
            }
          }

          // ---- Memento mori. Only here once someone has gone looking and
          //      given an age; the same rail as the year above it, measured
          //      against a nominal lifetime.
          Item {
            visible: root.birthYear > 0
            width: parent.width
            height: visible ? lifeBlock.height : 0

            Item {
              id: lifeBlock
              anchors.horizontalCenter: parent.horizontalCenter
              width: gridColumn.width
              height: Math.max(lifeLabel.implicitHeight, Style.space(10))

              Text {
                id: lifeLabel
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "LIFE"
                color: Qt.darker(root.contentForeground, 1.5)
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
                font.letterSpacing: 1
              }

              Text {
                id: lifePercent
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.lifeDonePercent + "%"
                color: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Rectangle {
                anchors.left: lifeLabel.right
                anchors.right: lifePercent.left
                anchors.leftMargin: Style.space(12)
                anchors.rightMargin: Style.space(12)
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(6)
                radius: Style.cornerRadius > 0 ? height / 2 : 0
                color: Qt.rgba(root.contentForeground.r, root.contentForeground.g, root.contentForeground.b, 0.12)

                Rectangle {
                  width: Math.round(parent.width * root.lifeDone)
                  height: parent.height
                  radius: parent.radius
                  color: Style.selectedStateColor(root.contentForeground, Color.accent)

                  Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                }
              }

              TapHandler {
                onDoubleTapped: root.clearLife()
              }

              MouseArea {
                id: lifeMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton

                PanelToolTip {
                  visible: lifeMouse.containsMouse
                  text: "Memento Mori"
                  fontFamily: root.contentFontFamily
                }
              }
            }
          }

          // ---- Month grid: week numbers down a gutter on the left, then
          //      the seven day columns. Always six rows, so the popup is
          //      exactly as tall in February as it is in August.
          Item {
            width: parent.width
            height: gridColumn.y + gridColumn.height

            WheelHandler {
              onWheel: function(event) {
                // Horizontal wheels and touchpad side-scrolls report y === 0;
                // without this they would every one read as "next month".
                if (event.angleDelta.y === 0) return
                root.moveMonth(event.angleDelta.y > 0 ? -1 : 1)
              }
            }

            Column {
              id: gridColumn
              // The meter above is a solid rule; the grid needs room to
              // read as its own block rather than hanging off it.
              y: Style.space(18)
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(3)

              Row {
                id: headerRow
                spacing: root.cellSpacing

                // The week-number heading doubles as the week-start toggle.
                // It is the one control in the panel whose meaning is not
                // self-evident, so it carries a tooltip naming the day the
                // click will switch to.
                Rectangle {
                  width: root.weekColumnWidth
                  height: Style.space(16)
                  radius: Style.cornerRadius
                  color: weekStartMouse.containsMouse
                    ? Style.hoverFillFor(root.contentForeground, Color.accent)
                    : "transparent"

                  Text {
                    anchors.centerIn: parent
                    text: "W"
                    color: weekStartMouse.containsMouse
                      ? Style.hoverStateColor(root.contentForeground, Color.accent)
                      : Qt.darker(root.contentForeground, 1.9)
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                    font.letterSpacing: 1
                    font.bold: true
                  }

                  MouseArea {
                    id: weekStartMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleWeekStart()
                  }

                  PanelToolTip {
                    visible: weekStartMouse.containsMouse
                    text: "Start weeks on " + root.nextWeekStartLabel
                    fontFamily: root.contentFontFamily
                  }
                }

                Item {
                  width: root.gutterWidth
                  height: Style.space(16)
                }

                Repeater {
                  model: root.weekdays

                  Text {
                    required property var modelData
                    width: root.cellWidth
                    height: Style.space(16)
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: root.weekdayLabel(modelData)
                    color: Qt.darker(root.contentForeground, 1.5)
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                    font.letterSpacing: 1
                    font.bold: true
                  }
                }
              }

              Repeater {
                model: root.weeks

                Row {
                  required property var modelData
                  spacing: root.cellSpacing

                  Text {
                    width: root.weekColumnWidth
                    height: root.cellHeight
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: modelData.week
                    color: Qt.darker(root.contentForeground, 1.9)
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Item {
                    width: root.gutterWidth
                    height: root.cellHeight
                  }

                  Repeater {
                    model: modelData.days

                    Rectangle {
                      id: dayCell
                      required property var modelData

                      readonly property bool isToday: modelData.today
                      readonly property bool isSelected: modelData.key === root.selectedDateKey
                      readonly property bool dayHasNotes: root.notesRevision >= 0 && Model.hasNotes(root.notesData, modelData.key)

                      width: root.cellWidth
                      height: root.cellHeight
                      radius: Style.cornerRadius
                      color: isSelected
                        ? Style.selectionFillFor(root.contentForeground, Color.accent)
                        : (cellMouse.containsMouse
                          ? Style.hoverFillFor(root.contentForeground, Color.accent)
                          : "transparent")

                      border.width: isSelected || isToday ? Style.spacing.hairline : 0
                      border.color: isSelected
                        ? Color.accent
                        : Style.normalBorderFor(root.contentForeground, Color.accent)

                      Behavior on color { ColorAnimation { duration: 60 } }

                      Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: dayCell.dayHasNotes ? -Style.space(3) : 0
                        text: modelData.day
                        color: dayCell.isSelected
                          ? Color.accent
                          : (modelData.inMonth
                            ? (modelData.weekend ? Qt.darker(root.contentForeground, 1.45) : root.contentForeground)
                            : Qt.darker(root.contentForeground, 2.2))
                        font.family: root.contentFontFamily
                        font.pixelSize: Style.font.body
                        font.bold: dayCell.isToday || dayCell.isSelected
                      }

                      // Indicator dot for days with notes
                      Rectangle {
                        visible: dayCell.dayHasNotes
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Style.space(3)
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Style.space(4)
                        height: Style.space(4)
                        radius: Style.space(2)
                        color: dayCell.isSelected
                          ? Color.accent
                          : (modelData.inMonth ? Color.accent : Qt.darker(Color.accent, 1.6))
                      }

                      MouseArea {
                        id: cellMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectDate(modelData.year, modelData.month, modelData.day)
                      }

                      PanelToolTip {
                        visible: cellMouse.containsMouse && dayCell.dayHasNotes && !dayCell.isSelected
                        text: root.notesTooltipFor(modelData.key)
                        fontFamily: root.contentFontFamily
                      }
                    }
                  }
                }
              }
            }

            // Hairline down the week-number gutter, drawn only beside the
            // day rows so it does not cut through the header band.
            Rectangle {
              x: gridColumn.x + root.weekColumnWidth + root.cellSpacing + Math.round((root.gutterWidth - width) / 2)
              y: gridColumn.y + headerRow.height + gridColumn.spacing
              width: Style.spacing.hairline
              height: gridColumn.height - headerRow.height - gridColumn.spacing
              color: root.contentForeground
              opacity: 0.1
            }
          }

          // ---- Month stepping, spanning the grid it drives. The chevrons
          //      sit on the grid's outer bounds, the same edges the year
          //      rail above uses, so the row reads as the panel's other
          //      full-width rail instead of a cluster floating in space.
          //      The label is centered and fixed-width, so it holds still
          //      from "MAY" to "SEPTEMBER".
          Item {
            width: parent.width
            height: monthNav.height

            Item {
              id: monthNav
              anchors.horizontalCenter: parent.horizontalCenter
              width: gridColumn.width
              height: monthLabel.implicitHeight + Style.space(10)

              Text {
                id: monthLabel
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                // Fixed width so the chevrons hold still between a
                // "MAY 2026" and a "SEPTEMBER 2026".
                width: Style.space(130)
                horizontalAlignment: Text.AlignHCenter
                text: Qt.formatDate(root.viewDate, "MMMM yyyy").toUpperCase()
                color: Qt.darker(root.contentForeground, 1.4)
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.body
                font.letterSpacing: 1
              }

              PanelActionButton {
                // Pulled out by the button's own padding so the glyph, not
                // its hit box, lines up with the "2026" on the year rail.
                anchors.left: parent.left
                anchors.leftMargin: -Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰅁"
                tooltipText: "Previous month"
                foreground: root.contentForeground
                fontFamily: root.contentFontFamily
                onClicked: root.moveMonth(-1)
              }

              PanelActionButton {
                anchors.right: parent.right
                anchors.rightMargin: -Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰅂"
                tooltipText: "Next month"
                foreground: root.contentForeground
                fontFamily: root.contentFontFamily
                onClicked: root.moveMonth(1)
              }
            }
          }

          // ---- Divider between calendar grid and notes section
          PanelSeparator {
            anchors.horizontalCenter: parent.horizontalCenter
            width: gridColumn.width
            foreground: root.contentForeground
            strength: 0.15
          }

          // ---- Notes section for the selected day
          Column {
            id: notesSection
            anchors.horizontalCenter: parent.horizontalCenter
            width: gridColumn.width
            spacing: Style.space(8)

            // Header: Selected Date + Badge + Count
            Item {
              width: parent.width
              height: Math.max(headerRowLeft.implicitHeight, Style.space(24))

              Row {
                id: headerRowLeft
                anchors.left: parent.left
                anchors.right: noteCountText.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: "󰠮"
                  color: Color.accent
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.title
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: root.selectedDateLabel
                  color: root.contentForeground
                  font.family: root.contentFontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  elide: Text.ElideRight
                }

                Rectangle {
                  visible: root.selectedDateKey === root.todayKey
                  anchors.verticalCenter: parent.verticalCenter
                  width: todayBadgeText.implicitWidth + Style.space(10)
                  height: Style.space(16)
                  radius: Style.cornerRadius > 0 ? Style.space(8) : 0
                  color: Style.selectionFillFor(root.contentForeground, Color.accent)

                  Text {
                    id: todayBadgeText
                    anchors.centerIn: parent
                    text: "TODAY"
                    color: Color.accent
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                    font.letterSpacing: 0.5
                  }
                }
              }

              Text {
                id: noteCountText
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.selectedDayNotes.length === 0
                  ? "No notes"
                  : (root.selectedDayNotes.length === 1 ? "1 note" : (root.selectedDayNotes.length + " notes"))
                color: Qt.darker(root.contentForeground, 1.7)
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
              }
            }

            // Existing notes list for the day
            Column {
              id: notesList
              width: parent.width
              spacing: Style.space(4)
              visible: root.selectedDayNotes.length > 0

              Repeater {
                model: root.selectedDayNotes

                Item {
                  id: noteItem
                  required property var modelData
                  required property int index

                  readonly property bool isEditingThis: root.editingNoteId === modelData.id
                  readonly property bool hasTime: !!(modelData && modelData.time)
                  width: notesList.width
                  height: isEditingThis ? inlineEditRow.implicitHeight : Math.max(noteDisplayRow.implicitHeight, Style.space(28))

                  // Inline editing row
                  Row {
                    id: inlineEditRow
                    visible: noteItem.isEditingThis
                    width: parent.width
                    spacing: Style.space(4)

                    // Circular clock button for inline editing
                    Rectangle {
                      id: editTimeBtn
                      width: editTimeBtnRow.implicitWidth + Style.space(12)
                      height: inlineEditField.height
                      radius: Style.cornerRadius
                      color: root.editSelectedTime
                        ? Style.selectionFillFor(root.contentForeground, Color.accent)
                        : (editTimeBtnMouse.containsMouse
                          ? Style.hoverFillFor(root.contentForeground, Color.accent)
                          : "transparent")
                      border.width: Style.spacing.hairline
                      border.color: root.editSelectedTime
                        ? Color.accent
                        : Style.normalBorderFor(root.contentForeground, Color.accent)

                      Row {
                        id: editTimeBtnRow
                        anchors.centerIn: parent
                        spacing: Style.space(4)

                        Text {
                          anchors.verticalCenter: parent.verticalCenter
                          text: root.editSelectedTime ? "󰂚" : "󰥔"
                          color: root.editSelectedTime ? Color.accent : Qt.darker(root.contentForeground, 1.6)
                          font.family: root.contentFontFamily
                          font.pixelSize: Style.font.caption
                        }

                        Text {
                          anchors.verticalCenter: parent.verticalCenter
                          text: root.editSelectedTime ? Model.formatDisplayTime(root.editSelectedTime, root.use12HourTime) : "Time"
                          color: root.editSelectedTime ? Color.accent : Qt.darker(root.contentForeground, 1.4)
                          font.family: root.contentFontFamily
                          font.pixelSize: Style.font.bodySmall
                          font.bold: !!root.editSelectedTime
                        }
                      }

                      MouseArea {
                        id: editTimeBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openTimePickerForEdit(root.editSelectedTime)
                      }
                    }

                    TextField {
                      id: inlineEditField
                      width: parent.width - editTimeBtn.width - saveEditBtn.width - cancelEditBtn.width - Style.space(12)
                      text: modelData.text
                      foreground: root.contentForeground
                      font.family: root.contentFontFamily
                      font.pixelSize: Style.font.bodySmall
                      verticalPadding: Style.space(4)

                      onActiveFocusChanged: {
                        if (activeFocus) root.activeInput = inlineEditField
                        else if (root.activeInput === inlineEditField) root.activeInput = null
                      }

                      Component.onCompleted: {
                        if (noteItem.isEditingThis) {
                          forceActiveFocus()
                          selectAll()
                        }
                      }

                      Keys.onReturnPressed: function(event) {
                        root.saveEditedEvent(modelData.id, inlineEditField.text, root.editSelectedTime)
                        event.accepted = true
                      }
                      Keys.onEnterPressed: function(event) {
                        root.saveEditedEvent(modelData.id, inlineEditField.text, root.editSelectedTime)
                        event.accepted = true
                      }
                      Keys.onEscapePressed: function(event) {
                        root.cancelEditingNote()
                        event.accepted = true
                      }
                    }

                    PanelActionButton {
                      id: saveEditBtn
                      iconText: "󰄬"
                      tooltipText: "Save"
                      foreground: root.contentForeground
                      hoverColor: Color.accent
                      fontFamily: root.contentFontFamily
                      fontSize: Style.font.caption
                      size: Style.space(24)
                      onClicked: root.saveEditedEvent(modelData.id, inlineEditField.text, root.editSelectedTime)
                    }

                    PanelActionButton {
                      id: cancelEditBtn
                      iconText: "󰅖"
                      tooltipText: "Cancel"
                      foreground: root.contentForeground
                      hoverColor: Qt.darker(root.contentForeground, 1.5)
                      fontFamily: root.contentFontFamily
                      fontSize: Style.font.caption
                      size: Style.space(24)
                      onClicked: root.cancelEditingNote()
                    }
                  }

                  // Note display row
                  Rectangle {
                    id: noteDisplayRow
                    visible: !noteItem.isEditingThis
                    width: parent.width
                    implicitHeight: Math.max(noteContentRow.implicitHeight + Style.space(8), Style.space(28))
                    radius: Style.cornerRadius
                    color: noteMouse.containsMouse
                      ? Style.hoverFillFor(root.contentForeground, Color.accent)
                      : "transparent"

                    Behavior on color { ColorAnimation { duration: 60 } }

                    Item {
                      id: noteContentRow
                      anchors.left: parent.left
                      anchors.leftMargin: Style.space(8)
                      anchors.right: noteItemActions.left
                      anchors.rightMargin: Style.space(6)
                      anchors.verticalCenter: parent.verticalCenter
                      implicitHeight: Math.max(noteText.implicitHeight, noteItem.hasTime ? Style.space(20) : 0)

                      Row {
                        anchors.fill: parent
                        spacing: Style.space(8)

                        // If timed event: show pill badge with bell / time
                        Rectangle {
                          visible: noteItem.hasTime
                          anchors.verticalCenter: parent.verticalCenter
                          width: timeBadgeRow.implicitWidth + Style.space(10)
                          height: Style.space(20)
                          radius: Style.cornerRadius > 0 ? Style.space(4) : 0
                          color: Style.selectionFillFor(root.contentForeground, Color.accent)
                          border.width: Style.spacing.hairline
                          border.color: Color.accent

                          Row {
                            id: timeBadgeRow
                            anchors.centerIn: parent
                            spacing: Style.space(4)

                            Text {
                              anchors.verticalCenter: parent.verticalCenter
                              text: "󰂚"
                              color: Color.accent
                              font.family: root.contentFontFamily
                              font.pixelSize: Style.font.caption
                            }

                            Text {
                              anchors.verticalCenter: parent.verticalCenter
                              text: modelData.time ? Model.formatDisplayTime(modelData.time, root.use12HourTime) : ""
                              color: Color.accent
                              font.family: root.contentFontFamily
                              font.pixelSize: Style.font.caption
                              font.bold: true
                            }
                          }
                        }

                        // If all-day note: show bullet
                        Text {
                          visible: !noteItem.hasTime
                          anchors.top: parent.top
                          anchors.topMargin: Style.space(1)
                          text: "•"
                          color: Color.accent
                          font.family: root.contentFontFamily
                          font.pixelSize: Style.font.body
                          font.bold: true
                        }

                        Text {
                          id: noteText
                          anchors.verticalCenter: parent.verticalCenter
                          width: parent.width - (noteItem.hasTime ? (timeBadgeRow.implicitWidth + Style.space(18)) : Style.space(16))
                          text: modelData.text
                          color: root.contentForeground
                          font.family: root.contentFontFamily
                          font.pixelSize: Style.font.body
                          wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        }
                      }
                    }

                    Row {
                      id: noteItemActions
                      anchors.right: parent.right
                      anchors.rightMargin: Style.space(4)
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(2)
                      opacity: noteMouse.containsMouse ? 1.0 : 0.4

                      Behavior on opacity { NumberAnimation { duration: 80 } }

                      PanelActionButton {
                        iconText: "󰏫"
                        tooltipText: "Edit event"
                        foreground: root.contentForeground
                        hoverColor: Color.accent
                        fontFamily: root.contentFontFamily
                        fontSize: Style.font.caption
                        size: Style.space(22)
                        onClicked: {
                          root.startEditingNote(modelData.id)
                          Qt.callLater(function() {
                            if (inlineEditField) {
                              inlineEditField.forceActiveFocus()
                              inlineEditField.selectAll()
                            }
                          })
                        }
                      }

                      PanelActionButton {
                        iconText: "󰆴"
                        tooltipText: "Delete event"
                        foreground: root.contentForeground
                        hoverColor: Color.urgent
                        fontFamily: root.contentFontFamily
                        fontSize: Style.font.caption
                        size: Style.space(22)
                        onClicked: root.deleteNote(modelData.id)
                      }
                    }

                    MouseArea {
                      id: noteMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      acceptedButtons: Qt.NoButton
                    }
                  }
                }
              }
            }

            // Input row to add a new event or note
            Row {
              id: addNoteRow
              width: parent.width
              spacing: Style.space(6)

              function commitNewEvent() {
                var rawText = newNoteInput.text.trim()
                var explicitTime = root.pendingTime
                if (!rawText) return

                var parsed = Model.extractTimeAndTitle(rawText, explicitTime)
                root.addEventForDate(root.selectedDateKey, parsed.title, parsed.time, true)

                newNoteInput.text = ""
                root.pendingTime = ""
                newNoteInput.forceActiveFocus()
              }

              // Circular Clock Time Picker Trigger Button
              Rectangle {
                id: timePickerTriggerBtn
                width: timeTriggerRow.implicitWidth + Style.space(14)
                height: Math.max(Style.space(28), newNoteInput.height)
                radius: Style.cornerRadius
                color: root.pendingTime
                  ? Style.selectionFillFor(root.contentForeground, Color.accent)
                  : (timeTriggerMouse.containsMouse
                    ? Style.hoverFillFor(root.contentForeground, Color.accent)
                    : "transparent")
                border.width: Style.spacing.hairline
                border.color: root.pendingTime
                  ? Color.accent
                  : Style.normalBorderFor(root.contentForeground, Color.accent)

                Behavior on color { ColorAnimation { duration: 60 } }

                Row {
                  id: timeTriggerRow
                  anchors.centerIn: parent
                  spacing: Style.space(5)

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.pendingTime ? "󰂚" : "󰥔"
                    color: root.pendingTime ? Color.accent : Qt.darker(root.contentForeground, 1.6)
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.pendingTime
                      ? Model.formatDisplayTime(root.pendingTime, root.use12HourTime)
                      : "Time"
                    color: root.pendingTime ? Color.accent : Qt.darker(root.contentForeground, 1.4)
                    font.family: root.contentFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: !!root.pendingTime
                  }
                }

                MouseArea {
                  id: timeTriggerMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.openTimePickerForNew()
                }

                PanelToolTip {
                  visible: timeTriggerMouse.containsMouse && !root.timePickerModalOpen
                  text: root.pendingTime ? "Change or clear reminder time" : "Pick reminder time (circular clock)"
                  fontFamily: root.contentFontFamily
                }
              }

              // Event / Note text
              TextField {
                id: newNoteInput
                width: parent.width - timePickerTriggerBtn.width - addNoteActionBtn.width - Style.space(12)
                placeholderText: (root.selectedDateKey === root.todayKey ? "Add note or event for today" : ("Add for " + Qt.formatDate(root.selectedDate, "MMM d"))) + "... (Enter to add)"
                foreground: root.contentForeground
                font.family: root.contentFontFamily
                font.pixelSize: Style.font.bodySmall
                verticalPadding: Style.space(5)

                onActiveFocusChanged: {
                  if (activeFocus) root.activeInput = newNoteInput
                  else if (root.activeInput === newNoteInput) root.activeInput = null
                }

                Keys.onReturnPressed: function(event) {
                  addNoteRow.commitNewEvent()
                  event.accepted = true
                }
                Keys.onEnterPressed: function(event) {
                  addNoteRow.commitNewEvent()
                  event.accepted = true
                }
                Keys.onEscapePressed: function(event) {
                  if (text.length > 0) {
                    text = ""
                  } else {
                    focus = false
                    if (keyCatcher) keyCatcher.forceActiveFocus()
                  }
                  event.accepted = true
                }
              }

              PanelActionButton {
                id: addNoteActionBtn
                iconText: "󰐕"
                tooltipText: "Add event or note"
                foreground: root.contentForeground
                hoverColor: Color.accent
                fontFamily: root.contentFontFamily
                bordered: true
                enabled: newNoteInput.text.trim().length > 0
                size: Math.max(Style.space(28), newNoteInput.height)
                onClicked: addNoteRow.commitNewEvent()
              }
            }
          }
        }
      }
    }

    // ---- Google Pixel Clock Time Picker Modal Overlay
    Rectangle {
      id: timePickerScrim
      visible: root.timePickerModalOpen
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.65)
      z: 100

      MouseArea {
        anchors.fill: parent
        onClicked: root.closeTimePicker()
      }

      TimePicker {
        id: timePickerComponent
        anchors.centerIn: parent
        foreground: root.contentForeground
        accent: Color.accent
        fontFamily: root.contentFontFamily
        use12Hour: root.use12HourTime

        onTimeSelected: function(t24, disp) {
          if (root.timePickerTarget === "new") {
            root.pendingTime = t24
          } else if (root.timePickerTarget === "edit") {
            root.editSelectedTime = t24
          }
          root.closeTimePicker()
        }

        onClearRequested: {
          if (root.timePickerTarget === "new") {
            root.pendingTime = ""
          } else if (root.timePickerTarget === "edit") {
            root.editSelectedTime = ""
          }
          root.closeTimePicker()
        }

        onCancelled: {
          root.closeTimePicker()
        }
      }
    }
  }
}
