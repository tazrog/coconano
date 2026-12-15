; ===========================================================================
; vars.asm -- the variables, after the code (cleared at start-up)
; ===========================================================================
VARS    equ     *

; --- the screen -----------------------------------------------------------------
currow  rmb     1
curcol  rmb     1
inv     rmb     1
css     rmb     1
pcmask  rmb     2
srneg   rmb     1
pcinv   rmb     1
pctmp   rmb     1
ivn     rmb     1
ivc     rmb     1
ivm     rmb     1
ivlm    rmb     1
ivrm    rmb     1
ivb     rmb     1
pcmul   rmb     1
pccnt   rmb     1
pcbits  rmb     2
pcx     rmb     1
pxmode  rmb     1
gx      rmb     1               ; (gx gy, gw gh: in pairs)
gy      rmb     1
gw      rmb     1
gh      rmb     1
gpat    rmb     2
frx     rmb     1
fry     rmb     1
frw     rmb     1
frh     rmb     1
fx2     rmb     1
flm     rmb     1
frm     rmb     1
flb     rmb     1
fnb     rmb     1
fy      rmb     1
fh      rmb     1
fp      rmb     1
fltmp   rmb     1
vx_x    rmb     1
vx_y    rmb     1
lx1     rmb     1
ly1     rmb     1
lx2     rmb     1
ly2     rmb     1
l_dx     rmb     1
l_dy     rmb     1
l_sx     rmb     1
l_sy     rmb     1
ltmp    rmb     2
lerr    rmb     2
le2     rmb     2

; --- the keyboard and fields ----------------------------------------------------------
frames  rmb     2
kframe  rmb     2
kcols   rmb     8
ks_key  rmb     1
ks_col  rmb     1
ks_row  rmb     1
ks_now  rmb     1
ks_new  rmb     1
ks_shift rmb    1
kq      rmb     8
kq_n    rmb     1
lastk   rmb     1
lastkp  rmb     2
ktime   rmb     2
kdelay  rmb     2
f_row   rmb     1
f_col   rmb     1
f_w     rmb     1
f_max   rmb     1
f_mode  rmb     1
f_buf   rmb     2
f_fresh rmb     1
f_chg   rmb     1
ebuf    rmb     24
abuf    rmb     12

; --- numbers --------------------------------------------------------------------------
dvn     rmb     4
dvd     rmb     4
dvr     rmb     4
dcnt    rmb     1
dsgn    rmb     1
mm16    rmb     2
mmul    rmb     4
ut      rmb     4
dgt     rmb     10
fflag   rmb     1
fneg    rmb     1
fdn     rmb     1
fdw     rmb     1
ft      rmb     4
ft2     rmb     4
pn32    rmb     4
NUMBUF  rmb     24
pa32    rmb     4
pamt    rmb     3
pafrac  rmb     1
pandig  rmb     1
dy      rmb     1
dm      rmb     1
dd      rmb     1
dtmp    rmb     1
refdate rmb     2
pdn     rmb     1
pdacc   rmb     2
pdv     rmb     6
ptmp    rmb     4

; --- the ledger -------------------------------------------------------------------------
nrec    rmb     2
npay    rmb     2
workdate rmb    2
dirty   rmb     1
catdirty rmb    1
paydirty rmb    1
loaderr rmb     1
ydirty  rmb     128
ydrv    rmb     128
drvok   rmb     8               ; (4-7: FujiNet's #0-#3; drvbak follows it: scanall clears both)
drvbak  rmb     8               ; the drive holds a backup (FINBAK.DAT)
byr     rmb     128             ; the years whose files a backup drive has
bkmode  rmb     1               ; saveall is making a backup, to bkdrv
bkdrv   rmb     1
bk_st   rmb     1
bk_led  rmb     1
sd_fn   rmb     2
lvtab   rmb     2+128           ; the ledger's own drives, kept over a restore
lvdate  rmb     2
catdrv  rmb     1
paydrv  rmb     1
datadrv rmb     1
hisaved rmb     1               ; (CoCo 2) $E000-$FEFF is kept in XB_SCR
ndrv    rmb     1               ; drives looked through: 4, or 8 with FujiNet's
dwdead  rmb     1               ; FujiNet did not answer at all: not asked again
REC     rmb     RECLEN
PAYB    rmb     PAYLEN
PNAME   rmb     NAMELEN+2
CATS    rmb     CATLEN*MAXCAT
catord  rmb     MAXCAT
crank   rmb     MAXCAT
ncat    rmb     1
nexp    rmb     1
sc_t    rmb     1
sp_hi   rmb     1
sp_lo   rmb     1
sp_i    rmb     1
sp_o    rmb     1
cl_c    rmb     1
cl_start rmb    1
cl_i    rmb     1
cl_cat  rmb     1
cl_cur  rmb     1
cl_n    rmb     1
cl_key  rmb     1
cl_buf  rmb     CNAMELEN
capslk  rmb     1               ; SHIFT-0: the capitals lock ($FF on)
nkeys   rmb     1               ; keys getkey has given (catletter)
rstpend rmb     1               ; a restore not saved yet: no autosave
dk_key  rmb     1               ; the summary's key just used (autosave)

; --- the extended memory ---------------------------------------------------------------
rtmp    rmb     3
bkey    rmb     2
bmid    rmb     2
mvs     rmb     3
mvd     rmb     3
mvn     rmb     3
mvc     rmb     2
ins_at  rmb     2
fp_s    rmb     2
d_from  rmb     2
d_to    rmb     2
tcnt    rmb     2
sram    rmb     1
cattot  rmb     4*MAXCAT
tin     rmb     4
tout    rmb     4
tnet    rmb     4
tpct    rmb     4

; --- the disk ---------------------------------------------------------------------------
dk_op   rmb     1
dk_try  rmb     1
dk_drv  rmb     1
dk_trk  rmb     1
dk_sec  rmb     1
dk_st   rmb     1
dk_err  rmb     1
dk_name rmb     2
dk_dsec rmb     1
dk_fsec rmb     1
dk_foff rmb     1
dk_doff rmb     1
dk_g    rmb     1
dk_next rmb     1
dk_last rmb     2
dk_left rmb     1
dk_n    rmb     2
dk_hp   rmb     2
dk_guard rmb    1
dk_wname rmb    2
dk_tot  rmb     3
dk_rem  rmb     3
dk_nsec rmb     2
dk_ngr  rmb     1
dk_lastn rmb    1
dk_old  rmb     1
dk_i    rmb     1
fc_n    rmb     1
glist   rmb     68
fdst    rmb     3
fsrc    rmb     3
fdlen   rmb     3
fsize   rmb     3
fsum    rmb     2
FHDR    rmb     HDRLEN
FNAME   rmb     11
ycnt3   rmb     3
la_y    rmb     1
xs_n    rmb     3
xs_s    rmb     2
sv_bad  rmb     1
sv_y    rmb     1
sv_lo   rmb     2
sv_cnt  rmb     2
wa_first rmb    1
wa_d    rmb     1

; --- the summary --------------------------------------------------------------------------
ds_m    rmb     1
ds_y    rmb     1
ds_n    rmb     1
dc_c    rmb     1
dt_i    rmb     1
dt_c    rmb     1
bb_bud  rmb     4
bb_sp   rmb     4
sc_px   rmb     2
sc_a    rmb     4
sc_b    rmb     4
rank    rmb     MAXCAT
nrank   rmb     1
rk_t    rmb     1
rk_i    rmb     1
rk_o    rmb     1
miss    rmb     4*MAXMISS       ; due entries: payee, date
nmiss   rmb     1
pm_i    rmb     1
pm_sel  rmb     1               ; M: the one lit,
pm_top  rmb     1               ;   the first shown,
mamt    rmb     3*MAXMISS       ;   each one's amount (ENTER changes it)
pm_buf  rmb     12              ;   and the amount as it is typed
rc_pg   rmb     1               ; report 5: its page (D, A),
rl_d    rmb     2               ;   a payee's next date,
dl_none rmb     2               ; duelist: what it says when there are none,
dl_rep  rmb     1               ;   set: how each repeats, not its category
dl_late rmb     1               ;   those before the work date
dl_row  rmb     1               ;   the row drawn
pi_c    rmb     1               ; paidin: the category byte read
sm_i    rmb     1
ps_fl   rmb     1
rp_k    rmb     1               ; R: the repeat chosen (RP_*)
rp_n    rmb     1               ; R: days to count
rp_d    rmb     2               ; R: a date
fc_pg   rmb     1               ; the forecast: its page (C, T, U),
fc_top  rmb     1               ;   the first due one shown,
fc_m0   rmb     1               ;   its first month
fc_y0   rmb     1
fc_cnt  rmb     2               ;   the recurring entries counted
fc_run  rmb     4
fc_low  rmb     4
fc_lowm rmb     1
ps_last rmb     2
oc_from rmb     2               ; payocc: the dates looked at,
oc_to   rmb     2
oc_fn   rmb     2               ;   and the routine given each due one
oc_d    rmb     2
oc_step rmb     1
oc_m    rmb     1
oc_y    rmb     1
oc_dd   rmb     1
da_n    rmb     1
gp_g    rmb     2               ; payocc, settle: the date looked at,
gp_n    rmb     1               ;   which after P_THRU (1 the first)
gn_d    rmb     2               ; gnext: the date it is after,
gn_mo   rmb     1               ;   a yearly one's month
gn_dd   rmb     1               ;   and day
ip_n    rmb     1               ; ispaid: days before
ti_d    rmb     2               ; thruinit: the day before the work month
nd_p    rmb     2               ; nextdue: the payee
cal_d   rmb     2               ; report 5's calendar: the lit day,
cal_n   rmb     1               ;   the days in its month,
cal_w   rmb     1               ;   the day of the week of its 1st,
cal_t   rmb     1               ;   the work date's day (0: another month),
cal_i   rmb     1               ;   the day drawn,
cal_r   rmb     1               ;   the row listed,
cal_c   rmb     1               ;   a count

; --- the entry form -----------------------------------------------------------------------
en_edit rmb     1
en_dset rmb     1
en_date rmb     2
en_idx  rmb     2
en_cat  rmb     1
en_neg  rmb     1               ; the amount typed with a - (R_NEG)
en_pay  rmb     2
en_field rmb    1
dsx     rmb     1               ; dstep: 1 a day on, -1 back
en_cfoc rmb     1
en_saved rmb    1
en_dbuf rmb     12
en_pbuf rmb     NAMELEN+2
en_abuf rmb     12
en_recent rmb   40
en_nrecent rmb  1
nmt     rmb     1
mt_sel  rmb     1
mt      rmb     2*NMATCH
mtsc    rmb     2*NMATCH
dm_s    rmb     2
dm_i    rmb     1

; --- the register --------------------------------------------------------------------------
fl_text rmb     NAMELEN+2
fl_cat  rmb     1
fl_kind rmb     1
fl_from rmb     2
fl_to   rmb     2
fl_min  rmb     3
fl_max  rmb     3
fl_on   rmb     1
ff_f    rmb     1
ff_cfoc rmb     1
ff_from rmb     12
ff_to   rmb     12
ff_min  rmb     12
ff_max  rmb     12
nres    rmb     2
res_in  rmb     4
res_out rmb     4
bl_n    rmb     1
bl_filt rmb     1
bl_save rmb     3
lstp    rmb     3
pmask   rmb     MAXPAY/8
rg_top  rmb     2
rg_sel  rmb     2
rg_rev  rmb     1
rg_r    rmb     1
sortmode rmb    1
rs_kb   rmb     1
rs_pay  rmb     1
rs_koff rmb     1
rs_i    rmb     2
rs_idx  rmb     2
rs_key  rmb     3
rs_at   rmb     3
rs_wr   rmb     3
rs_from rmb     1
rs_to   rmb     1
rs_byte rmb     1
rs_left rmb     1
rs_item rmb     5
rs_sum  rmb     2
rs_chunk rmb    1
rs_cnt  rmb     512
rs_badr rmb     768
 ifndef COCO3
rs_c3   rmb     1536
 else
rs_c3   equ     $0E00           ; (the CoCo 3: under the stack, $0E00-$13FF;
                                ;   the stack keeps $1400-$1FFF)
 endc

; --- categories and payees -----------------------------------------------------------------
cs_sel  rmb     1
cs_top  rmb     1
cs_cat  rmb     1
cs_new  rmb     1
cs_to   rmb     1
cs_c    rmb     1
cs_r    rmb     1
cs_p    rmb     2
cs_kind rmb     1
cs_bud  rmb     2
cs_uses rmb     2
cs_mon  rmb     4*MAXCAT
ps_sel  rmb     2
ps_top  rmb     2
ps_n    rmb     2
ps_skip rmb     2
ps_p    rmb     2
ps_into rmb     2

; --- reports ----------------------------------------------------------------------------------
rp_m    rmb     1
rp_y    rmb     1
rp_i    rmb     1
rp_nm   rmb     1
rp_yr   rmb     1
rp_kind rmb     1
rp_row  rmb     1
pr_mode rmb     1               ; report 7: 0 a month, 1 a year, 2 all time
pr_kind rmb     1               ;   0 spending, 1 income
pr_top  rmb     2               ;   the first place shown
pr_i    rmb     2
pr_r    rmb     1
pr_tot  rmb     4               ;   all the payees' total
rp_c    rmb     1
rp_p    rmb     2
rp_tot  rmb     4
ch_in   rmb     48              ; (ch_out straight after it)
ch_out  rmb     48
ch_max  rmb     4
ch_n    rmb     1
ch_top  rmb     1
ch_h    rmb     1
ch_x    rmb     1
ch_w    rmb     1
ch_base rmb     1
ch_span rmb     1
ch_i    rmb     1
ch_bx   rmb     1
ch_bw   rmb     1
ch_lw   rmb     1
ch_lrow rmb     1
ch_first rmb    2
ml_m    rmb     1               ; (ml_m ml_y: a pair)
ml_y    rmb     1
yr_in   rmb     4
yr_out  rmb     4
pi_i    rmb     2
pi_o    rmb     2
bw_b    rmb     1
bw_w    rmb     1
bw_bv   rmb     4
bw_wv   rmb     4
bt_bud  rmb     4
bt_mon  rmb     4
bt_ytd  rmb     4

xbsrta  rmb     1               ; the sort buffers' banks (xmsize)
xbsrtb  rmb     1
maxrec  rmb     2               ; the most entries the memory holds
maxsort rmb     2               ; the most entries a list sorts
 ifdef COCO3
; --- the CoCo 3 edition ------------------------------------------------------------
srbuf   rmb     8               ; an entry, for sumrange
xport   rmb     1               ; the CoCo 3 edition: not 0 with the Nano's port
xa0     rmb     1               ; the extended memory's address (xmem3.asm)
xa1     rmb     1
xa2     rmb     1
xvb     rmb     1               ;   its virtual block
xpb     rmb     1               ;   the physical block that holds it
xp      rmb     2               ;   the place in the window
gcol    rmb     1               ; the colours (video3.asm)
gcol2   rmb     1
tfg     rmb     1
gtkey   rmb     1
gtb     rmb     1
gtf     rmb     1
gtv     rmb     1
gp2     rmb     4
flpat   rmb     2
flpv    rmb     4
flk     rmb     1
dk_spun rmb     1               ; real drives (disk.asm)
dk_spt  rmb     2
dk_offat rmb    2
dk_wason rmb    1
dk_e    rmb     1
dk_lt   rmb     1
dk_ld   rmb     1
dk_tt   rmb     4
        rmb     (256-(*&255))&255     ; (to a page: gtab is found by its high byte)
gtab    rmb     256             ; the text's lines in the colours (gtsure)
 endc

; report 6, trends
tr_f    rmb     2               ; the ledger's first month and year
tr_fi   rmb     2               ; it, this month and the average's first,
tr_ci   rmb     2               ;   counted in months from January 2000
tr_si   rmb     2
tr_n    rmb     1               ; the months in the average (0-12)
tr_ym   rmb     1               ; the months of the year the ledger covers
tr_i    rmb     12              ; income: this month, last month, usual
tr_o    rmb     12              ; spending: the same
tr_nt   rmb     12              ; net: the same
tr_y    rmb     12              ; the year so far: income, spending, net
tr_p    rmb     12              ; and on pace for the year
tr_best rmb     1               ; the category furthest from its usual,
tr_bv   rmb     4               ;   and how far
rt_f    rmb     1               ; rtrow: the figures' flags,
rt_pc   rmb     1               ;   the change as a per cent (or dollars)

; the printer
lp_dly  rmb     2               ; the count for a bit (BASIC's LPTBTD)
lp_c    rmb     1               ; the byte going out,
lp_n    rmb     1               ;   its bits still to go
lp_end  rmb     2               ; prrow: past the row's last character
lp_last rmb     1               ; prscreen: the last row with anything
lp_stop rmb     1               ; BREAK pressed: stop
lp_i    rmb     2               ; the register: the entry printing
lp_r0   rmb     1               ; prpages: the first row of the list,
lp_rn   rmb     1               ;   its rows a page,
lp_pg   rmb     1               ;   the page printing,
lp_row  rmb     1               ;   the row printing,
lp_fn   rmb     2               ;   what draws a page,
lp_sv   rmb     2               ;   and the place shown before

VARSEND equ     *
