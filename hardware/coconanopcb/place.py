import pcbnew, os
LIB='/app/extensions/Library/footprints'
LOCAL=os.path.abspath('footprints.pretty')
MM=pcbnew.FromMM
W,H=90.0,85.0

b=pcbnew.CreateEmptyBoard()
def add(lib,name,ref,val,x,y,rot=0):
    fp=pcbnew.FootprintLoad(lib,name)
    assert fp is not None, (lib,name)
    b.Add(fp)
    fp.SetReference(ref); fp.SetValue(val)
    if rot: fp.SetOrientationDegrees(rot)
    fp.SetPosition(pcbnew.VECTOR2I(MM(x),MM(y)))
    return fp

# --- north edge: two joystick sockets facing out, reset button ---------------
J1=add(LOCAL,'DIN5_180_RightAngle_4UCON_05138','J1','JOY1 RIGHT',20,0)
J2=add(LOCAL,'DIN5_180_RightAngle_4UCON_05138','J2','JOY2 LEFT',48,0)
SW1=add(LIB+'/Button_Switch_THT.pretty','SW_PUSH-12mm','SW1','RESET',61.5,6.5)

# --- the two modules, USB ends south ----------------------------------------
U1=add(LOCAL,'Sipeed_TangNano20K','U1','TangNano20K',17,55)
U2=add(LIB+'/Module.pretty','RaspberryPi_Pico_Common_THT','U2','Pico',81.78,78.26,180)

# --- ADC and passives in the open band between them -------------------------
U3=add(LIB+'/Package_DIP.pretty','DIP-16_W7.62mm_Socket','U3','MCP3008',40,26)
C=[]
for i,(x,y) in enumerate([(33,44),(33,48),(33,52),(33,56)]):
    C.append(add(LIB+'/Capacitor_THT.pretty','C_Disc_D5.0mm_W2.5mm_P5.00mm',f'C{i+1}','10n',x,y,90))
C5=add(LIB+'/Capacitor_THT.pretty','C_Disc_D5.0mm_W2.5mm_P5.00mm','C5','10n',52,26,90)
C6=add(LIB+'/Capacitor_THT.pretty','C_Disc_D5.0mm_W2.5mm_P5.00mm','C6','1u',56,26,90)
R1=add(LIB+'/Resistor_THT.pretty','R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal','R1','1M DNP',33,64,90)
R2=add(LIB+'/Resistor_THT.pretty','R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal','R2','1M DNP',33,76,90)

# --- board outline + mounting holes -----------------------------------------
for a,z in [((0,0),(W,0)),((W,0),(W,H)),((W,H),(0,H)),((0,H),(0,0))]:
    s=pcbnew.PCB_SHAPE(b); s.SetShape(pcbnew.SHAPE_T_SEGMENT)
    s.SetStart(pcbnew.VECTOR2I(MM(a[0]),MM(a[1])))
    s.SetEnd(pcbnew.VECTOR2I(MM(z[0]),MM(z[1])))
    s.SetLayer(pcbnew.Edge_Cuts); s.SetWidth(MM(0.1)); b.Add(s)

b.Save('coco2_joystick.kicad_pcb')

# --- report where every pad landed -------------------------------------------
print('%-6s %-4s %8s %8s' % ('ref','pad','x','y'))
for fp in b.GetFootprints():
    xs=[];ys=[]
    for p in fp.Pads():
        q=p.GetPosition(); xs.append(pcbnew.ToMM(q.x)); ys.append(pcbnew.ToMM(q.y))
    print('%-6s %2d pads  X %6.2f..%6.2f   Y %6.2f..%6.2f' %
          (fp.GetReference(),len(xs),min(xs),max(xs),min(ys),max(ys)))
