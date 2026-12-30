"""Build and reopen the editable slide with LibreOffice Impress.

Run with /usr/bin/python3 and the system python3-uno package.
"""
from pathlib import Path
from tempfile import TemporaryDirectory
from uuid import uuid4
import argparse
import json
import os
import subprocess
import time

import uno
from com.sun.star.beans import PropertyValue
from com.sun.star.connection import NoConnectException

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
STUDY = REPO / 'multigent/experiments/arch_subagent'
NAME = 'promising-results-20261214'
BLUE = 0x13294B
ORANGE = 0xFF5F05
WHITE = 0xFFFFFF
STORM = 0x4A4C4B
RULE = 0xBFC9D9

# Illinois' published Microsoft Office font substitutes.
BODY = 'Arial'
HEADING = 'Arial Black'


def prop(name, value):
    result = PropertyValue()
    result.Name = name
    result.Value = value
    return result


def unit(value):
    return round(value * 2540)


def enum(kind, value):
    return uno.Enum('com.sun.star.' + kind, value)


def shape(doc, slide, kind, x, y, w, h):
    result = doc.createInstance('com.sun.star.drawing.' + kind)
    slide.add(result)
    result.setPosition(uno.createUnoStruct('com.sun.star.awt.Point', unit(x), unit(y)))
    result.setSize(uno.createUnoStruct('com.sun.star.awt.Size', unit(w), unit(h)))
    result.LineStyle = enum('drawing.LineStyle', 'NONE')
    return result


def rect(doc, slide, x, y, w, h, fill):
    result = shape(doc, slide, 'RectangleShape', x, y, w, h)
    result.FillStyle = enum('drawing.FillStyle', 'SOLID')
    result.FillColor = fill


def text(doc, slide, x, y, w, h, value, size, color=BLUE, bold=False,
         align='LEFT', font=BODY):
    result = shape(doc, slide, 'TextShape', x, y, w, h)
    result.Name = value.splitlines()[0]
    result.FillStyle = enum('drawing.FillStyle', 'NONE')
    result.TextAutoGrowHeight = False
    result.TextAutoGrowWidth = False
    result.TextLeftDistance = 0
    result.TextRightDistance = 0
    result.TextUpperDistance = 0
    result.TextLowerDistance = 0
    result.TextVerticalAdjust = enum('drawing.TextVerticalAdjust', 'TOP')
    result.setString(value)
    cursor = result.createTextCursor()
    cursor.gotoStart(False)
    cursor.gotoEnd(True)
    cursor.CharFontName = font
    cursor.CharHeight = size
    cursor.CharColor = color
    cursor.CharWeight = 150.0 if bold else 100.0
    cursor.ParaAdjust = enum('style.ParagraphAdjust', align)
    return result


def populate(doc):
    page = doc.getDrawPages().getByIndex(0)
    page.Width = unit(13 + 1/3)
    page.Height = unit(7.5)
    for i in range(page.getCount() - 1, -1, -1):
        page.remove(page.getByIndex(i))
    page.Name = 'Routing recovery and future architecture'

    def box(x, y, w, h, color):
        rect(doc, page, x, y, w, h, color)

    def label(x, y, w, h, value, size, color=BLUE, bold=False,
              align='LEFT', font=BODY):
        return text(doc, page, x, y, w, h, value, size, color, bold, align, font)

    box(0, 0, 13 + 1/3, 7.5, WHITE)
    box(0, 0, 13 + 1/3, 1.59, BLUE)
    box(0, 1.59, 13 + 1/3, .054, ORANGE)
    label(.54, .26, 12.25, .24, 'GPT-5.3 RTL GENERATION ON AMD ALVEO U280', 11.5, ORANGE, True)
    label(.53, .56, 12.28, .55, 'All seven baseline routing failures recovered', 32, WHITE, True, font=HEADING)
    label(.54, 1.20, 12.25, .25,
          '28 of 42 prompts have complete before-and-after RTL and Vivado measurements', 14, WHITE)

    label(.54, 1.98, 6.30, .27, 'ROUTING RECOVERY', 13, BLUE, True)
    label(.52, 2.35, 2.30, .93, '3/7', 56, BLUE, True, font=HEADING)
    label(3.25, 2.35, 2.70, .93, '7/7', 56, BLUE, True, font=HEADING)
    box(.54, 3.28, .42, .045, ORANGE)
    box(3.27, 3.28, .42, .045, ORANGE)
    label(.54, 3.46, 2.60, .56, 'Routed on the first\nguided rewrite', 16)
    label(3.27, 3.46, 3.28, .56, 'Routed after follow-up\nrepairs', 16)
    box(.54, 4.15, 6.11, .014, RULE)
    label(.54, 4.44, 6.05, .39, '1 of 7 met setup timing', 22, BLUE, True)
    label(.54, 4.94, 6.10, .53, 'Batch-1 stereo reached +0.022 ns at 250 MHz\nafter ordinary PPA optimization.', 15, STORM)

    box(6.96, 1.98, .014, 3.45, RULE)
    label(7.24, 1.98, 5.55, .27, 'SEPARATE UPFRONT GUIDANCE TRIAL', 13, BLUE, True)
    label(7.24, 2.36, 5.55, .38, 'Three setup passes at 500 MHz', 21, BLUE, True)
    label(7.24, 3.05, 2.10, .25, 'Design', 12, STORM, True)
    label(9.45, 3.05, 1.40, .25, 'Unguided', 12, STORM, True, 'RIGHT')
    label(11.12, 3.05, 1.62, .25, 'Guided', 12, BLUE, True, 'RIGHT')
    box(7.24, 3.40, 5.50, .014, RULE)
    for row, design, control, guided in [
        (3.55, 'C02  |  96-term scores', '−66.312', '+0.033'),
        (4.02, 'C04  |  80-term scores', '−54.615', '+0.035'),
        (4.49, 'C05  |  Convolution scores', '−4.872', '+0.352'),
    ]:
        label(7.24, row+.027, 2.35, .29, design, 13)
        label(9.60, row, 1.25, .31, control, 17, STORM, align='RIGHT')
        label(11.20, row, 1.54, .31, guided, 17, BLUE, True, 'RIGHT')
    label(7.24, 5.04, 5.50, .27, 'Worst setup slack in ns. Positive values meet setup.', 12, STORM)

    box(.54, 5.78, 12.25, 1.04, BLUE)
    box(.54, 5.78, .052, 1.04, ORANGE)
    label(.78, 5.99, 2.1, .26, 'NEXT PHASE', 13, ORANGE, True)
    label(2.60, 5.98, 9.85, .64,
          'Move readout and BRAM banking into reusable RTL components.\nTest whether upfront selection saves Vivado attempts on unseen designs.',
          16, WHITE)
    label(.54, 7.08, 12.25, .22,
          'Standalone Vivado builds. Full functional regression and the new architecture are pending.',
          10.5, STORM)

    notes_text = (HERE / 'speaker-notes.md').read_text()
    notes_text += (
        '\nPortfolio coverage: 28 of 42 primary design IDs have the baseline RTL and routed PPA '
        'plus the round-one RTL and routed PPA from one recorded lineage. The planned architecture '
        'uses reusable pipelined readout and synchronous memory banks, selected before RTL generation.\n'
        'Brand references: https://brand.illinois.edu/visual-identity/color and '
        'https://brand.illinois.edu/visual-identity/typography.\n'
    )
    notes = page.getNotesPage()
    for i in range(notes.getCount()):
        note = notes.getByIndex(i)
        if note.getShapeType() == 'com.sun.star.presentation.NotesShape':
            note.setString(notes_text.strip())
            break
    else:
        note = doc.createInstance('com.sun.star.presentation.NotesShape')
        notes.add(note)
        note.setString(notes_text.strip())


def export(output):
    with TemporaryDirectory(prefix='illinois-impress-') as tmpdir:
        temp = Path(tmpdir)
        profile = (temp / 'office').as_uri()
        socket = f'pipe,name=illinois_{uuid4().hex};urp;StarOffice.ComponentContext'
        runtime = temp / 'runtime'
        runtime.mkdir(mode=0o700)
        env = dict(os.environ, GSETTINGS_BACKEND='memory', XDG_RUNTIME_DIR=str(runtime))
        with subprocess.Popen([
            'libreoffice', f'-env:UserInstallation={profile}', '--headless',
            '--norestore', '--nodefault', f'--accept={socket}',
        ], env=env) as office:
            try:
                context = uno.getComponentContext()
                resolver = context.ServiceManager.createInstanceWithContext(
                    'com.sun.star.bridge.UnoUrlResolver', context,
                )
                for attempt in range(100):
                    try:
                        remote = resolver.resolve(f'uno:{socket}')
                        break
                    except NoConnectException:
                        if office.poll() is not None or attempt == 99:
                            raise
                        time.sleep(.1)
                desktop = remote.ServiceManager.createInstanceWithContext(
                    'com.sun.star.frame.Desktop', remote,
                )
                hidden = (prop('Hidden', True),)
                pptx = (output / f'{NAME}.pptx').as_uri()
                doc = desktop.loadComponentFromURL('private:factory/simpress', '_blank', 0, hidden)
                try:
                    doc.getDocumentProperties().Title = 'All seven baseline routing failures recovered'
                    populate(doc)
                    doc.storeAsURL(pptx, (prop('FilterName', 'Impress MS PowerPoint 2007 XML'),))
                finally:
                    doc.close(True)

                reopened = desktop.loadComponentFromURL(pptx, '_blank', 0, hidden)
                try:
                    assert reopened.getDrawPages().getCount() == 1
                    reopened.storeToURL((output / f'{NAME}.pdf').as_uri(),
                                        (prop('FilterName', 'impress_pdf_Export'),))
                finally:
                    reopened.close(True)
                desktop.terminate()
            finally:
                if office.poll() is None:
                    office.terminate()


def verify_metrics():
    for case, expected in [('c02', (-66.312, .033)), ('c04', (-54.615, .035)),
                           ('c05', (-4.872, .352))]:
        for arm, value in zip(('control', 'guided'), expected):
            record = STUDY / 'data/trajectories' / f'{case}-{arm}.json'
            metrics = json.loads(record.read_text())['rounds'][0]['ppa']
            assert metrics['wns_ns'] == value and metrics['requested_clock_mhz'] == 500


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=HERE)
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(exist_ok=True, parents=True)
    verify_metrics()
    export(output)
