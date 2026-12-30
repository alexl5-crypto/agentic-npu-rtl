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
NAME = 'compute-pipeline-pilot-20261218'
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


from results import collect

def populate(doc):
    rows=collect()
    page = doc.getDrawPages().getByIndex(0)
    page.Width=unit(13+1/3)
    page.Height=unit(7.5)
    for i in range(page.getCount()-1,-1,-1):
        page.remove(page.getByIndex(i))
    page.Name='Original ten designs'
    def box(x,y,w,h,color):
        rect(doc,page,x,y,w,h,color)
    def label(x,y,w,h,value,size,color=BLUE,bold=False,align='LEFT',font=BODY):
        return text(doc,page,x,y,w,h,value,size,color,bold,align,font)
    def fmt(n):
        return f'{n:+.3f}'.replace('-', '−')
    muted=0x475B71
    light=0xDFE6EE
    fine=0xD7DFE9
    bright=0xFF8F53
    bg=0xFFF0E6
    rust=0x9E3800
    box(0,0,13+1/3,7.5,WHITE)
    box(0,0,13+1/3,1.30,BLUE)
    box(0,1.30,13+1/3,.055,ORANGE)
    label(.51,.205,12.25,.25,'AMD ALVEO U280     /     ORIGINAL 10-DESIGN PILOT',11.7,bright,True)
    label(.49,.54,12.50,.62,'Reusable pipelines raised timing closure from 1/10 to 8/10',28.5,WHITE,True)
    # Ten equal segments per row make the denominator visible at every step.
    label(.52,1.685,5.15,.40,'Designs meeting setup and hold',20,BLUE,True)
    steps=[('Original RTL',1),('One standard optimization round',1),('Initial pipeline builds',6),('After targeted fixes',8)]
    for i,(name,n) in enumerate(steps):
        y=2.315+.800*i
        label(.535,y,4.15,.34,name,15.5,BLUE if i>=2 else muted,i==3)
        label(4.53,y-.062,1.005,.43,f'{n}/10',20.0,rust if i==3 else BLUE,True,'RIGHT')
        for j in range(10):
            color=(ORANGE if i==3 and j>=6 else BLUE) if j<n else light
            box(.54+.506*j,y+.375,.449,.186,color)
    box(.54,5.535,5.00,.014,RULE)
    label(.53,5.815,5.08,.34,'QKV and attention added the last two passes.',15.6,BLUE,True)
    label(.54,6.225,5.13,.63,'Both revisions restored one shared signal per\nengine to advance the pipeline.',14.4,muted)
    box(5.88,1.73,.014,4.97,fine)
    x=6.235
    label(x,1.685,6.7,.40,'Worst setup slack by design (ns)',20,BLUE,True)
    label(x,2.149,6.64,.29,'All nine designs with a routed baseline improved.',14.2,muted)
    top=2.598
    yr=2.97
    dh=.355
    box(11.555,top-.024,1.265,.352+10*dh+.035,bg)
    for xx,ww,word,al,col in [(x,2.52,'Design','LEFT',muted),(8.775,1.31,'Original','RIGHT',muted),(10.245,1.125,'Best','RIGHT',BLUE),(11.60,1.10,'Gain','RIGHT',rust)]:
        label(xx,top,ww,.255,word,13,col,True,al)
    box(x,2.889,6.586,.015,RULE)
    for i,row in enumerate(rows):
        y=yr+dh*i
        if i==8:box(x,y-.064,6.586,.016,RULE)
        v=row['original_ns']
        d=row['gain_ns']
        label(x,y,2.55,.30,row['workload'],14.2,BLUE,False)
        label(8.675,y,1.41,.30,fmt(v) if v is not None else 'No route',14.2 if v is not None else 13.0,muted,False,'RIGHT')
        label(10.135,y,1.235,.30,fmt(row['best_ns']),14.2,BLUE,True,'RIGHT')
        label(11.56,y,1.14,.30,fmt(d) if d is not None else '—',14.2,rust,True,'RIGHT')
    box(.525,6.921,12.298,.015,RULE)
    label(.535,7.075,12.35,.26,'Vivado 2023.2  •  Original clock targets of 225–400 MHz  •  Best results include agent-generated RTL and reviewed revisions across multiple attempts.',11.0,muted)
    notes_text=(HERE/'speaker-notes.md').read_text()
    notes=page.getNotesPage()
    for i in range(notes.getCount()):
        note=notes.getByIndex(i)
        if note.getShapeType()=='com.sun.star.presentation.NotesShape':
            note.setString(notes_text.strip())
            break
    else:
        note=doc.createInstance('com.sun.star.presentation.NotesShape')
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
                    doc.getDocumentProperties().Title = 'Reusable compute pipelines on the original ten designs'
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



if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=HERE)
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(exist_ok=True, parents=True)
    export(output)
