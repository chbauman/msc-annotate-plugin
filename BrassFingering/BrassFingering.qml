import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import MuseScore 3.0
import Muse.Ui
import Muse.UiComponents as MU
import "fingerings.js" as Brass

MuseScore {
    id: root
    version: "1.0.0"
    title: "Brass Fingering"
    description: "Annotate notes with valve fingerings or trombone slide positions"
    categoryCode: "composing-arranging-tools"
    menuPath: "Plugins.Brass Fingering"
    requiresScore: true
    pluginType: "dock"
    dockArea: "right"

    implicitWidth: 240
    implicitHeight: panel.implicitHeight + 20

    // First combo entry is "auto", then one entry per preset in Brass.INSTRUMENTS.
    property var instrumentModel: {
        var m = [{ text: qsTr("Auto (from staff instrument)"), id: "auto" }];
        for (var i = 0; i < Brass.INSTRUMENTS.length; i++)
            m.push({ text: Brass.INSTRUMENTS[i].name, id: Brass.INSTRUMENTS[i].id });
        return m;
    }

    property string status: ""
    property int fontSize: 9
    property bool placeAbove: false

    function instrumentIdOfStaff(staffIdx) {
        try {
            var c = curScore.newCursor();
            c.staffIdx = staffIdx;
            c.voice = 0;
            c.rewind(Cursor.SCORE_START);
            var part = c.element ? c.element.staff.part : null;
            if (!part)
                return "";
            if (part.instrumentId)
                return part.instrumentId;
            if (part.instruments && part.instruments.length > 0)
                return part.instruments[0].instrumentId;
        } catch (e) {
            console.log("instrument lookup failed: " + e);
        }
        return "";
    }

    function presetForStaff(staffIdx) {
        var sel = instrumentModel[instrumentBox.currentIndex].id;
        if (sel !== "auto")
            return Brass.instrumentById(sel);
        var iid = instrumentIdOfStaff(staffIdx);
        console.log("staff " + staffIdx + " instrumentId '" + iid + "'");
        return Brass.instrumentById(Brass.detectInstrument(iid));
    }

    // An explicit part wins over the selection's staves; a range selection still limits the ticks.
    // Otherwise: the selected staves, or the whole score.
    function targetRange() {
        var r = { first: 0, last: curScore.nstaves - 1, startTick: 0, endTick: -1 };
        var sel = curScore.selection;
        var part = partModel[partBox.currentIndex];
        var rangeSel = sel && sel.isRange;
        if (rangeSel) {
            r.first = sel.startStaff;
            r.last = sel.endStaff - 1;
            r.startTick = sel.startSegment ? sel.startSegment.tick : 0;
            r.endTick = sel.endSegment ? sel.endSegment.tick : -1;
        }
        if (part && part.last >= 0) {
            r.first = part.first;
            r.last = part.last;
        }
        return r;
    }

    property int removedCount: 0

    function removeOurs(segment, track) {
        var ann = segment.annotations;
        for (var i = ann.length - 1; i >= 0; i--) {
            var a = ann[i];
            if (a.track !== track || a.type !== Element.STAFF_TEXT)
                continue;
            if (Brass.isOurText(a.text)) {
                removeElement(a);
                removedCount++;
            } else {
                console.log("kept staff text: " + JSON.stringify("" + a.text));
            }
        }
    }

    // Lyrics we may have added: a single digit, or digits joined by "/".
    function removeOurLyrics(chord) {
        var ly = chord.lyrics;
        for (var i = ly.length - 1; i >= 0; i--) {
            if (/^[0-7](\/[0-4])*$/.test(Brass.plainText(ly[i].text))) {
                removeElement(ly[i]);
                removedCount++;
            }
        }
    }

    // Lines to write for a chord. fings: one fingering per note, top note first ("" = leave blank).
    // Single note: stacked = one digit per line, otherwise "1/3".
    // Chord: one line per note in "1/3" form, so each line belongs to one note.
    function fingeringLines(inst, fings) {
        if (fings.length === 1)
            return stackBox.checked && inst.kind === "valves" ? fings[0].split("")
                                                              : [Brass.formatText(inst, fings[0], false)];
        var lines = [];
        for (var i = 0; i < fings.length; i++)
            lines.push(Brass.formatText(inst, fings[i], false));
        return lines;
    }

    // One lyric per line on its own verse, so lines align under the note. Blank lines keep
    // their verse slot empty so the remaining lines stay aligned with their notes.
    function addAsLyrics(cursor, parts) {
        for (var v = 0; v < parts.length; v++) {
            if (parts[v] === "")
                continue;
            var l = newElement(Element.LYRICS);
            l.text = parts[v];
            l.verse = v;
            l.fontSize = root.fontSize;
            cursor.add(l);
        }
    }

    // One entry per part, plus "all" first. Rebuilt whenever the dropdown is opened.
    property var partModel: [{ text: qsTr("All parts"), first: 0, last: -1 }]

    function refreshParts() {
        var m = [{ text: qsTr("All parts / selection"), first: 0, last: -1 }];
        try {
            var parts = curScore.parts;
            for (var i = 0; i < parts.length; i++) {
                var p = parts[i];
                var name = p.longName || p.partName || p.shortName || qsTr("Part %1").arg(i + 1);
                m.push({ text: name, first: Math.floor(p.startTrack / 4), last: Math.floor((p.endTrack - 1) / 4) });
            }
        } catch (e) {
            console.log("part listing failed: " + e);
        }
        // Only swap the model when the parts actually changed, so an open dropdown isn't reset.
        if (JSON.stringify(m) === JSON.stringify(partModel))
            return;
        var keep = partBox.currentIndex;
        partModel = m;
        partBox.currentIndex = keep < m.length ? keep : 0;
    }

    onRun: refreshParts()

    // Remember display options between sessions. Part, instrument and valves are left out on
    // purpose: they depend on the score being edited.
    Settings {
        category: "Brass Fingering"
        property alias asLyrics: lyricsBox.checked
        property alias placeAbove: root.placeAbove
        property alias fontSize: root.fontSize
        property alias stackVertically: stackBox.checked
        property alias repeatMode: repeatBox.currentIndex
    }

    // add = true: (re)write annotations; add = false: only remove them.
    function process(add) {
        refreshParts();
        var r = targetRange();
        var done = 0, skipped = 0, staves = 0, unknown = 0;
        var fourValves = valveBox.currentIndex === 1;
        removedCount = 0;

        curScore.startCmd();
        for (var staff = r.first; staff <= r.last; staff++) {
            var inst = presetForStaff(staff);
            if (add && !inst) {
                unknown++;
                continue;
            }
            staves++;
            // One cursor per voice: used to find the first segment and to add elements to a
            // voice's track. Cursors only advance forward, matching the segment walk below.
            var cursors = [];
            var seg = null;
            for (var voice = 0; voice < 4; voice++) {
                var c = curScore.newCursor();
                c.staffIdx = staff;
                c.voice = voice;
                c.rewindToTick(r.startTick);
                cursors.push(c);
                if (c.segment && (!seg || c.segment.tick < seg.tick))
                    seg = c.segment;
            }
            var baseTrack = staff * 4;
            var last = "";
            var measureTick = -1;

            // Walk every segment of the staff; all voices at the same tick are treated as one chord.
            while (seg && (r.endTick < 0 || seg.tick < r.endTick)) {
                // "Within bar" mode: forget the previous fingering at each new measure.
                var m = seg.parent;
                var mt = (m && m.firstSegment) ? m.firstSegment.tick : -1;
                if (mt !== measureTick) {
                    measureTick = mt;
                    if (repeatBox.currentIndex === 1)
                        last = "";
                }

                var notes = [];
                var anchorVoice = -1;   // voice whose chord carries the annotation
                for (var v = 0; v < 4; v++) {
                    removeOurs(seg, baseTrack + v);
                    var el = seg.elementAt(baseTrack + v);
                    if (!el || el.type !== Element.CHORD)
                        continue;
                    removeOurLyrics(el);
                    if (anchorVoice < 0)
                        anchorVoice = v;
                    for (var i = 0; i < el.notes.length; i++)
                        notes.push(el.notes[i]);
                }

                if (add && notes.length > 0) {
                    // Every note of all voices, top note first (same order as on the staff).
                    notes.sort(function(a, b) { return b.pitch - a.pitch; });

                    // shown: what gets written (tied/out-of-range notes blank);
                    // f: key of the whole chord's fingering, used for the repeat rules.
                    var fings = [], shown = [], attacked = 0;
                    for (var k = 0; k < notes.length; k++) {
                        var nf = Brass.fingering(inst, notes[k].pitch, fourValves);
                        if (nf === "")
                            skipped++;
                        fings.push(nf);
                        var show = nf !== "" && !notes[k].tieBack;
                        shown.push(show ? nf : "");
                        if (show)
                            attacked++;
                    }
                    var f = fings.join("|");
                    if (attacked === 0) {
                        // all notes tied or out of range: no new fingering, and it doesn't
                        // count as "shown" for the within-bar rule (the next attack still gets one)
                    } else {
                        if (repeatBox.currentIndex === 0 || f !== last) {
                            var cursor = cursors[anchorVoice];
                            while (cursor.segment && cursor.tick < seg.tick)
                                cursor.next();
                            var lines = fingeringLines(inst, shown);
                            if (lyricsBox.checked) {
                                addAsLyrics(cursor, lines);
                            } else {
                                var t = newElement(Element.STAFF_TEXT);
                                t.text = lines.join("\n");
                                t.placement = root.placeAbove ? Placement.ABOVE : Placement.BELOW;
                                t.fontSize = root.fontSize;
                                cursor.add(t);
                            }
                            done++;
                        }
                        last = f;
                    }
                }
                seg = seg.next;
            }
        }
        curScore.endCmd();

        if (add) {
            status = qsTr("%1 fingerings added").arg(done)
                + (skipped ? qsTr(", %1 notes out of range").arg(skipped) : "")
                + (unknown ? qsTr(", %1 staves skipped (unknown instrument)").arg(unknown) : "");
        } else {
            status = qsTr("%1 fingerings removed").arg(removedCount);
        }
    }

    // Theme-aware panel: Muse.UiComponents controls follow MuseScore's light/dark/high-contrast theme.
    Rectangle {
        anchors.fill: parent
        color: ui.theme.backgroundPrimaryColor
    }

    ColumnLayout {
        id: panel
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
        spacing: 8

        MU.StyledTextLabel { text: qsTr("Part"); Layout.fillWidth: true; horizontalAlignment: Text.AlignLeft }
        MU.StyledDropdown {
            id: partBox
            Layout.fillWidth: true
            model: partModel
            currentIndex: 0
            onActivated: function(index, value) { currentIndex = index }
            // Parts can change while the dock stays open; re-read them when the mouse comes near.
            HoverHandler { onHoveredChanged: if (hovered) refreshParts() }
        }

        MU.StyledTextLabel { text: qsTr("Instrument"); Layout.fillWidth: true; horizontalAlignment: Text.AlignLeft }
        MU.StyledDropdown {
            id: instrumentBox
            Layout.fillWidth: true
            model: instrumentModel
            currentIndex: 0
            onActivated: function(index, value) { currentIndex = index }
        }

        MU.StyledTextLabel {
            text: qsTr("Valves")
            visible: valveBox.visible
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignLeft
        }
        MU.StyledDropdown {
            id: valveBox
            Layout.fillWidth: true
            model: [{ text: qsTr("3 valves"), value: 3 }, { text: qsTr("4 valves"), value: 4 }]
            currentIndex: 0
            onActivated: function(index, value) { currentIndex = index }
            // Only euphonium and tuba presets have a 4th valve.
            visible: {
                var id = instrumentModel[instrumentBox.currentIndex].id;
                if (id === "auto")
                    return true;
                var p = Brass.instrumentById(id);
                return p && p.fourthValve;
            }
        }

        MU.CheckBox {
            id: lyricsBox
            Layout.fillWidth: true
            text: qsTr("Insert as lyrics (aligned under notes)")
            checked: true
            onClicked: checked = !checked
        }

        MU.StyledTextLabel {
            text: qsTr("Position")
            enabled: !lyricsBox.checked
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignLeft
        }
        RowLayout {
            enabled: !lyricsBox.checked
            spacing: 12
            MU.RoundedRadioButton {
                text: qsTr("Below")
                checked: !root.placeAbove
                onToggled: root.placeAbove = false
            }
            MU.RoundedRadioButton {
                text: qsTr("Above")
                checked: root.placeAbove
                onToggled: root.placeAbove = true
            }
        }

        RowLayout {
            spacing: 8
            MU.StyledTextLabel { text: qsTr("Font size") }
            MU.IncrementalPropertyControl {
                Layout.preferredWidth: 80
                currentValue: root.fontSize
                decimals: 0
                step: 1
                minValue: 4
                maxValue: 24
                onValueEdited: function(newValue) { root.fontSize = Math.round(newValue) }
            }
        }

        MU.CheckBox {
            id: stackBox
            Layout.fillWidth: true
            text: qsTr("Stack valves vertically")
            checked: false
            onClicked: checked = !checked
        }

        MU.StyledTextLabel { text: qsTr("Show fingering"); Layout.fillWidth: true; horizontalAlignment: Text.AlignLeft }
        MU.StyledDropdown {
            id: repeatBox
            Layout.fillWidth: true
            // Index is used in process(): 0 = always, 1 = reset each bar, 2 = never repeat.
            model: [
                { text: qsTr("On every note"), value: 0 },
                { text: qsTr("On change and each new bar"), value: 1 },
                { text: qsTr("Only on change"), value: 2 }
            ]
            currentIndex: 1
            onActivated: function(index, value) { currentIndex = index }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            MU.FlatButton {
                Layout.fillWidth: true
                text: qsTr("Apply")
                accentButton: true
                onClicked: process(true)
            }
            MU.FlatButton {
                Layout.fillWidth: true
                text: qsTr("Remove")
                onClicked: process(false)
            }
        }

        MU.StyledTextLabel {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignLeft
            wrapMode: Text.WordWrap
            maximumLineCount: 4
            font.italic: true
            text: status !== "" ? status : qsTr("Select a range to limit the change; otherwise the whole score is used.")
        }
    }
}
