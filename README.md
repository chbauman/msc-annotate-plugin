# Brass Fingering for MuseScore 4

A dock-panel plugin that annotates notes with valve fingerings (trumpet, horn, euphonium, tuba) or trombone slide positions.

## Install

Copy the `BrassFingering` folder to `Documents\MuseScore4\Plugins\`, restart MuseScore, then enable **Brass Fingering** under *Plugins → Manage plugins*.

## Usage

Open the panel, choose options, click **Apply**. **Remove** deletes fingerings the plugin added. Applying again replaces earlier ones.

- **Part**: process one part, or all parts / the current range selection (a range also limits the measures).
- **Instrument**: auto-detected from the staff, or pick one: Bb/C/Eb trumpet, F horn, euphonium, tuba (BBb/Eb), Bb tenor trombone.
- **Valves**: 3 or 4 valves for euphonium and tuba.
- **Insert as lyrics** (default on): digits sit directly under the notes. Otherwise they are staff text, placed **above** or **below** the staff.
- **Stack valves vertically** (default off): `1`/`3` on separate lines, or on one line as `1/3`.
- **Show fingering**:
  - **On every note**: every note gets a fingering.
  - **On change and each new bar** (default): a fingering is shown when it differs from the previous note, and on the first note of every bar.
  - **Only on change**: a fingering is shown only when it differs from the previous note, across barlines.

  Tied continuation notes never get a fingering.
- **Font size**.

Display options (lyrics, position, font size, stacking, show fingering) are remembered between sessions; the defaults listed above apply on first use. Part, instrument and valves are chosen fresh each time.

Fingerings are computed from the instrument's harmonic series using concert pitch, so transposing instruments work without setup. Chords (stacked notes) and notes in different voices that start at the same time are combined: they get one fingering per note, top note first, each on its own line (in "1/3" form, regardless of the vertical-stacking option); notes in a chord that are tied over or out of range leave their line blank. Notes outside the instrument's range are skipped and counted in the status line.

## Notes

- Remove and Apply treat any staff text or lyric that looks like a fingering (digits `0`–`7`, optionally joined by `/`) as theirs, so avoid using lyrics on the same staff in lyrics mode.
- Trombone: first-choice positions only, no F-attachment or alternates.
- Horn: single F only.

## Releasing

Versions follow semver, tagged `vX.Y.Z`.

1. Bump `version` in `BrassFingering/BrassFingering.qml`, commit and push.
2. Tag and push: `git tag vX.Y.Z && git push origin vX.Y.Z`.
3. Zip the `BrassFingering` folder and publish it:
   `gh release create vX.Y.Z BrassFingering-vX.Y.Z.zip --title vX.Y.Z --notes "..."`

GPL-3.0; see `LICENSE`.
