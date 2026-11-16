; ===========================================================================
; defs.asm -- THE HOLLOW KING: the machine, the memory, the game's state and
; the shapes of its data.
;
; The game runs with Color BASIC and Disk BASIC switched in, as BASIC leaves
; them: the keyboard is the ROM's (POLCAT), the disk the ROM's (DSKCON), and
; BASIC's own interrupt keeps the time and turns the drive motor off.  Its
; variables are all at full addresses (no direct page of its own), so the
; ROM's direct page at 0 is never disturbed.
;
;   $0400-$05FF  the text screen
;   $0E00-$0FFF  the stack
;   $1000-$25FF  the game's state, cleared at start-up; SAVE writes its
;                first SAVELEN bytes to HKSAVE.DAT (Disk BASIC leaves
;                $0E00-$25FF to Extended BASIC's graphics pages, which this
;                never uses)
;   $2A00-$7FFF  the code, then the tables (monsters, items, classes,
;                spells, verbs, the text's pair dictionary: tables.asm,
;                made by build.py)
;
; On a real CoCo 2 (64K, no extended memory) the data lives in the RAM
; under the ROMs instead: the shared text at $8000-$BFFF and the level now
; being played at $C000-$FEFF (read again from the disk at each change of
; level).  xseek and xnext read it with the ROMs switched out for an
; instant (SAM TY), interrupts held off; everything else runs with them in.
;
; The extended memory (1 MB at $FF50-$FF53) holds everything else: the
; shared text and its index at $00000 (HKTEXT.DAT), and each level's map,
; scripts and words at $n0000 for level n (HKLEVnn.DAT), read off the disk
; the first time the level is reached.
; ===========================================================================

; --- the machine --------------------------------------------------------------
PIA0A   equ     $FF00
PIA0B   equ     $FF02
VDG     equ     $FF22
XM0     equ     $FF50           ; extended memory: address 19-16
XM1     equ     $FF51           ;   15-8
XM2     equ     $FF52           ;   7-0 (writing it fetches)
XMD     equ     $FF53           ; the byte there, stepping on
TEXT    equ     $0400
POLCAT  equ     $A000           ; the ROM's keyboard: [POLCAT], Z set if no key
TIMER   equ     $0112           ; BASIC's 60 Hz count

STACK   equ     $1000
STATE   equ     $1000
TEXTRAM equ     $8000           ; (a CoCo 2: the shared text, under the ROMs,
LVRAM   equ     $C000           ;   and the level now being played)
TITLEPIC equ    $C000           ; the title picture, until a level is loaded

; --- the screen -----------------------------------------------------------------
SCRW    equ     32
TOPLINE equ     1               ; the text window: lines 1-15 (line 0 the status)
BOTLINE equ     15

; --- a foe in the fight ---------------------------------------------------------------
FO_MON  equ     0               ; its monster (MO_), $FF none / gone
FO_HP   equ     1               ; hit points (2)
FO_MHP  equ     3               ; most (2)
FO_ASLEEP equ   5
FO_HELD equ     6               ; rounds held
FO_AC   equ     7               ; its armour (the mirror's differ)
FO_SIZE equ     8

; --- the game's state ($1000-) -----------------------------------------------------
; Everything from SV_START to SV_END is what SAVE keeps.
        org     STATE
SV_START
sv_magic rmb    2               ; "HK" in a saved game
hname   rmb     12              ; the hero: name (ends at 0)
hclass  rmb     1               ;   class (CL_)
hlev    rmb     1               ;   level (1-12)
hxp     rmb     2               ;   experience
hhp     rmb     2               ;   hit points now
hmhp    rmb     2               ;   their most (before drain)
hdrain  rmb     1               ;   lost to the dead's draining touch
hsp     rmb     1               ;   spell points now
hstat   rmb     5               ;   STR DEX CON INT WIS
hgold   rmb     3               ;   gold (24 bits)
hrally  rmb     1               ; once-a-rest powers left: rally, smite, lay
hsmite  rmb     1
hlay    rmb     1
eqw     rmb     1               ; equipped: pack slot of the weapon ($FF none),
eqa     rmb     1               ;   armour,
eqs     rmb     1               ;   shield,
eqr     rmb     1               ;   ring,
eqm     rmb     1               ;   amulet
NPACK   equ     40
pack    rmb     NPACK*4         ; the pack: 4 bytes an item (IT_ id, ench|ego<<4,
                                ;   charges or page, how many more); id 0 = empty
flags   rmb     32              ; the story's flags (256)
curlev  rmb     1               ; where: the level (1-10),
curroom rmb     1               ;   the room
lastroom rmb    1               ;   the room before (FLEE goes back to it)
lvseen  rmb     2               ; levels reached (bit n-1)
kills   rmb     2               ; monsters killed
turns   rmb     2               ; moves made
lower   rmb     1               ; true lower case on
seed    rmb     2               ; the dice
NRMAX   equ     48
RSTATE  rmb     10*NRMAX*2      ; each level, each room: 2 bytes (RS_)
NFLOOR  equ     40
floor   rmb     NFLOOR*6        ; things lying on floors: level, room, item(4)
SV_END
SAVELEN equ     SV_END-SV_START

; room state, first byte
RS_SEEN equ     1               ; visited
RS_DEAD equ     2               ; its lair's monsters dead
RS_CHEST equ    4               ; its chest opened
RS_TRAP equ     8               ; its trap sprung or disarmed
RS_SECRET equ   $10             ; its hidden door found
RS_OPEN equ     $20             ; its locked door unlocked
RS_FIRST equ    $40             ; its "first" hook run
RS_KNOWN equ    $80             ; on the map (seen through a door)
; room state, second byte: its fixed items taken (bit n: item n)

; --- not saved ----------------------------------------------------------------------
room    rmb     24              ; the current room's record (RM_)
rsp     rmb     2               ; its state's address in RSTATE
inbuf   rmb     40              ; the line typed
words   rmb     4*12            ; it, in up to 4 words of up to 11 letters (0 ends)
nwords  rmb     1
verb    rmb     1               ; the verb (VB_)
nounp   rmb     2               ; the first word after it (0: none)
col     rmb     1               ; the cursor: column,
line    rmb     1               ;   line
nlines  rmb     1               ; lines since the last key (for --MORE--)
wbuf    rmb     34              ; the word being printed
wlen    rmb     1
xp24    rmb     3               ; a string's place in the extended memory
dstk    rmb     40              ; the pair decoder's stack
dsp     rmb     2
argn    rmb     2               ; the message arguments: a number,
argn2   rmb     2               ;   another,
argm    rmb     1               ;   a monster (MO_),
argc    rmb     1               ;   how many,
argi    rmb     4               ;   an item,
argd    rmb     1               ;   a direction,
args    rmb     1               ;   a spell
nbuf    rmb     40              ; a name being made (item names)
nbp     rmb     2               ;   where the next letter goes
nbuf2   rmb     40              ; another (a monster's name, for its "a" or "an")
nbe     rmb     2               ; the end of the buffer being written
tobuf   rmb     1               ; strings go into nbuf, not to the screen
tmp     rmb     2
tmp2    rmb     2
tmp3    rmb     2
tmp4    rmb     2
cnt     rmb     1
cnt2    rmb     1
gtmp    rmb     1               ; genitem's count
fwc     rmb     1               ; flushw's count,
nzf     rmb     1               ;   the numbers': a digit shown yet,
ndig    rmb     1               ;   the digit,
mcnt    rmb     1               ;   matchit's letters
ttmp    rmb     1               ; tohit's divisor
slim    rmb     2               ; schr's limit (the status line's end, or the screen's)
itmp    rmb     2               ; itemname's entry
fvpre   rmb     1               ; findverb: starts of words allowed
xptr    rmb     2               ; (a CoCo 2) the place in the RAM under the ROMs
dk_ram  rmb     1               ; the loader writes to the RAM under the ROMs,
dk_wp   rmb     2               ;   here
dcnt    rmb     1               ; dice: how many,
dsid    rmb     1               ;   their sides
acted   rmb     1               ; the hero used this round (their turn next)
mirratk rmb     1               ; your reflection: its attack bonus,
mirrdn  rmb     1               ;   its weapon's dice,
mirrds  rmb     1
mirrdp  rmb     1               ;   and their bonus
; the fight
fight   rmb     1               ; a fight is on
NFOE    equ     4
foes    rmb     NFOE*FO_SIZE    ; the foes (FO_)
nfoe    rmb     1
frnd    rmb     1               ; its round
fhit    rmb     1               ; bonuses for this fight: to hit,
fdmg    rmb     1               ;   damage,
fac     rmb     1               ;   armour,
fatk    rmb     1               ;   extra attacks,
ffire   rmb     1               ;   fire warded,
fpois   rmb     1               ;   poison warded,
fsmite  rmb     1               ;   the next blow is a smite,
ffree   rmb     1               ;   paralysis already suffered,
flost   rmb     1               ;   a turn to lose,
fsurp   rmb     1               ;   they were surprised (a backstab waits),
fwander rmb     1               ;   a wandering band (not the room's lair),
fmon    rmb     1               ;   its monster (MO_)
finvis  rmb     1               ;   invisible: the next flee is sure
loaded  rmb     1               ; the level now in the extended memory's slot
evp     rmb     3               ; the event script's place
evdone  rmb     1               ; how it ended (EVR_)
evstop  rmb     1               ;   (the script has stopped)
dkbuf   rmb     256             ; the disk: a sector,
dkfat   rmb     68              ;   the FAT,
dk_drv  rmb     1               ;   and where things are
dk_trk  rmb     1
dk_sec  rmb     1
dk_end  rmb     2               ; the end of the sector's bytes
dk_g    rmb     1               ; this granule
dk_left rmb     1               ; its sectors still to read
dk_last rmb     2               ; bytes in the file's last sector
dk_cnt  rmb     2               ; this record's bytes left
dk_state rmb    1               ; 0 a header, 1 its bytes, 2 done
dk_hi   rmb     1               ; header bytes so far
dk_hdr  rmb     6
dk_name rmb     2
dk_n    rmb     2
dirty   rmb     1               ; the status line needs drawing again
dead    rmb     1
won     rmb     1
STATEEND


; --- a room's record (the level data's, copied to `room`) ----------------------------
RM_XY   equ     0               ; x<<4 | y on the map
RM_EX   equ     1               ; exits N S E W U D: a room, $FF none, $FE the next level
RM_LOCK equ     7               ; locked exits (bits N S E W U D = 0..5)
RM_HIDE equ     8               ; hidden exits
RM_KIND equ     9               ; RK_ bits
RM_TRAP equ     10              ; a trap's kind (0 none)
RM_MON  equ     11              ; its lair's monster ($FF none)
RM_CNT  equ     12              ;   how many
RM_NAME equ     13              ; its name (a string, 2)
RM_DESC equ     15              ; a special room's description (2); an ordinary
RM_SA   equ     15              ;   room's three sentences: a, b,
RM_SB   equ     16
RM_SC   equ     17              ;   c
RM_HOOK equ     18              ; its hooks (level offset, 0 none)
RM_ITEM equ     20              ; its fixed items (level offset, 0 none)
RM_SCEN equ     22              ; its scenery (level offset, 0 none)
RM_SIZE equ     24
RK_SPEC equ     1               ; special: RM_DESC is a whole description
RK_CHEST equ    2
RK_CTRAP equ    4               ; the chest is trapped
RK_ENTRY equ    8               ; the level's entry (up)
RK_STAIR equ    $10             ; the stair down
RK_BOSS equ     $20
RK_VAULT equ    $40
RK_SHOP equ     $80             ; a merchant's

; --- a level's header (at $n0000 in the extended memory) ---------------------------
LH_MAGIC equ    0               ; "HK"
LH_NUM  equ     2
LH_NROOM equ    3
LH_ENTRY equ    4
LH_STAIR equ    5
LH_BOSS equ     6
LH_KEY  equ     7               ; the vault's key (IT_)
LH_SA   equ     8               ; the sentence tables a, b, c (offsets, 2 each)
LH_SB   equ     10
LH_SC   equ     12
LH_TITLE equ    14              ; its title (a string, 2),
LH_CHAP equ     16              ;   chapter,
LH_ARRIVE equ   18              ;   the words on first arriving
LH_FAR  equ     20              ; where GOFAR goes
LH_WAND equ     21              ; the wandering monsters: up to 6 (MO_), $FF ends
LH_SHOP equ     27              ; the merchant's stock list (0 none)
LH_ROOMS equ    32              ; the rooms, RM_SIZE each

; --- the event scripts (event.asm) ---------------------------------------------------
EV_END  equ     0
EV_PRINT equ    1               ; string (2)
EV_JNF  equ     2               ; flag, rel: jump if the flag is clear
EV_JF   equ     3               ; flag, rel: jump if it is set
EV_JMP  equ     4               ; rel
EV_SET  equ     5               ; flag
EV_CLR  equ     6               ; flag
EV_GIVE equ     7               ; an item (4)
EV_GOLD equ     8               ; n (2)
EV_XP   equ     9               ; n (2)
EV_HEAL equ     10              ; n (0: all, spell points too)
EV_HURT equ     11              ; n
EV_SPAWN equ    12              ; monster, count
EV_SECRET equ   13              ; this room's hidden doors found
EV_GOTO equ     14              ; room
EV_REVEAL equ   15              ; the whole level on the map
EV_JNH  equ     16              ; item, rel: jump if not carried
EV_TAKE equ     17              ; item
EV_JNC  equ     18              ; class bits, rel: jump if not of those classes
EV_STAT equ     19              ; ability, +n
EV_MAXHP equ    20              ; n
EV_ENCH equ     21              ; n: the weapon in hand, up to +3
EV_WIN  equ     22
EV_SHOP equ     23
EV_DEFAULT equ  24              ; go on and do what the command does anyway
EV_BLOCK equ    25              ; the move does not happen
EV_KILLROOM equ 26              ; the fight ends, its foes gone (no reward)
EV_MIRROR equ   27              ; your reflection steps out
EV_STUN equ     28              ; the first foe loses a round, and 3 armour
EV_JNFIGHT equ  29              ; rel: jump if no fight is on
EV_GOFAR equ    30
EV_HEALN equ    31              ; n hit points
EV_GIFT equ     32              ; gift set: an item for the hero's class

EVR_DONE equ    0               ; the event did it all
EVR_DEFAULT equ 1               ; do the default too
EVR_BLOCK equ   2               ; stop the move
