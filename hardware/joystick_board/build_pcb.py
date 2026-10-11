import pcbnew, os
LIB='/app/extensions/Library/footprints'; LOCAL=os.path.abspath('footprints.pretty')
MM=pcbnew.FromMM; TOMM=pcbnew.ToMM
# Which way round the jack goes.  The footprint is drawn with the barrel toward
# -X, so 180 degrees points it east, out of the board edge.  Checked below
# rather than asserted: the check fails if the opening ends up facing inward.

# --- board outline ----------------------------------------------------------
# The height is not a free choice.  The Tang Nano 20K is 54.04 mm long with
# HDMI at one end and USB-C at the other, and both have to reach a board edge,
# so the board is as tall as the module and no taller.  Everything else had to
# fit around that.
W,H = 100.0, 55.0
# One M3 mounting hole, as near the middle of the board as it will go
# (2026-09-27).  Four corner holes were tried first and cost a 114 mm board,
# because every corner is taken; the owner chose to stay at 100 mm.  The true
# centre, (50, 27.5), is the Nano's east header row, so the hole sits on the
# centre line in the one gap there is: between the Nano's courtyard (x 49.84)
# and the MCP3008 socket's (x 55.98).  Plated, on GND, 6.4 mm pad, so a screw
# head bears on a ground ring and no track can run under it.
HOLE_AT = (52.9, 27.5)
b=pcbnew.CreateEmptyBoard()

def add(lib,name,ref,val,rot=0):
    fp=pcbnew.FootprintLoad(lib,name); assert fp is not None,(lib,name)
    b.Add(fp); fp.SetReference(ref); fp.SetValue(val)
    if rot: fp.SetOrientationDegrees(rot)
    return fp
def padpos(fp,num):
    for p in fp.Pads():
        if p.GetNumber()==num:
            q=p.GetPosition(); return TOMM(q.x),TOMM(q.y)
def put_pad_at(fp,num,x,y):
    """Position by where a named pad must land, so rotation conventions
    never have to be reasoned about."""
    px,py=padpos(fp,num); o=fp.GetPosition()
    fp.SetPosition(pcbnew.VECTOR2I(o.x+MM(x-px),o.y+MM(y-py)))
def put_centre(fp,x,y):
    xs=[];ys=[]
    for p in fp.Pads():
        q=p.GetPosition(); xs.append(TOMM(q.x)); ys.append(TOMM(q.y))
    cx,cy=(min(xs)+max(xs))/2,(min(ys)+max(ys))/2; o=fp.GetPosition()
    fp.SetPosition(pcbnew.VECTOR2I(o.x+MM(x-cx),o.y+MM(y-cy)))
def crtyd(fp):
    bb=fp.GetCourtyard(pcbnew.F_CrtYd).BBox()
    return TOMM(bb.GetLeft()),TOMM(bb.GetRight()),TOMM(bb.GetTop()),TOMM(bb.GetBottom())
def flush(fp,side,value):
    """Slide a footprint until the named side of its courtyard sits on `value`.
    This is what "USB-C flush south" means in code: the courtyard of a module
    footprint already includes the connector overhang, so putting that edge on
    the board outline puts the socket face at the board edge."""
    l,r,t,bo=crtyd(fp); o=fp.GetPosition()
    cur={'w':l,'e':r,'n':t,'s':bo}[side]
    if side in 'ns': fp.SetPosition(pcbnew.VECTOR2I(o.x,o.y+MM(value-cur)))
    else:            fp.SetPosition(pcbnew.VECTOR2I(o.x+MM(value-cur),o.y))
def centre_x(fp,x):
    l,r,_,_=crtyd(fp); o=fp.GetPosition()
    fp.SetPosition(pcbnew.VECTOR2I(o.x+MM(x-(l+r)/2),o.y))

# --- the two module sockets, west to east -----------------------------------
# (Both were turned 180 degrees for a few hours on 2026-09-28, USB north, and
# turned back at the owner's request the same day.  The router's keep-out
# handling and J4 below came out of that and stay.)
#
# Pico on the left, micro-USB overhanging the south edge.  Its footprint has
# pin 1 and pin 40 together at the USB end, so 180 degrees turns that end to
# the south.
U2=add(LIB+'/Module.pretty','RaspberryPi_Pico_Common_THT','U2','Pico',180)
centre_x(U2,12.5); flush(U2,'s',H)

# Tang Nano to its right, HDMI overhanging the north edge and USB-C the south.
# The footprint is drawn USB-C-to-+Y, so no rotation, and at 55 mm tall the
# board makes both ends flush at once.
U1=add(LOCAL,'Sipeed_TangNano20K','U1','TangNano20K')
centre_x(U1,38.0); flush(U1,'n',0.0)

# --- joystick sockets, flush on the north edge ------------------------------
# A real CoCo joystick plug is a 6-pin DIN 45322 -- five contacts on a 240 deg
# arc at 60 deg spacing plus one at the centre -- not the 5-pin DIN 41524 this
# board first carried, which will not physically accept one.  Measured off the
# jack pinout figure in Tandy's own Deluxe Joystick manual: 62.9 deg between
# contacts against 60 for 45322 and 45 for 41524.
#
# 26-3008, 26-3012 and 26-3012A wire five of the six; 26-3012B wires all six.
# The sixth is the centre contact, Fire 2, and it is left on no net because
# Tandy's two-button manual states outright that "the black button does not
# function with the colour computer or the colour computer 2" -- a CoCo 2 has
# one button per port, on PIA0 PA0 and PA1.
#
# The origin of this footprint is the connector face, so y=0 is flush.
J1=add(LOCAL,'DIN6_240_RightAngle_Lumberg_0105_06','J1','JOY1 RIGHT')
J1.SetPosition(pcbnew.VECTOR2I(MM(64.0),MM(0)))
J2=add(LOCAL,'DIN6_240_RightAngle_Lumberg_0105_06','J2','JOY2 LEFT')
J2.SetPosition(pcbnew.VECTOR2I(MM(87.0),MM(0)))

# The 5 V inlet that used to live under the Pico is gone -- the Nano's own
# USB-C powers the board.  With it went P1, D1, the +5V and +5V_IN nets, and
# the only reason this board ever had a part sitting underneath another one.
# The two DRC rules that had to be switched off for that are back on.
#
# The Pico is now powered FROM the Nano, on the PICO_5V net below: Nano pad 21
# (5 V) to Pico pad 40 (VBUS).  tools/pico/README.md is explicit about which
# pin -- VBUS, not VSYS -- and about why:
#
#     The keyboard plugs into the Pico's micro-USB socket through an OTG
#     adapter.  On a stock Pico, pin 40 (VBUS) is wired straight to that
#     socket's VBUS, so feeding 5 V in there is what powers the keyboard.
#     If you power the Pico from its own USB port instead, it is a *device*,
#     not a host, and no keyboard will be seen.
#
# So VSYS is the wrong pin: it runs the Pico but supplies nothing to the
# keyboard.  And no series diode is wanted, because nothing else drives VBUS --
# the OTG keyboard is a load, not a source -- so there are no two supplies to
# keep apart, and a Schottky would only take 0.3 V off the keyboard's rail.
#
# It also settles the hum: with the Pico's own USB no longer supplying
# anything, there is one mains-referenced supply on the board instead of two,
# and the ground loop the headphone return was sitting in is gone.
#
# To REFLASH the Pico, lift it out of its socket.  Plugging its micro-USB into
# a PC while the board is powered would put the PC's VBUS on the Nano's 5 V.

# --- the ADC ----------------------------------------------------------------
# Turned so CH0..CH3 are on the NORTH row, facing the sockets and their
# reservoir caps, with VDD and VREF on the south row next to their own
# decouplers.  The channel order then runs east to west while the sockets run
# west to east, so JK1's pair crosses JK2's -- two vias on nets that carry a
# pot wiper at DC, which is cheaper than putting the analogue pins on the far
# side of the package from the analogue parts.
U3=add(LIB+'/Package_DIP.pretty','DIP-16_W7.62mm_Socket','U3','MCP3008',270)
put_centre(U3,66.5,33.4)
ch={n:padpos(U3,n) for n in ['1','2','3','4','15','16']}

# The wiper caps sit in a spread-out row north of the ADC rather than directly
# over their own pins.  On 2.54 mm centres they formed a solid wall of eight
# pads that nothing could weave through; at 5 mm centres, and set back, the
# band between them and the ADC stays open for east-west routing.  A cap that
# is a charge reservoir does not care about 12 mm of trace.
# Ordered so each one sits roughly over the channel it feeds: C1 on CH0 at
# the east end, C4 on CH3.
CAPS=[]
for i,cx in enumerate([75.0,70.0,65.0,60.0]):
    c=add(LIB+'/Capacitor_THT.pretty','C_Disc_D5.0mm_W2.5mm_P5.00mm',f'C{i+1}','10n',270)
    put_pad_at(c,'2',cx,26.0)
    CAPS.append(c)

# The two supply decouplers cannot sit on the ADC's own 2.54 mm pin pitch --
# a D5.0mm disc body is twice that wide, so the first attempt had overlapping
# courtyards and silkscreen.  South of the DIP, 6 mm apart, clears both.
C5=add(LIB+'/Capacitor_THT.pretty','C_Disc_D5.0mm_W2.5mm_P5.00mm','C5','10n',270)
put_pad_at(C5,'2',75.4,46.0)
C6=add(LIB+'/Capacitor_THT.pretty','C_Disc_D5.0mm_W2.5mm_P5.00mm','C6','1u',270)
put_pad_at(C6,'2',69.4,46.0)

# R1 and R2, 100 ohms in series with each socket's pin 5, are gone at the
# owner's request.  They were insurance against the socket pin numbering
# being wrong -- Tandy's own manuals call pin 5 "Vcc, current-limited
# +5VDC" -- so the cost of dropping them is that a mis-numbered socket
# puts the 3.3 V rail on the fire switch with nothing in the way.  Buzz
# the sockets out before fitting them.

# --- headphone output -------------------------------------------------------
# FPGA pin 86 is a sigma-delta stream, not a line output, so it needs the
# two-pole filter and the coupling capacitor from docs/headphones.md before it
# meets a headphone.  The values here are that table; the refs are NOT, because
# C1-C6 on this board are already the ADC's caps.  The mapping is:
#
#     docs/headphones.md   this board
#     R1 220R              R10        first filter resistor
#     R2 220R              R11        second filter resistor
#     C1 47n               C10        first pole
#     C2 220n              C11        second pole
#     C3 220u              C12        DC block, + toward R11/C11
#     R3 1k                R12        bleeds C12, defines the no-load load
#     JK  PJ-307           J3         the socket
#
# J3 is a REAL PJ-307 footprint now, in footprints.pretty, drawn from the
# manufacturer's drilling plan in ../../parts/headphone_jack.png rather than
# substituted.  It briefly carried a CUI SJ1-3533NG pattern because the KiCad
# library has no PJ-307 -- a 3-pin part standing in for a 5-pin one, which
# would have been a scrap board.
#
# Everything in it is dimensioned on that plan:
#
#   terminals   five 1.5 x 0.8 mm blade slots, one at x=3.5 and four at x=8.5,
#               on 2.5 mm centres across the body at -5, -2.5, 0, +2.5, +5.
#               The side view's "3.5 / 8.5" pair and the front view's 10 mm
#               pin span agree with it independently.
#   locating    five 1.2 mm holes, none of them numbered on the plan and the
#               internal schematic has exactly five terminals, so all five are
#               mechanical and carry no net.
#   datum       x = 0 is the mounting-flange face, where the plan's
#               "1 / 2.5 / 5" chain starts; the barrel protrudes toward -X.
#
# East edge, as asked.  That is the far side of the board from the signal:
# pin 86 is Nano pad 33 on the WEST row, so the audio has to cross the whole
# board.  Whether it can is a routing question and is answered at the bottom.
# The MOUNTING FLANGE goes on the board edge, so the barrel overhangs it.
#
# It was flush by courtyard, which put the barrel TIP level with the edge and
# the flange 3.55 mm inboard -- the socket mouth exactly in the plane of the
# board. A plug goes in, but its moulded strain relief arrives at the board
# edge at the same moment its tip bottoms out, so anything with a chunky
# housing fouls. The barrel exists to stand the socket mouth clear of whatever
# it is mounted through, and that only works if it is allowed to stick out.
#
# Positioned by pad 1 rather than by courtyard: pad 1 sits 3.5 mm behind the
# flange, so 100 - 3.5 puts the flange itself on the edge and the barrel 3.3 mm
# beyond it. The off-board check below is told to expect that.
JK=add(LOCAL,'PJ-307_Horizontal','J3','PHONES',180)
put_pad_at(JK,'1', W-3.5, 27.0)

# The filter, in the two clear strips the jack leaves: y 20..25 north of it and
# y 35..47 south of it, between the ADC and the reset switch.  Nothing here is
# rotated, because a rotated C_Disc is 7.2 mm tall and neither strip is deep
# enough to take one.
#
# Ordered so each signal node sits between adjacent pads and the chain does not
# double back.  The four GROUND pads -- C10.1, C11.1, R12.2 and the jack's
# sleeve -- are not in that reckoning at all: ground is a pour on both layers,
# so where they land costs no routing.
RLIB=LIB+'/Resistor_THT.pretty';  RFP='R_Axial_DIN0207_L6.3mm_D2.5mm_P2.54mm_Vertical'
CLIB=LIB+'/Capacitor_THT.pretty'; CFP='C_Disc_D5.0mm_W2.5mm_P5.00mm'

# south strip, upper row: pin 86 comes in at R10 and leaves at R11
R10=add(RLIB,RFP,'R10','220R'); put_pad_at(R10,'1',79.0,37.5)
C10=add(CLIB,CFP,'C10','47n',180); put_pad_at(C10,'2',84.5,37.5)
R11=add(RLIB,RFP,'R11','220R'); put_pad_at(R11,'1',92.5,37.5)

# south strip, lower row, running back west: second pole then the DC block
C11=add(CLIB,CFP,'C11','220n',180); put_pad_at(C11,'2',93.5,43.5)
# The one polarised part on the board.  Pad 1 is +, on AUD_B -- the R11/C11
# node, about 1.65 V while the machine runs -- and it is the WEST pad, at
# x = 86.0; pad 2 is - and PHONES, the jack side at 0 V, to the east.  (C11
# and R11 are physically EAST of C12, on pad 2's side, so pad 1 is on their
# net but does not face them.)  Fitting it the other way round puts 1.65 V of reverse
# bias on it.
C12=add(CLIB,'CP_Radial_D6.3mm_P2.50mm','C12','220u 16V')
put_pad_at(C12,'1',86.0,43.5)

# West of C12, not north of the jack.  North looked like the obvious home --
# it is empty copper -- but it is not empty SILKSCREEN: the 'BUZZ J1/J2 PINS'
# legend and C1's reference designator are both there, and a resistor on top
# of them accounted for most of a 29-violation DRC report.  R12 only bleeds
# C12 and gives the output something to work into with no plug in, so it can
# sit anywhere on that net.
R12=add(RLIB,RFP,'R12','1k'); put_pad_at(R12,'1',79.2,46.0)

# Panel reset, right angle so the plunger faces out of the south edge.  The
# footprint draws its actuator toward -Y, so 180 degrees turns it south.
# Which way it ended up is checked below rather than assumed.
SW1=add(LIB+'/Button_Switch_THT.pretty','SW_Tactile_SPST_Angled_PTS645Vx31-2LFS',
        'SW1','RESET',180)
centre_x(SW1,93.0); flush(SW1,'s',H)

# J4: an optional off-board reset button, two pins in parallel with SW1, just
# west of it.  A 2.54 mm header, so a Dupont housing on a pair of wires plugs
# straight on.  Pin 1 (square) is RESET_N, pin 2 ground.
J4=add(LIB+'/Connector_PinHeader_2.54mm.pretty','PinHeader_1x02_P2.54mm_Vertical','J4','EXT RESET')
_sl,_sr,_st,_sb = crtyd(SW1)
put_centre(J4, _sl - 2.2, (_st+_sb)/2.0 + 0.3)   # clear of C12 north, and the edge south


# The seven new parts are packed into two strips a few millimetres deep, and
# their reference designators default to sitting just off the part -- which
# here means on top of the neighbour.  Place them by hand, in the clear bands
# between the rows, and shrink them: a legend you cannot read is the one thing
# that matters at assembly time, because R10, R11 and R12 are not
# interchangeable and C12 has a polarity.
# 0.8 mm, not 0.7: that is the board's own minimum silk text height, and 0.7
# is a DRC warning on every one of them.
for fp,x,y in ((R10,79.8,35.4),(C10,87.0,35.4),(R11,93.5,35.4),
               (R12,79.4,41.0),(C12,82.6,41.0),(C11,96.0,40.8),
               (JK,82.5,22.5)):
    t=fp.Reference()
    t.SetPosition(pcbnew.VECTOR2I(MM(x),MM(y)))
    t.SetTextSize(pcbnew.VECTOR2I(MM(0.8),MM(0.8))); t.SetTextThickness(MM(0.12))
    fp.Value().SetVisible(False)      # no room for both, and the ref is the one needed

# C12's polarity is left to the footprint's own silk marking.  An extra '+'
# was tried here and there is nowhere to put it: C12's body circle is 6.8 mm
# across with R12 to its west, C11 to its east and C10's row above, and every
# position clear of all three was inside one of their silkscreens.  The
# warning is in NETLIST.md instead, where it can be read before the part is
# bent to fit rather than after.

# The module footprints put their reference text off the end of the module,
# which on a board this tight means over the edge or over a neighbour.  The
# clear board inside each module's own pad rows is the one place nothing else
# wants.
for fp,x,y in ((U2,12.5,25.5),(U1,38.0,30.0)):
    t=fp.Reference(); t.SetPosition(pcbnew.VECTOR2I(MM(x),MM(y)))
    t.SetTextSize(pcbnew.VECTOR2I(MM(0.8),MM(0.8))); t.SetTextThickness(MM(0.12))

# --- checks -----------------------------------------------------------------
# --- the mounting hole --------------------------------------------------------
H1=add(LIB+'/MountingHole.pretty','MountingHole_3.2mm_M3_Pad','H1','M3')
H1.SetPosition(pcbnew.VECTOR2I(MM(HOLE_AT[0]),MM(HOLE_AT[1])))
H1.Reference().SetVisible(False); H1.Value().SetVisible(False)
# The library courtyard is a 6.9 mm circle, sized for a washer, and would
# overlap the Nano's and the socket's either side.  Redrawn at the screw head:
# 5.6 mm for an ISO 7045 pan head, the widest common M3, plus 0.2 mm.  So no
# washer on top -- a pan or cheese head bears on the 6.4 mm ground pad itself.
HEAD_R = 3.0
for g in H1.GraphicalItems():
    if g.GetLayer() in (pcbnew.F_CrtYd, pcbnew.B_CrtYd) and g.GetShape()==pcbnew.SHAPE_T_CIRCLE:
        c=g.GetCenter(); g.SetEnd(pcbnew.VECTOR2I(c.x+MM(HEAD_R), c.y))

allpads=[]
for fp in b.GetFootprints():
    for p in fp.Pads():
        q=p.GetPosition(); allpads.append((fp.GetReference(),p.GetNumber(),TOMM(q.x),TOMM(q.y)))
clash=[]
for i in range(len(allpads)):
    for j in range(i+1,len(allpads)):
        r1,n1,x1,y1=allpads[i]; r2,n2,x2,y2=allpads[j]
        if r1==r2: continue
        if abs(x1-x2)<1.0 and abs(y1-y2)<1.0: clash.append((r1+'.'+n1,r2+'.'+n2,round(x1,2),round(y1,2)))

# Nothing sits under anything else any more, so this is a plain courtyard
# overlap test with no exemptions -- and `courtyards_overlap` and
# `pth_inside_courtyard` are back to `error` in the project file.
body={}
for fp in b.GetFootprints():
    l,r,t,bo=crtyd(fp)
    if r>l: body[fp.GetReference()]=fp.GetCourtyard(pcbnew.F_CrtYd).BBox()
for r1 in body:
    for r2 in body:
        if r1<r2 and body[r1].Intersects(body[r2]):
            clash.append(('courtyard',r1,r2))
# J3's barrel is MEANT to hang over the east edge -- see its placement above --
# so the east bound is relaxed for it alone, and only to the 3.3 mm the barrel
# actually is.  Everything else, J3's other three sides included, is held to
# the same 0.6 mm as before.
for ref,fp in [(f.GetReference(),f) for f in b.GetFootprints()]:
    l,r,t,bo=crtyd(fp)
    east = W + (4.0 if ref=='J3' else 0.6)
    if l<-0.6 or r>east or t<-0.6 or bo>H+0.6:
        clash.append(('off-board',ref,(round(l,2),round(r,2),round(t,2),round(bo,2))))
# The jack's opening has to face out of the board, and "rotate it 90 degrees"
# does not say which way.  Its pads all sit at the solder end, so the test is
# whether they are WEST of the courtyard centre.
_jl,_jr,_jt,_jb = crtyd(JK)
_jpx = sum(padpos(JK,n)[0] for n in ('1','2','3','4','5'))/5.0
if _jpx > (_jl+_jr)/2.0:
    clash.append(('jack-faces-inward','J3',round(_jpx,2),round((_jl+_jr)/2.0,2)))

# Same question for the reset switch: its pads sit at the back of the body, so
# the plunger faces south only if they are NORTH of the courtyard centre.
_wl,_wr,_wt,_wb = crtyd(SW1)
_wpy = sum(TOMM(p.GetPosition().y) for p in SW1.Pads())/len(list(SW1.Pads()))
if _wpy > (_wt+_wb)/2.0:
    clash.append(('reset-faces-inward','SW1',round(_wpy,2),round((_wt+_wb)/2.0,2)))

if clash:
    print('PLACEMENT:',clash); raise SystemExit(1)

for a,z in [((0,0),(W,0)),((W,0),(W,H)),((W,H),(0,H)),((0,H),(0,0))]:
    s=pcbnew.PCB_SHAPE(b); s.SetShape(pcbnew.SHAPE_T_SEGMENT)
    s.SetStart(pcbnew.VECTOR2I(MM(a[0]),MM(a[1]))); s.SetEnd(pcbnew.VECTOR2I(MM(z[0]),MM(z[1])))
    s.SetLayer(pcbnew.Edge_Cuts); s.SetWidth(MM(0.1)); b.Add(s)

# --- silkscreen -------------------------------------------------------------
# The legend is now in the SAME numbers as the pads and as Lumberg's drilling
# plan, so nothing has to be translated while soldering.
#
# It used to be in Tandy pin numbers against Lumberg-numbered pads, on the
# unexamined assumption that hole N was contact N.  It is not.  Lumberg's data
# sheet settles it -- "Pin configurations, solder side view", DIN 45322, on
# page 2 of https://downloads.lumberg.com/datenblaetter/en/0105.pdf:
#
#     solder side, notch at the bottom:  2 top, 5 upper left, 4 upper right,
#                                        3 lower left, 1 lower right, 8 centre
#
# That diagram can be trusted because the DIN 41524 one beside it reproduces
# the standard MIDI solder-side layout (3 5 2 4 1 left to right) exactly.
#
# Reading it against Tandy's own jack drawing gives:
#
#     hole 3 -> Tandy 1  X axis        hole 4 -> Tandy 4  FIRE
#     hole 5 -> Tandy 2  Y axis        hole 1 -> Tandy 5  Vcc
#     hole 2 -> Tandy 3  GROUND        hole 8 -> Tandy 6  fire 2
#
# SETTLED ON THE BOARD, 2026-09-26, and the opposite of what this said first.
# The first boards had hole 1 = X, 3 = Vcc, 4 = Y, 5 = FIRE -- the mirror
# image -- and a real stick showed it at once: moving it left reset the FPGA.
# That is the board's 3V3 driven into the X pot's WIPER, which reaches the
# pot's grounded end at full left: a dead short on the supply.  No game saw
# the stick, and a breadboard wired from the manual's diagram did the same
# until its wires were reversed.  So which of {1,3} and which of {4,5} is
# which -- the half that rested on the mirror argument below -- went the
# other way, and both pairs swap together, as a mirror must.  Confirmed
# 2026-09-27: a real socket buzzed out pad by pad on a breadboard, stick
# working, gives exactly the NETS below.
#
# Part of that needs no mirror argument at all and is therefore certain: the
# arc runs 1-4-2-5-3 from the gap, so hole 2 is the MIDDLE of the arc, which
# is Tandy's pin 3, ground.  The old table had ground on hole 3 -- an arc END,
# i.e. Tandy 1 or 5, the X wiper or Vcc -- and 3V3 on hole 5, an inner hole,
# i.e. Tandy 2 or 4, the Y wiper or the fire switch.  Wrong either way round.
#
# What DOES rest on the mirror is only which of {1,3} is X versus Vcc, and
# which of {4,5} is Y versus fire.  Buzz a socket before soldering; it is two
# minutes and the procedure is in NETLIST.md.
# It goes inside the socket outline, the only clear space left -- hidden once
# the connector is fitted, but the bare board is exactly when it gets read.
for J in (J1,J2):
    o=J.GetPosition()
    for dy,txt in ((7.4,'1=V+ 2=GND 3=X'),(9.6,'4=FIRE 5=Y 8=FIRE2')):
        t=pcbnew.PCB_TEXT(b); t.SetText(txt)
        t.SetPosition(pcbnew.VECTOR2I(o.x,MM(dy)))
        t.SetLayer(pcbnew.F_SilkS); t.SetTextSize(pcbnew.VECTOR2I(MM(0.8),MM(0.8)))
        t.SetTextThickness(MM(0.12)); b.Add(t)

# Moved south out of the jack's way.  It used to sit at (85, 21.5), which the
# PJ-307 now occupies -- the CUI part it replaced was 5 mm narrower and left
# room there.  Further from J1/J2 than is ideal, but a legend under the socket
# body is a legend nobody can read.
# The name and the board revision, 2026-09-27, in the open strip south of
# U3 and C5/C6 -- the one stretch between the Nano and SW1 with no part
# outline in it.  BOARD_REV is the one place to change it: REV 1 was the first
# batch, with the joystick sockets mirrored and the lugs 5 mm apart.
BOARD_NAME = 'CoCo2 Nano by tazrog'
# REV 3, 2026-09-28: J4 external reset header added beside SW1.  (The same
# day the modules and SW1 were turned round and then put back as in REV 2.)
# REV 5, 2026-10-11: the REV 3 layout again (REV 4's Pico turned back,
# micro-USB south), with REV 4's label saying which end the USB goes.
BOARD_REV  = 'PCB REV 5  2026-10-11'
for x,y,txt,sz,th in [(62.0,48.9,BOARD_NAME,1.3,0.2),
                      (62.0,50.9,BOARD_REV,0.9,0.14),
                      (62.0,52.6,'BUZZ J1/J2 PINS',0.8,0.12),
                      # J4's pins, west of it: square pad 1 is reset
                      (80.3,50.2,'EXT RESET',0.8,0.12),
                      (80.3,51.5,'SQ=RST',0.8,0.12),
                      # a Pico pushed in the wrong way round puts 5 V on
                      # GP0: say which end, as the Nano's own outline does
                      (12.5,47.1,'micro-USB this end',0.9,0.14)]:
    t=pcbnew.PCB_TEXT(b); t.SetText(txt)
    t.SetPosition(pcbnew.VECTOR2I(MM(x),MM(y)))
    t.SetLayer(pcbnew.F_SilkS); t.SetTextSize(pcbnew.VECTOR2I(MM(sz),MM(sz)))
    t.SetTextThickness(MM(th)); b.Add(t)

# --- nets -------------------------------------------------------------------
PICO_GND=['3','8','13','18','23','28','33','38']
NETS={
 'GND':   [('U1','20'),('U1','22'),('U1','35')]+[('U2',p) for p in PICO_GND]+
          [('U3',p) for p in ['9','14','5','6','7','8']]+
          [('J1','2'),('J1','E1'),('J1','E2'),('J2','2'),('J2','E1'),('J2','E2')]+
          [(f'C{i}','1') for i in (1,2,3,4)]+[('C5','1'),('C6','1'),
           ('SW1','2'),('J4','2')],
 '+3V3':  [('U1','19'),('U3','16'),('U3','15'),('C5','2'),('C6','2'),
           ('J1','1'),('J2','1')],
 'ADC_CS':[('U1','1'),('U3','10')], 'ADC_CLK':[('U1','2'),('U3','13')],
 'ADC_DIN':[('U1','3'),('U3','11')],'ADC_DOUT':[('U1','5'),('U3','12')],
 'JOY1_X':[('J1','3'),('U3','1'),('C1','2')], 'JOY1_Y':[('J1','5'),('U3','2'),('C2','2')],
 'JOY2_X':[('J2','3'),('U3','3'),('C3','2')], 'JOY2_Y':[('J2','5'),('U3','4'),('C4','2')],
  # Hole 8 is the CENTRE contact, Tandy pin 6, fire button 2 -- and it is wired
 # in PARALLEL with fire 1 rather than left unconnected.
 #
 # A CoCo 2 has one button per port, so fire 2 is dead on real hardware and
 # this board left the contact on no net to match.  That is faithful and it is
 # also useless: a Deluxe Joystick whose button sits on pin 6 does nothing at
 # all, which is exactly the symptom -- every axis works on every stick, the
 # standard stick's button works, and only the Deluxe's does not.
 #
 # Two switches on one PIA input are parallel contacts, which is what the RTL
 # already models, so this costs nothing and breaks nothing: a one-button
 # stick does not fit a pin 6 at all, so the contact simply floats at the
 # pull-up as before.
 'FIRE_R':[('J1','4'),('J1','8'),('U1','29')],
 'FIRE_L':[('J2','4'),('J2','8'),('U1','30')],
 'RESET_N':[('SW1','1'),('J4','1'),('U1','32')], 'KBD_TX':[('U2','1'),('U1','14')],
 # Nano 5 V out to the Pico's VBUS, which is what feeds the OTG keyboard.
 # 0.3 mm of 35 um outer copper carries about 1.7 A for a 10 degree rise, and
 # a Pico plus a keyboard is a few hundred milliamps, so the default track
 # width has better than three times the margin and needs no special case.
 'PICO_5V':[('U1','21'),('U2','40')],
 # --- headphone chain, pin 86 out to the jack ---
 'AUD_RAW':[('U1','33'),('R10','1')],
 'AUD_A':  [('R10','2'),('C10','2'),('R11','1')],
 'AUD_B':  [('R11','2'),('C11','2'),('C12','1')],
 # Pin 1 is the sleeve.  Pins 2-5 are the tip and ring contacts with their
 # break switches, bridged in pairs inside the plain PJ-307 -- and this
 # circuit ties tip to ring anyway, because the source is mono and both ears
 # get the same signal.  So all four go to one net, and WHICH pair is tip and
 # which is ring stops mattering.  That is the whole of what was uncertain
 # about this part, and wiring it this way removes it rather than guessing.
 'PHONES': [('C12','2'),('R12','1'),
            ('J3','2'),('J3','3'),('J3','4'),('J3','5')],
}
# The grounds join the pour like every other ground on the board.
NETS['GND'] += [('C10','1'),('C11','1'),('R12','2'),('J3','1')]
# The mounting hole is plated and joins the pour, like every other ground.
NETS['GND'] += [('H1','1')]
# Write the net list out as data for check_pcb.py.  It used to parse this file
# to find out what was intended, which cannot work: GND is assembled with list
# comprehensions, so the parser saw a fraction of it and reported two dozen
# false failures on a correct board.  A check that cries wolf is worse than no
# check, and the generator already knows the answer exactly.
import json
with open('netlist.json','w') as _f:
    json.dump({k: sorted(v) for k, v in NETS.items()}, _f, indent=1, sort_keys=True)

fps={f.GetReference():f for f in b.GetFootprints()}
def pads(ref,num):
    r=[p for p in fps[ref].Pads() if p.GetNumber()==num]
    if not r: raise KeyError(f'{ref}.{num}')
    return r
netobj={}
for name,members in NETS.items():
    ni=pcbnew.NETINFO_ITEM(b,name); b.Add(ni); netobj[name]=ni
    for ref,num in members:
        for p in pads(ref,num): p.SetNet(ni)

import route
route.resize(W,H)
# Longest first, and specifically the three that have to squeeze past the
# south end of the Nano to reach its west pad row -- RESET_N, FIRE_L, FIRE_R.
# Left until last they simply failed: by then the corridor was full of nets
# that had plenty of other routes available.
# KBD_TX joins the squeeze list.  It runs from the Pico's east row to the
# Nano's east row, so it has to get round the end of the Nano's WEST row as
# well -- the same corridors RESET_N and the fire nets want.  Left where it
# was, after the SPI nets, it failed once R1 and R2 came out and +3V3 took a
# different path to the sockets.
# GND is poured, but ONE pad cannot be reached by a pour and has to be routed.
#
# U1 pad 35 is a ground pin with an unused header pad either side of it, and
# along a module row the pour keeps about 1.5 mm clear on both layers --
# nearly every pad in a 20-pin row carries no net and each still demands
# clearance -- so nothing touches it.  A ground pin on the Tang Nano connected
# to nothing.
#
# Two earlier attempts were both wrong in the same way: they drew a short stub
# by hand, after routing, and relied on its far end landing in pour.  Whether
# it does depends on which pour region happens to survive island removal
# there, which changes with the routing and with the zone filler -- so the
# board came out clean on one run and with a dangling track on the next.
# Copper to another GND PAD does not depend on any of that.
#
# So GND joins the routed nets, with just those two points: everything else on
# the net is genuinely served by the pour, and routing all 31 pads would fill
# the board with copper the zone already provides.  It goes first because it
# is the one connection with no alternative.
# The order is not arbitrary and was searched rather than guessed.  GND first
# because that one connection has no alternative; +3V3 next because it has to
# reach J1 pin 5, and FIRE_R crosses exactly that ground on its way from the
# socket to the Nano -- routed after it, +3V3 failed.  Then the three squeeze
# nets that have to get round the end of the Nano's pad rows, then the SPI,
# then the wiper nets, which are short and local.  Of five orders tried, two
# completed; this is the one with the fewer tracks.
# PICO_5V goes after KBD_TX, with the other nets that squeeze past the ends of
# the module pad rows -- it has the same problem they do, since Nano pad 21 is
# on the Nano's WEST row and Pico pad 40 is on the Pico's WEST row, so it has
# to get round the Pico entirely.  Tried second, straight after GND, it routed
# and took ADC_CLK and ADC_DOUT down with it; after KBD_TX or last, everything
# completes at 208 tracks and 15 vias.  Grouped with the squeeze nets rather
# than left last because it is a power net and should get the shorter path.
#
# AUD_RAW goes THIRD, and that was measured rather than reasoned.
#
# The reasoning said last: it is the single longest net on the board -- Nano
# pad 33 is on the WEST pad row and the jack is on the east edge -- so putting
# it early would take the corridors round the end of the module that RESET_N,
# the fire nets and KBD_TX have no alternative to.  Tried last, AUD_RAW itself
# failed.  Tried after KBD_TX, it routed and took ADC_DIN and ADC_DOUT down
# with it.  Tried third, straight after the two power nets, everything routes:
# 192 tracks, 13 vias, nothing left over.
#
# So the rule is the opposite of the intuition, and it is the same rule the
# order below already followed for GND -- the net with the fewest choices
# picks first.  AUD_RAW has fewer than the squeeze nets do, because they can
# at least reach their pads from either end of the module and it has to cross
# the entire board.
#
# 2026-09-28: the wiper nets moved up to straight after AUD_RAW while the
# modules were briefly turned round (the old order left JOY1_X unrouted
# then).  With the modules back as in REV 2 and J4 added, this order still
# completes: 226 tracks, 24 vias.
order=['GND','+3V3','AUD_RAW',
       'JOY1_X','JOY1_Y','JOY2_X','JOY2_Y',
       'RESET_N','FIRE_L','FIRE_R','KBD_TX','PICO_5V',
       'ADC_CS','ADC_CLK','ADC_DIN','ADC_DOUT',
       'AUD_A','AUD_B','PHONES']
# ROUTE_ORDER in the environment overrides the list, for searching orders
# without editing this file.
if os.environ.get('ROUTE_ORDER'): order=os.environ['ROUTE_ORDER'].split(',')
ROUTE_PTS=dict(NETS)
ROUTE_PTS['GND']=[('U1','35'),('U2','13')]

assert set(order)==set(NETS), set(order)^set(NETS)
owner=route.build(b,order)
used=[[[-1]*route.NY for _ in range(route.NX)] for _ in range(2)]
def cell(p):
    q=p.GetPosition(); return (int(round(TOMM(q.x)/route.GRID)),int(round(TOMM(q.y)/route.GRID)))
fails=[]
for ni,name in enumerate(order):
    pts=[]
    for ref,num in ROUTE_PTS[name]:
        c=cell(pads(ref,num)[0])
        if c not in pts: pts.append(c)
    todo=pts[1:]; done=[pts[0]]
    while todo:
        a,t=min(((a,t) for a in done for t in todo),
                key=lambda at: abs(at[0][0]-at[1][0])+abs(at[0][1]-at[1][1]))
        path=None
        for sl in (0,1):
            for gl in (0,1):
                path=route.astar(owner,used,ni,(a[0],a[1],sl),(t[0],t[1],gl))
                if path: break
            if path: break
        if path: route.mark(used,path,ni); route.emit(b,path,netobj[name],0.3)
        else:    fails.append((name,a,t))
        done.append(t); todo.remove(t)

# The ADC's ground pins are boxed in at one end of the DIP, so one of their
# thermal spokes could only reach an island of copper.  Solid-connect them
# instead: six pins is nothing to solder, and an ADC wants the lowest
# impedance ground it can get anyway.
for num in ['9','14','5','6','7','8']:
    for p in pads('U3',num): p.SetLocalZoneConnection(pcbnew.ZONE_CONNECTION_FULL)

# Same problem, worse, on the two module headers.  A GND pin there has a
# no-net neighbour 2.54 mm away on each side, and 1.7 mm pads with 0.3 mm zone
# clearance leave the pour no way between them -- a 20-pin row is a wall in
# the copper just as it is to the router.  So a thermal pad can only spoke
# sideways, and when the region it spokes into is itself pinched off the pad
# ends up connected to nothing: U2 pad 13 was exactly that, the one
# unconnected item on the board.  Solid-connect them.  These are header pins
# in a pour, which soldering irons cope with, and a common ground between the
# two modules is worth more here than a tidy thermal relief.
for ref,nums in (('U1',['20','22','35']),('U2',PICO_GND)):
    for num in nums:
        for p in pads(ref,num): p.SetLocalZoneConnection(pcbnew.ZONE_CONNECTION_FULL)

# Stubs out of boxed-in ground pins.  Along a module header row the pour keeps
# a dead band about 1.5 mm either side, because nearly every pad in a 20-pin
# row carries no net and each one demands clearance -- so a GND pin whose
# neighbours are all unused has no copper touching it on either layer.  U1
# pad 35 was exactly that: a ground pin on the Tang Nano connected to nothing.
#
# No zone setting fixes it, because the obstruction is the neighbouring pads;
# dropping the zone clearance to 0.2 mm and solid-connecting the pads both
# helped and neither was sufficient.  Letting the router carry GND as a real
# net did work, but it needs the same few corridors as everything else and
# took the ones the SPI nets wanted.  What the pin actually needs is 2.5 mm of
# copper to reach pour that is already there, so that is what it gets.
for layer in (pcbnew.F_Cu,pcbnew.B_Cu):
    z=pcbnew.ZONE(b); z.SetLayer(layer); z.SetNet(netobj['GND'])
    # 0.2 mm, not 0.3.  The module headers are 1.7 mm pads on 2.54 mm pitch,
    # and all but a handful carry no net, so the pour has to thread between
    # them to reach the GND pins at all.  At 0.3 mm clearance that thread is
    # 0.24 mm wide and the filler drops it, which left U1 pad 35 boxed in with
    # no copper touching it on either layer -- a ground pin on the Tang Nano
    # connected to nothing.  At 0.2 mm it is 0.44 mm and survives.  0.2 mm is
    # the clearance the rest of the board already uses.
    z.SetLocalClearance(MM(0.2)); z.SetMinThickness(MM(0.2))
    z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
    z.SetThermalReliefGap(MM(0.3)); z.SetThermalReliefSpokeWidth(MM(0.4))
    # Throw away pockets of copper that end up touching no GND pad.  Left in,
    # a 0.8 x 0.9 mm scrap between C5 and the ADC's VDD pin was reported as
    # part of the GND zone that nothing connects to -- true, and the honest
    # fix is to not fabricate it.
    z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
    o=z.Outline(); o.NewOutline()
    for x,y in [(0.3,0.3),(W-0.3,0.3),(W-0.3,H-0.3),(0.3,H-0.3)]: o.Append(MM(x),MM(y))
    b.Add(z)
pcbnew.ZONE_FILLER(b).Fill(b.Zones())
b.Save('coco2_joystick.kicad_pcb')

print('board %g x %g mm' % (W,H))
for f in sorted(b.GetFootprints(),key=lambda f:f.GetReference()):
    l,r,t,bo=crtyd(f)
    print('  %-4s x %6.2f..%6.2f  y %6.2f..%6.2f' % (f.GetReference(),l,r,t,bo))
print('tracks:',len([t for t in b.GetTracks() if t.Type()==pcbnew.PCB_TRACE_T]),
      'vias:',len([t for t in b.GetTracks() if t.Type()==pcbnew.PCB_VIA_T]))
print('UNROUTED:',fails if fails else 'NONE')
