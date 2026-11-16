; tables.asm -- made by build.py: do not edit (it follows the code)
MS_A             equ     0
MS_AN            equ     1
MS_THE           equ     2
MS_THEC          equ     3
MS_YOUR          equ     4
MS_YOURC         equ     5
MS_HUH           equ     6
MS_BUSY          equ     7
MS_LOADING       equ     8
MS_CHEST         equ     9
MS_CHESTOPEN     equ     10
MS_EXITS         equ     11
MS_DIR           equ     12
MS_LOCKEDX       equ     13
MS_NONE          equ     14
MS_LOCKED        equ     15
MS_UNLOCK        equ     16
MS_NOWAY         equ     17
MS_TRAPSEEN      equ     18
MS_HALF          equ     19
MS_SEARCH        equ     20
MS_FOUNDDOOR     equ     21
MS_NOTHING       equ     22
MS_DISARM        equ     23
MS_CHESTTRAP     equ     24
MS_OPENCHEST     equ     25
MS_NOOPEN        equ     26
MS_GOTIT         equ     27
MS_PACKFULL2     equ     28
MS_HERE          equ     29
MS_GETWHAT       equ     30
MS_NOTHERE       equ     31
MS_TAKEN         equ     32
MS_PACKFULL      equ     33
MS_DROPPED       equ     34
MS_WHICH         equ     35
MS_NOTCARRIED    equ     36
MS_CANTEQUIP     equ     37
MS_TWOHAND       equ     38
MS_EQUIPPED      equ     39
MS_CANTUSE       equ     40
MS_NOTWORN       equ     41
MS_REMOVED       equ     42
MS_PACK          equ     43
MS_DASH          equ     44
MS_INUSE         equ     45
MS_EMPTY         equ     46
MS_GOLD          equ     47
MS_SHEET1        equ     48
MS_SHEETXP       equ     49
MS_SHEETXPM      equ     50
MS_SHEETHIT      equ     51
MS_SHEETATK      equ     52
MS_WIELD         equ     53
MS_WEAR          equ     54
MS_SHLD          equ     55
MS_RINGS         equ     56
MS_AMUL          equ     57
MS_ANYKEY        equ     58
MS_NOTHINGT      equ     59
MS_TREASURE      equ     60
MS_MAGIC         equ     61
MS_FISTS         equ     62
MS_NOSEE         equ     63
MS_ISWEAPON      equ     64
MS_ISARMOR       equ     65
MS_ISWORTH       equ     66
MS_FINDGOLD      equ     67
MS_FINDITEM      equ     68
MS_WARES         equ     69
MS_WARE          equ     70
MS_BUYSELL       equ     71
MS_NOSHOP        equ     72
MS_TOOPOOR       equ     73
MS_BOUGHT        equ     74
MS_NOTSOLD       equ     75
MS_SOLD          equ     76
MS_WONTBUY       equ     77
MS_WANDER        equ     78
MS_LAIR          equ     79
MS_SURPRISE      equ     80
MS_FACING        equ     81
MS_NOFOE         equ     82
MS_SMOKE         equ     83
MS_BACKSTAB      equ     84
MS_SMITES        equ     85
MS_HIT           equ     86
MS_CRIT          equ     87
MS_MISS          equ     88
MS_DIES          equ     89
MS_DESTROYED     equ     90
MS_LEVELUP       equ     91
MS_FOEHIT        equ     92
MS_FOEMISS       equ     93
MS_POISON        equ     94
MS_PARALYZE      equ     95
MS_PARALYZED     equ     96
MS_DRAIN         equ     97
MS_STEAL         equ     98
MS_BREATH        equ     99
MS_BURNED        equ     100
MS_DODGED        equ     101
MS_FSPELL        equ     102
MS_FLEEFAIL      equ     103
MS_FLED          equ     104
MS_NOSPELL       equ     105
MS_NOSP          equ     106
MS_CAST          equ     107
MS_NOMAGIC       equ     108
MS_SPELLS        equ     109
MS_SPELLLN       equ     110
MS_SLEEPS        equ     111
MS_ACUP          equ     112
MS_HASTE         equ     113
MS_TELEPORT      equ     114
MS_HEALED        equ     115
MS_BLESSED       equ     116
MS_HELD          equ     117
MS_RESISTS       equ     118
MS_NOBURN        equ     119
MS_SPHIT         equ     120
MS_RALLY         equ     121
MS_NOTYOU        equ     122
MS_SPENT         equ     123
MS_LAY           equ     124
MS_TURN          equ     125
MS_FLEES         equ     126
MS_NOUSE         equ     127
MS_STRONG        equ     128
MS_HERO          equ     129
MS_INVIS         equ     130
MS_ANTIDOTE      equ     131
MS_FIREW         equ     132
MS_SPLASH        equ     133
MS_MAPPED        equ     134
MS_EMPTYWAND     equ     135
MS_ZAP           equ     136
MS_EAT           equ     137
MS_RINGBELL      equ     138
MS_NOREST        equ     139
MS_RESTING       equ     140
MS_WOKEN         equ     141
MS_RESTED        equ     142
MS_PRAY          equ     143
MS_NOBELL        equ     144
MS_SAID          equ     145
MS_NOPULL        equ     146
MS_NOFORGE       equ     147
MS_NORIDE        equ     148
MS_NOANSWER      equ     149
MS_NOONE         equ     150
MS_NOKEY         equ     151
MS_PICKED        equ     152
MS_PICKFAIL      equ     153
MS_BASHED        equ     154
MS_BASHFAIL      equ     155
MS_NOLOCK        equ     156
MS_SCORE         equ     157
MS_CASE          equ     158
MS_NEWORLOAD     equ     159
MS_CLASSLN       equ     160
MS_CHOOSE        equ     161
MS_NOFILE        equ     162
MS_WEARIT        equ     163
MS_USEKEY        equ     164
ST_INTRO         equ     165
ST_LOWER_ASK     equ     166
ST_NAME_ASK      equ     167
ST_CLASS_ASK     equ     168
ST_STATS_HELP    equ     169
ST_READY         equ     170
ST_HELP          equ     171
ST_DEATH         equ     172
ST_DEATH_ASK     equ     173
ST_VICTORY       equ     174
ST_VICTORY_TAMSIN equ     175
ST_VICTORY_WENDEL equ     176
ST_VICTORY_END   equ     177
ST_QUIT_ASK      equ     178
ST_SAVED         equ     179
ST_RESTORED      equ     180
ST_NO_SAVE       equ     181
ST_SAVE_FAIL     equ     182
CL_FIGHTER       equ     0
CL_PALADIN       equ     1
CL_RANGER        equ     2
CL_CLERIC        equ     3
CL_THIEF         equ     4
CL_MAGE          equ     5
CL_NAME          equ     0
CL_HD            equ     2
CL_BABN          equ     3
CL_BABD          equ     4
CL_ARMOR         equ     5
CL_SHIELD        equ     6
CL_WEAP          equ     7
CL_SPSTAT        equ     8
CL_PRIME         equ     9
CL_KIT           equ     14
CL_BLURB         equ     16
CL_SIZE          equ     18
CLASSTAB
        fdb     502
        fcb     10,1,1,3,1,63,255,0,2,1,4,3
        fdb     KIT0,503
        fdb     504
        fcb     10,1,1,3,1,47,4,0,4,2,1,3
        fdb     KIT1,505
        fdb     506
        fcb     10,1,1,2,0,63,4,1,0,2,4,3
        fdb     KIT2,507
        fdb     508
        fcb     8,3,4,2,1,37,4,4,2,0,1,3
        fdb     KIT3,509
        fdb     510
        fcb     8,3,4,1,0,19,255,1,2,0,3,4
        fdb     KIT4,511
        fdb     512
        fcb     6,1,2,0,0,33,3,3,2,1,4,0
        fdb     KIT5,513
KIT0
        fcb     5,0,0,0,21,0,0,0,28,0,0,0,38,0,0,0
        fcb     38,0,0,0,58,0,0,0,0
KIT1
        fcb     5,0,0,0,21,0,0,0,28,0,0,0,38,0,0,0
        fcb     47,0,0,0,58,0,0,0,0
KIT2
        fcb     15,0,0,0,19,0,0,0,3,0,0,0,38,0,0,0
        fcb     38,0,0,0,58,0,0,0,0
KIT3
        fcb     4,0,0,0,21,0,0,0,28,0,0,0,38,0,0,0
        fcb     47,0,0,0,47,0,0,0,58,0,0,0,0
KIT4
        fcb     3,0,0,0,20,0,0,0,1,0,0,0,38,0,0,0
        fcb     38,0,0,0,38,0,0,0,58,0,0,0,0
KIT5
        fcb     2,0,0,0,26,0,0,0,38,0,0,0,38,0,0,0
        fcb     38,0,0,0,54,0,5,0,58,0,0,0,0
SE_MISSILE       equ     0
SE_SLEEP         equ     1
SE_SHIELD        equ     2
SE_FIREBALL      equ     3
SE_HASTE         equ     4
SE_LIGHTNING     equ     5
SE_DISINT        equ     6
SE_BLESS         equ     7
SE_BARK          equ     8
SE_HOLD          equ     9
SE_SMITE         equ     10
SE_FLAME         equ     11
SE_VOLLEY        equ     12
SE_CURE          equ     13
SE_HEAL          equ     14
SE_TELEPORT      equ     15
SP_LV            equ     0
SP_NAME          equ     6
SP_COST          equ     8
SP_EFF           equ     9
SP_TEXT          equ     10
SP_SIZE          equ     12
NSPELL           equ     16
SPELLTAB
        fcb     0,0,0,0,0,1
        fdb     514
        fcb     1,0
        fdb     515
        fcb     0,0,0,0,0,1
        fdb     516
        fcb     2,1
        fdb     517
        fcb     0,0,0,0,0,1
        fdb     220
        fcb     1,2
        fdb     518
        fcb     0,0,0,0,0,5
        fdb     519
        fcb     4,3
        fdb     520
        fcb     0,0,0,0,0,6
        fdb     521
        fcb     4,4
        fdb     522
        fcb     0,0,0,0,0,7
        fdb     523
        fcb     5,5
        fdb     524
        fcb     0,0,0,0,0,9
        fdb     525
        fcb     5,15
        fdb     526
        fcb     0,0,0,0,0,11
        fdb     527
        fcb     8,6
        fdb     528
        fcb     0,3,4,1,0,0
        fdb     529
        fcb     1,13
        fdb     530
        fcb     0,3,0,1,0,0
        fdb     531
        fcb     1,7
        fdb     532
        fcb     0,0,3,4,0,0
        fdb     533
        fcb     2,8
        fdb     534
        fcb     0,0,6,3,0,0
        fdb     535
        fcb     2,9
        fdb     536
        fcb     0,5,0,1,0,0
        fdb     537
        fcb     2,10
        fdb     538
        fcb     0,10,0,6,0,0
        fdb     539
        fcb     4,14
        fdb     540
        fcb     0,0,0,8,0,0
        fdb     541
        fcb     5,11
        fdb     542
        fcb     0,0,8,0,0,0
        fdb     543
        fcb     3,12
        fdb     544
M_GIANT_RAT      equ     0
M_VAMPIRE_BAT    equ     1
M_SKELETON       equ     2
M_ZOMBIE         equ     3
M_CRYPT_SPIDER   equ     4
M_GHOUL          equ     5
M_SKELETON_WARRIOR equ     6
M_GIANT_CENTIPEDE equ     7
M_SHADOW         equ     8
M_BONE_HOUND     equ     9
M_POLTERGEIST    equ     10
M_GIANT_FROG     equ     11
M_GIANT_LEECH    equ     12
M_DROWNED_ONE    equ     13
M_WATER_SNAKE    equ     14
M_SCALED_LURKER  equ     15
M_GOBLIN         equ     16
M_GOBLIN_ARCHER  equ     17
M_HOBGOBLIN      equ     18
M_WORG           equ     19
M_GOBLIN_SHAMAN  equ     20
M_BUGBEAR        equ     21
M_GARGOYLE       equ     22
M_RUST_BEETLE    equ     23
M_CAVE_TROLL     equ     24
M_DEEP_DWARF     equ     25
M_ANIMATED_ARMOR equ     26
M_SPORE_FOLK     equ     27
M_VIOLET_CREEPER equ     28
M_HOOK_HORROR    equ     29
M_PHASE_SPIDER   equ     30
M_MOUTH_MASS     equ     31
M_WIGHT          equ     32
M_WRAITH         equ     33
M_MUMMY          equ     34
M_DEATH_SQUIRE   equ     35
M_SPECTER        equ     36
M_FIRE_BEETLE    equ     37
M_SALAMANDER     equ     38
M_HELL_HOUND     equ     39
M_MAGMA_MEPHIT   equ     40
M_FIRE_ELEMENTAL equ     41
M_DOPPELGANGER   equ     42
M_MIRROR_SHADE   equ     43
M_GLASS_GOLEM    equ     44
M_THOUGHT_EATER  equ     45
M_MIMIC          equ     46
M_IMP            equ     47
M_BONE_FIEND     equ     48
M_CARRION_FIEND  equ     49
M_HOLLOW_KNIGHT  equ     50
M_HORNED_FIEND   equ     51
M_SEXTON         equ     52
M_BONE_WARDEN    equ     53
M_DROWNED_ABBOT  equ     54
M_SKARG_THE_GOBLIN_KING equ     55
M_IRON_SENTINEL  equ     56
M_MOTHER_SPORE   equ     57
M_SER_CORVANE    equ     58
M_VHARZUL_THE_ASHEN_WYRM equ     59
M_BROTHER_WENDEL equ     60
M_MALDREK_THE_HOLLOW_KING equ     61
M_REFLECTION     equ     62
MF_UNDEAD        equ     1
MF_DEMON         equ     2
MF_BEAST         equ     4
MF_GIANT         equ     8
MF_FIRE          equ     16
MF_MINDLESS      equ     32
MF_BOSS          equ     64
MF_GHOST         equ     128
SA_NONE          equ     0
SA_POISON        equ     1
SA_PARALYZE      equ     2
SA_DRAIN         equ     3
SA_BREATH        equ     4
SA_REGEN         equ     5
SA_SPELL         equ     6
SA_STEAL         equ     7
MO_NAME          equ     0
MO_PLUR          equ     2
MO_DESC          equ     4
MO_TIER          equ     6
MO_HD            equ     7
MO_AC            equ     8
MO_ATK           equ     9
MO_DN            equ     10
MO_DS            equ     11
MO_DP            equ     12
MO_N             equ     13
MO_FLAGS         equ     14
MO_SA            equ     15
MO_XP            equ     16
MO_TC            equ     18
MO_BOSSHP        equ     19
MO_GROUP         equ     21
MO_ART           equ     22
MO_SIZE          equ     23
MONTAB
        fdb     314,315,316
        fcb     1,1,11,2,1,4,0,1,4,0
        fdb     8
        fcb     0
        fdb     0
        fcb     19,1
        fdb     317,318,319
        fcb     1,1,13,2,1,4,0,1,4,0
        fdb     8
        fcb     0
        fdb     0
        fcb     18,1
        fdb     320,321,322
        fcb     1,1,13,2,1,4,0,1,33,0
        fdb     12
        fcb     1
        fdb     0
        fcb     18,1
        fdb     323,324,325
        fcb     1,1,10,2,1,4,0,1,33,0
        fdb     12
        fcb     1
        fdb     0
        fcb     18,1
        fdb     326,327,328
        fcb     1,1,12,2,1,4,0,1,4,1
        fdb     12
        fcb     1
        fdb     0
        fcb     17,1
        fdb     329,330,331
        fcb     1,2,12,3,1,6,0,1,1,2
        fdb     16
        fcb     2
        fdb     0
        fcb     17,1
        fdb     332,333,334
        fcb     2,2,15,3,1,6,0,1,33,0
        fdb     17
        fcb     2
        fdb     0
        fcb     18,1
        fdb     335,336,337
        fcb     2,1,13,3,1,6,0,1,4,1
        fdb     12
        fcb     0
        fdb     0
        fcb     18,1
        fdb     338,339,340
        fcb     2,3,12,4,1,8,0,1,1,3
        fdb     22
        fcb     1
        fdb     0
        fcb     17,1
        fdb     341,342,343
        fcb     2,2,13,3,1,6,0,1,37,0
        fdb     17
        fcb     0
        fdb     0
        fcb     19,1
        fdb     344,345,346
        fcb     2,2,14,3,1,6,0,1,1,0
        fdb     17
        fcb     1
        fdb     0
        fcb     17,1
        fdb     347,348,349
        fcb     3,2,11,3,1,6,0,1,4,0
        fdb     17
        fcb     0
        fdb     0
        fcb     19,1
        fdb     350,351,352
        fcb     3,2,11,3,1,6,0,1,4,3
        fdb     17
        fcb     0
        fdb     0
        fcb     18,1
        fdb     353,354,355
        fcb     3,3,12,3,1,8,0,1,33,0
        fdb     24
        fcb     2
        fdb     0
        fcb     19,1
        fdb     356,357,358
        fcb     3,3,13,3,1,8,0,1,4,1
        fdb     24
        fcb     0
        fdb     0
        fcb     18,1
        fdb     359,360,361
        fcb     3,3,14,3,1,8,0,1,0,0
        fdb     24
        fcb     3
        fdb     0
        fcb     18,1
        fdb     362,363,364
        fcb     4,3,14,4,1,8,0,1,0,7
        fdb     24
        fcb     2
        fdb     0
        fcb     36,1
        fdb     365,366,367
        fcb     4,3,13,4,1,8,0,1,0,0
        fdb     24
        fcb     2
        fdb     0
        fcb     35,1
        fdb     368,369,370
        fcb     4,4,16,4,1,10,0,1,0,0
        fdb     34
        fcb     3
        fdb     0
        fcb     18,1
        fdb     371,372,373
        fcb     4,4,13,5,2,4,1,1,4,0
        fdb     45
        fcb     0
        fdb     0
        fcb     18,1
        fdb     374,375,376
        fcb     4,4,13,4,1,10,0,1,0,6
        fdb     34
        fcb     4
        fdb     0
        fcb     17,1
        fdb     377,378,379
        fcb     4,5,14,5,2,6,0,1,8,0
        fdb     55
        fcb     3
        fdb     0
        fcb     17,1
        fdb     380,381,382
        fcb     5,5,17,5,1,6,0,2,0,0
        fdb     49
        fcb     2
        fdb     0
        fcb     18,1
        fdb     383,384,385
        fcb     5,5,17,5,2,4,1,1,4,0
        fdb     49
        fcb     0
        fdb     0
        fcb     18,1
        fdb     386,387,388
        fcb     5,6,14,6,2,6,1,1,8,5
        fdb     78
        fcb     3
        fdb     0
        fcb     17,1
        fdb     389,390,391
        fcb     5,5,17,6,2,6,0,1,0,0
        fdb     63
        fcb     4
        fdb     0
        fcb     18,1
        fdb     392,393,394
        fcb     5,5,18,5,2,4,1,1,32,0
        fdb     49
        fcb     2
        fdb     0
        fcb     18,1
        fdb     395,395,396
        fcb     6,5,13,6,2,4,1,1,0,2
        fdb     48
        fcb     2
        fdb     0
        fcb     35,1
        fdb     397,398,399
        fcb     6,6,13,6,1,8,0,2,32,3
        fdb     69
        fcb     0
        fdb     0
        fcb     18,1
        fdb     400,401,402
        fcb     6,7,15,7,1,10,0,2,4,0
        fdb     111
        fcb     2
        fdb     0
        fcb     18,1
        fdb     403,404,405
        fcb     6,6,15,7,2,6,1,1,4,1
        fdb     90
        fcb     2
        fdb     0
        fcb     17,1
        fdb     406,407,408
        fcb     6,6,12,7,1,8,0,2,32,0
        fdb     90
        fcb     1
        fdb     0
        fcb     17,1
        fdb     409,410,411
        fcb     7,6,16,7,1,10,2,1,1,3
        fdb     98
        fcb     4
        fdb     0
        fcb     19,1
        fdb     412,413,414
        fcb     7,7,16,8,2,8,0,1,129,3
        fdb     128
        fcb     3
        fdb     0
        fcb     18,1
        fdb     415,416,417
        fcb     7,8,17,8,2,8,1,1,1,0
        fdb     157
        fcb     5
        fdb     0
        fcb     17,1
        fdb     418,419,420
        fcb     7,7,18,8,2,8,0,1,1,0
        fdb     128
        fcb     4
        fdb     0
        fcb     18,1
        fdb     421,422,423
        fcb     7,7,16,8,2,8,0,1,129,3
        fdb     128
        fcb     3
        fdb     0
        fcb     17,1
        fdb     424,425,426
        fcb     8,6,17,7,2,6,0,1,20,0
        fdb     98
        fcb     0
        fdb     0
        fcb     35,1
        fdb     427,428,429
        fcb     8,8,18,8,2,8,1,1,16,0
        fdb     182
        fcb     4
        fdb     0
        fcb     18,1
        fdb     430,431,432
        fcb     8,7,17,7,2,6,1,1,20,4
        fdb     140
        fcb     1
        fdb     0
        fcb     18,1
        fdb     433,434,435
        fcb     8,6,17,7,2,6,0,1,16,4
        fdb     98
        fcb     2
        fdb     0
        fcb     18,1
        fdb     436,437,438
        fcb     8,9,17,8,2,8,2,1,48,0
        fdb     224
        fcb     0
        fdb     0
        fcb     17,1
        fdb     439,440,441
        fcb     9,8,18,8,2,8,0,1,0,0
        fdb     198
        fcb     4
        fdb     0
        fcb     18,1
        fdb     442,443,444
        fcb     9,9,18,9,2,8,2,1,129,3
        fdb     258
        fcb     3
        fdb     0
        fcb     18,1
        fdb     445,446,447
        fcb     9,9,19,9,2,10,1,1,32,0
        fdb     317
        fcb     2
        fdb     0
        fcb     17,1
        fdb     448,449,450
        fcb     9,9,17,9,2,8,2,1,0,6
        fdb     258
        fcb     5
        fdb     0
        fcb     17,1
        fdb     451,452,453
        fcb     9,9,18,9,2,8,2,1,32,0
        fdb     258
        fcb     5
        fdb     0
        fcb     17,1
        fdb     454,455,456
        fcb     10,8,21,9,2,6,1,1,2,1
        fdb     197
        fcb     3
        fdb     0
        fcb     18,1
        fdb     457,458,459
        fcb     10,10,20,10,2,8,2,1,2,1
        fdb     366
        fcb     4
        fdb     0
        fcb     17,1
        fdb     460,461,462
        fcb     10,10,19,10,2,6,0,2,2,0
        fdb     366
        fcb     3
        fdb     0
        fcb     18,1
        fdb     463,464,465
        fcb     10,10,21,10,2,8,2,1,1,3
        fdb     366
        fcb     5
        fdb     0
        fcb     18,1
        fdb     466,467,468
        fcb     10,10,20,10,2,10,2,1,10,4
        fdb     451
        fcb     4
        fdb     0
        fcb     17,1
        fdb     469,470,471
        fcb     1,4,13,4,1,8,0,1,65,2
        fdb     60
        fcb     6
        fdb     23
        fcb     17,1
        fdb     472,473,474
        fcb     2,5,14,5,2,4,1,1,97,0
        fdb     90
        fcb     6
        fdb     34
        fcb     17,1
        fdb     475,476,477
        fcb     3,6,15,6,2,6,0,1,65,3
        fdb     135
        fcb     6
        fdb     46
        fcb     17,1
        fdb     478,479,480
        fcb     4,7,16,7,1,10,0,2,64,0
        fdb     202
        fcb     6
        fdb     60
        fcb     17,0
        fdb     481,482,483
        fcb     5,8,17,8,1,10,0,2,96,0
        fdb     304
        fcb     6
        fdb     76
        fcb     17,1
        fdb     484,485,486
        fcb     6,9,18,9,1,12,0,2,96,1
        fdb     456
        fcb     6
        fdb     94
        fcb     17,1
        fdb     487,488,489
        fcb     7,10,19,10,2,6,0,2,65,3
        fdb     683
        fcb     6
        fdb     114
        fcb     17,0
        fdb     490,491,492
        fcb     8,11,20,11,2,6,1,2,80,4
        fdb     1025
        fcb     6
        fdb     136
        fcb     17,0
        fdb     493,494,495
        fcb     9,12,21,12,2,8,0,2,64,6
        fdb     1538
        fcb     6
        fdb     159
        fcb     17,0
        fdb     496,497,498
        fcb     10,13,22,13,2,8,0,2,65,3
        fdb     2307
        fcb     6
        fdb     184
        fcb     17,0
        fdb     499,500,501
        fcb     9,10,10,0,1,8,0,1,64,0
        fdb     900
        fcb     5
        fdb     1
        fcb     17,2
IC_WEAPON        equ     0
IC_ARMOR         equ     1
IC_SHIELD        equ     2
IC_RING          equ     3
IC_AMULET        equ     4
IC_POTION        equ     5
IC_SCROLL        equ     6
IC_WAND          equ     7
IC_GEM           equ     8
IC_ART           equ     9
IC_FOOD          equ     10
IC_KEY           equ     11
IC_QUEST         equ     12
IC_MISC          equ     13
EF_NONE          equ     0
EF_HEAL          equ     1
EF_GHEAL         equ     2
EF_PSTR          equ     3
EF_HERO          equ     4
EF_SPEED         equ     5
EF_INVIS         equ     6
EF_ANTIDOTE      equ     7
EF_RESTORE       equ     8
EF_PFIRE         equ     9
EF_HOLYW         equ     10
EF_SFIRE         equ     11
EF_SLIGHT        equ     12
EF_MAP           equ     13
EF_STELE         equ     14
EF_SPROT         equ     15
EF_STURN         equ     16
EF_WMISS         equ     17
EF_WFROST        equ     18
EF_WSLEEP        equ     19
EF_WLIGHT        equ     20
EF_PROT          equ     21
EF_REGEN         equ     22
EF_RSTR          equ     23
EF_FIREW         equ     24
EF_WIZ           equ     25
EF_HEALTH        equ     26
EF_WARD          equ     27
EF_INSIGHT       equ     28
EF_RATION        equ     29
EF_PAGE          equ     30
EF_BELL          equ     31
EF_KEY           equ     32
EF_QUEST         equ     33
WK_LIGHT         equ     1
WK_BLADE         equ     2
WK_BLUNT         equ     4
WK_HEAVY         equ     8
WK_BOW           equ     16
WK_STAFF         equ     32
IF_TWO           equ     1
IF_MISSILE       equ     2
EGO_FLAMING      equ     1
EGO_FROST        equ     2
EGO_HOLY         equ     3
EGO_VENOM        equ     4
EGO_VAMPIRIC     equ     5
NEGOW            equ     6
NEGOA            equ     2
IT_NAME          equ     0
IT_CLASS         equ     2
IT_DN            equ     3
IT_KIND          equ     3
IT_DS            equ     4
IT_DP            equ     5
IT_WK            equ     6
IT_FLAGS         equ     7
IT_AC            equ     8
IT_DEXCAP        equ     9
IT_VAL           equ     10
IT_TIER          equ     12
IT_EFF           equ     13
IT_DESC          equ     14
IT_SIZE          equ     16
I_DAGGER         equ     1
I_QUARTERSTAFF   equ     2
I_SHORT_SWORD    equ     3
I_MACE           equ     4
I_LONGSWORD      equ     5
I_BATTLE_AXE     equ     6
I_WAR_HAMMER     equ     7
I_FLAIL          equ     8
I_SPEAR          equ     9
I_BROADSWORD     equ     10
I_MORNING_STAR   equ     11
I_GREATSWORD     equ     12
I_GREATAXE       equ     13
I_SLING          equ     14
I_SHORT_BOW      equ     15
I_LONG_BOW       equ     16
I_CROSSBOW       equ     17
I_PADDED_ARMOR   equ     18
I_LEATHER_ARMOR  equ     19
I_STUDDED_LEATHER equ     20
I_CHAIN_SHIRT    equ     21
I_SCALE_MAIL     equ     22
I_CHAIN_MAIL     equ     23
I_BANDED_MAIL    equ     24
I_PLATE_ARMOR    equ     25
I_ROBE           equ     26
I_BUCKLER        equ     27
I_SHIELD         equ     28
I_TOWER_SHIELD   equ     29
I_RING_OF_PROTECTION equ     30
I_RING_OF_REGENERATION equ     31
I_RING_OF_STRENGTH equ     32
I_RING_OF_FIRE_WARDING equ     33
I_RING_OF_WIZARDRY equ     34
I_AMULET_OF_HEALTH equ     35
I_AMULET_OF_WARDING equ     36
I_AMULET_OF_INSIGHT equ     37
I_POTION_OF_HEALING equ     38
I_POTION_OF_GREATER_HEALING equ     39
I_POTION_OF_STRENGTH equ     40
I_POTION_OF_HEROISM equ     41
I_POTION_OF_SPEED equ     42
I_POTION_OF_INVISIBILITY equ     43
I_ANTIDOTE       equ     44
I_POTION_OF_RESTORATION equ     45
I_POTION_OF_FIRE_WARDING equ     46
I_HOLY_WATER     equ     47
I_SCROLL_OF_FIREBALL equ     48
I_SCROLL_OF_LIGHTNING equ     49
I_SCROLL_OF_MAPPING equ     50
I_SCROLL_OF_TELEPORT equ     51
I_SCROLL_OF_PROTECTION equ     52
I_SCROLL_OF_TURNING equ     53
I_WAND_OF_MISSILES equ     54
I_WAND_OF_FROST  equ     55
I_WAND_OF_SLEEP  equ     56
I_WAND_OF_LIGHTNING equ     57
I_RATION         equ     58
I_QUARTZ         equ     59
I_AGATE          equ     60
I_MOONSTONE      equ     61
I_TIGER_EYE      equ     62
I_GARNET         equ     63
I_AMETHYST       equ     64
I_PEARL          equ     65
I_JADE           equ     66
I_TOPAZ          equ     67
I_AQUAMARINE     equ     68
I_BLACK_PEARL    equ     69
I_EMERALD        equ     70
I_SAPPHIRE       equ     71
I_FIRE_OPAL      equ     72
I_RUBY           equ     73
I_DIAMOND        equ     74
I_STAR_SAPPHIRE  equ     75
I_SILVER_COMB    equ     76
I_CARVED_IVORY   equ     77
I_BRASS_CENSER   equ     78
I_SILVER_CHALICE equ     79
I_GOLD_BROOCH    equ     80
I_ENAMEL_ICON    equ     81
I_JEWELLED_GOBLET equ     82
I_GOLDEN_IDOL    equ     83
I_DWARF_KING_MASK equ     84
I_CORONET        equ     85
I_SCEPTRE_OF_KARTH equ     86
I_DIARY_PAGE     equ     87
I_SEXTON_S_KEY   equ     88
I_BONE_KEY       equ     89
I_SLUICE_KEY     equ     90
I_CAGE_KEY       equ     91
I_RUNE_KEY       equ     92
I_SPORE_KEY      equ     93
I_GOLDEN_KEY     equ     94
I_IRON_KEY       equ     95
I_SILVER_KEY     equ     96
I_KEY_OF_THE_LAST_SEAL equ     97
I_BRONZE_CROWN   equ     98
I_SILVER_TONGUE  equ     99
I_IRON_YOKE      equ     100
I_SANCTUM_BELL   equ     101
I_RUNE_OF_MAKING equ     102
I_TAMSIN_S_LOCKET equ     103
I_CLASSGIFT      equ     104
I_GEM0           equ     59
I_ART0           equ     76
ITEMTAB
        fcb     0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
        fdb     193
        fcb     0,1,4,0,1,0,0,9
        fdb     4
        fcb     1,0
        fdb     0
        fdb     194
        fcb     0,1,6,0,32,1,0,9
        fdb     2
        fcb     1,0
        fdb     0
        fdb     195
        fcb     0,1,6,0,3,0,0,9
        fdb     10
        fcb     1,0
        fdb     0
        fdb     196
        fcb     0,1,6,1,4,0,0,9
        fdb     8
        fcb     1,0
        fdb     0
        fdb     197
        fcb     0,1,8,0,2,0,0,9
        fdb     15
        fcb     1,0
        fdb     0
        fdb     198
        fcb     0,1,8,1,8,0,0,9
        fdb     12
        fcb     2,0
        fdb     0
        fdb     199
        fcb     0,1,8,0,4,0,0,9
        fdb     12
        fcb     1,0
        fdb     0
        fdb     200
        fcb     0,1,8,1,4,0,0,9
        fdb     14
        fcb     2,0
        fdb     0
        fdb     201
        fcb     0,1,8,0,8,0,0,9
        fdb     6
        fcb     1,0
        fdb     0
        fdb     202
        fcb     0,2,4,1,2,0,0,9
        fdb     20
        fcb     2,0
        fdb     0
        fdb     203
        fcb     0,2,4,1,4,0,0,9
        fdb     16
        fcb     2,0
        fdb     0
        fdb     204
        fcb     0,2,6,0,8,1,0,9
        fdb     40
        fcb     3,0
        fdb     0
        fdb     205
        fcb     0,1,12,1,8,1,0,9
        fdb     35
        fcb     3,0
        fdb     0
        fdb     206
        fcb     0,1,4,0,33,2,0,9
        fdb     2
        fcb     1,0
        fdb     0
        fdb     207
        fcb     0,1,6,0,16,3,0,9
        fdb     25
        fcb     1,0
        fdb     0
        fdb     208
        fcb     0,1,8,0,16,3,0,9
        fdb     60
        fcb     2,0
        fdb     0
        fdb     209
        fcb     0,1,10,0,16,3,0,9
        fdb     50
        fcb     2,0
        fdb     0
        fdb     210
        fcb     1,1,0,0,0,0,1,9
        fdb     5
        fcb     1,0
        fdb     0
        fdb     211
        fcb     1,1,0,0,0,0,2,9
        fdb     10
        fcb     1,0
        fdb     0
        fdb     212
        fcb     1,1,0,0,0,0,3,9
        fdb     45
        fcb     2,0
        fdb     0
        fdb     213
        fcb     1,2,0,0,0,0,4,2
        fdb     100
        fcb     2,0
        fdb     0
        fdb     214
        fcb     1,2,0,0,0,0,5,2
        fdb     150
        fcb     3,0
        fdb     0
        fdb     215
        fcb     1,3,0,0,0,0,6,0
        fdb     150
        fcb     3,0
        fdb     0
        fdb     216
        fcb     1,3,0,0,0,0,7,0
        fdb     250
        fcb     4,0
        fdb     0
        fdb     217
        fcb     1,3,0,0,0,0,8,0
        fdb     600
        fcb     5,0
        fdb     0
        fdb     218
        fcb     1,0,0,0,0,0,0,9
        fdb     1
        fcb     1,0
        fdb     0
        fdb     219
        fcb     2,0,0,0,0,0,1,9
        fdb     5
        fcb     1,0
        fdb     0
        fdb     220
        fcb     2,0,0,0,0,0,2,9
        fdb     10
        fcb     1,0
        fdb     0
        fdb     221
        fcb     2,0,0,0,0,0,3,9
        fdb     30
        fcb     3,0
        fdb     0
        fdb     222
        fcb     3,0,0,0,0,0,0,9
        fdb     500
        fcb     2,21
        fdb     0
        fdb     223
        fcb     3,0,0,0,0,0,0,9
        fdb     2500
        fcb     6,22
        fdb     0
        fdb     224
        fcb     3,0,0,0,0,0,0,9
        fdb     1000
        fcb     4,23
        fdb     0
        fdb     225
        fcb     3,0,0,0,0,0,0,9
        fdb     800
        fcb     5,24
        fdb     0
        fdb     226
        fcb     3,0,0,0,0,0,0,9
        fdb     1500
        fcb     4,25
        fdb     0
        fdb     227
        fcb     4,0,0,0,0,0,0,9
        fdb     1500
        fcb     4,26
        fdb     0
        fdb     228
        fcb     4,0,0,0,0,0,0,9
        fdb     1200
        fcb     3,27
        fdb     0
        fdb     229
        fcb     4,0,0,0,0,0,0,9
        fdb     1200
        fcb     3,28
        fdb     0
        fdb     230
        fcb     5,0,0,0,0,0,0,9
        fdb     50
        fcb     1,1
        fdb     0
        fdb     231
        fcb     5,0,0,0,0,0,0,9
        fdb     200
        fcb     5,2
        fdb     0
        fdb     232
        fcb     5,0,0,0,0,0,0,9
        fdb     80
        fcb     2,3
        fdb     0
        fdb     233
        fcb     5,0,0,0,0,0,0,9
        fdb     100
        fcb     3,4
        fdb     0
        fdb     234
        fcb     5,0,0,0,0,0,0,9
        fdb     200
        fcb     5,5
        fdb     0
        fdb     235
        fcb     5,0,0,0,0,0,0,9
        fdb     150
        fcb     3,6
        fdb     0
        fdb     236
        fcb     5,0,0,0,0,0,0,9
        fdb     25
        fcb     1,7
        fdb     0
        fdb     237
        fcb     5,0,0,0,0,0,0,9
        fdb     250
        fcb     5,8
        fdb     0
        fdb     238
        fcb     5,0,0,0,0,0,0,9
        fdb     120
        fcb     6,9
        fdb     0
        fdb     239
        fcb     5,0,0,0,0,0,0,9
        fdb     30
        fcb     1,10
        fdb     0
        fdb     240
        fcb     6,0,0,0,0,0,0,9
        fdb     300
        fcb     3,11
        fdb     0
        fdb     241
        fcb     6,0,0,0,0,0,0,9
        fdb     300
        fcb     4,12
        fdb     0
        fdb     242
        fcb     6,0,0,0,0,0,0,9
        fdb     80
        fcb     1,13
        fdb     0
        fdb     243
        fcb     6,0,0,0,0,0,0,9
        fdb     200
        fcb     2,14
        fdb     0
        fdb     244
        fcb     6,0,0,0,0,0,0,9
        fdb     150
        fcb     2,15
        fdb     0
        fdb     245
        fcb     6,0,0,0,0,0,0,9
        fdb     150
        fcb     2,16
        fdb     0
        fdb     246
        fcb     7,6,10,0,0,0,0,9
        fdb     600
        fcb     2,17
        fdb     0
        fdb     247
        fcb     7,4,7,0,0,0,0,9
        fdb     1200
        fcb     5,18
        fdb     0
        fdb     248
        fcb     7,4,8,0,0,0,0,9
        fdb     800
        fcb     3,19
        fdb     0
        fdb     249
        fcb     7,4,7,0,0,0,0,9
        fdb     1500
        fcb     7,20
        fdb     0
        fdb     250
        fcb     10,0,0,0,0,0,0,9
        fdb     5
        fcb     1,29
        fdb     0
        fdb     251
        fcb     8,0,0,0,0,0,0,9
        fdb     10
        fcb     1,0
        fdb     0
        fdb     252
        fcb     8,0,0,0,0,0,0,9
        fdb     15
        fcb     1,0
        fdb     0
        fdb     253
        fcb     8,0,0,0,0,0,0,9
        fdb     25
        fcb     1,0
        fdb     0
        fdb     254
        fcb     8,0,0,0,0,0,0,9
        fdb     30
        fcb     1,0
        fdb     0
        fdb     255
        fcb     8,0,0,0,0,0,0,9
        fdb     60
        fcb     1,0
        fdb     0
        fdb     256
        fcb     8,0,0,0,0,0,0,9
        fdb     80
        fcb     1,0
        fdb     0
        fdb     257
        fcb     8,0,0,0,0,0,0,9
        fdb     100
        fcb     1,0
        fdb     0
        fdb     258
        fcb     8,0,0,0,0,0,0,9
        fdb     120
        fcb     1,0
        fdb     0
        fdb     259
        fcb     8,0,0,0,0,0,0,9
        fdb     200
        fcb     1,0
        fdb     0
        fdb     260
        fcb     8,0,0,0,0,0,0,9
        fdb     250
        fcb     1,0
        fdb     0
        fdb     261
        fcb     8,0,0,0,0,0,0,9
        fdb     400
        fcb     1,0
        fdb     0
        fdb     262
        fcb     8,0,0,0,0,0,0,9
        fdb     700
        fcb     1,0
        fdb     0
        fdb     263
        fcb     8,0,0,0,0,0,0,9
        fdb     900
        fcb     1,0
        fdb     0
        fdb     264
        fcb     8,0,0,0,0,0,0,9
        fdb     1100
        fcb     1,0
        fdb     0
        fdb     265
        fcb     8,0,0,0,0,0,0,9
        fdb     1500
        fcb     1,0
        fdb     0
        fdb     266
        fcb     8,0,0,0,0,0,0,9
        fdb     2200
        fcb     1,0
        fdb     0
        fdb     267
        fcb     8,0,0,0,0,0,0,9
        fdb     3000
        fcb     1,0
        fdb     0
        fdb     268
        fcb     9,0,0,0,0,0,0,9
        fdb     25
        fcb     1,0
        fdb     0
        fdb     269
        fcb     9,0,0,0,0,0,0,9
        fdb     40
        fcb     1,0
        fdb     0
        fdb     270
        fcb     9,0,0,0,0,0,0,9
        fdb     30
        fcb     1,0
        fdb     0
        fdb     271
        fcb     9,0,0,0,0,0,0,9
        fdb     80
        fcb     1,0
        fdb     0
        fdb     272
        fcb     9,0,0,0,0,0,0,9
        fdb     120
        fcb     1,0
        fdb     0
        fdb     273
        fcb     9,0,0,0,0,0,0,9
        fdb     150
        fcb     1,0
        fdb     0
        fdb     274
        fcb     9,0,0,0,0,0,0,9
        fdb     300
        fcb     1,0
        fdb     0
        fdb     275
        fcb     9,0,0,0,0,0,0,9
        fdb     600
        fcb     1,0
        fdb     0
        fdb     276
        fcb     9,0,0,0,0,0,0,9
        fdb     900
        fcb     1,0
        fdb     0
        fdb     277
        fcb     9,0,0,0,0,0,0,9
        fdb     1500
        fcb     1,0
        fdb     0
        fdb     278
        fcb     9,0,0,0,0,0,0,9
        fdb     2500
        fcb     1,0
        fdb     0
        fdb     279
        fcb     12,0,0,0,0,0,0,9
        fdb     0
        fcb     99,30
        fdb     280
        fdb     281
        fcb     11,0,0,0,0,0,0,9
        fdb     0
        fcb     99,32
        fdb     282
        fdb     283
        fcb     11,0,0,0,0,0,0,9
        fdb     0
        fcb     99,32
        fdb     284
        fdb     285
        fcb     11,0,0,0,0,0,0,9
        fdb     0
        fcb     99,32
        fdb     286
        fdb     287
        fcb     11,0,0,0,0,0,0,9
        fdb     0
        fcb     99,32
        fdb     288
        fdb     289
        fcb     11,0,0,0,0,0,0,9
        fdb     0
        fcb     99,32
        fdb     290
        fdb     291
        fcb     11,0,0,0,0,0,0,9
        fdb     0
        fcb     99,32
        fdb     292
        fdb     293
        fcb     11,0,0,0,0,0,0,9
        fdb     0
        fcb     99,32
        fdb     294
        fdb     295
        fcb     11,0,0,0,0,0,0,9
        fdb     0
        fcb     99,32
        fdb     296
        fdb     297
        fcb     11,0,0,0,0,0,0,9
        fdb     0
        fcb     99,32
        fdb     298
        fdb     299
        fcb     11,0,0,0,0,0,0,9
        fdb     0
        fcb     99,32
        fdb     300
        fdb     301
        fcb     12,0,0,0,0,0,0,9
        fdb     0
        fcb     99,33
        fdb     302
        fdb     303
        fcb     12,0,0,0,0,0,0,9
        fdb     0
        fcb     99,33
        fdb     304
        fdb     305
        fcb     12,0,0,0,0,0,0,9
        fdb     0
        fcb     99,33
        fdb     306
        fdb     307
        fcb     12,0,0,0,0,0,0,9
        fdb     0
        fcb     99,31
        fdb     308
        fdb     309
        fcb     12,0,0,0,0,0,0,9
        fdb     0
        fcb     99,33
        fdb     310
        fdb     311
        fcb     4,0,0,0,0,0,0,9
        fdb     0
        fcb     99,27
        fdb     312
        fdb     313
        fcb     13,0,0,0,0,0,0,9
        fdb     0
        fcb     99,0
        fdb     0
LK_POTION        equ     0
LK_SCROLL        equ     1
LK_RATION        equ     2
LK_GEM           equ     3
LK_ART           equ     4
LK_WEAPON        equ     5
LK_ARMOR         equ     6
LK_JEWEL         equ     7
LK_WAND          equ     8
LOOTODDS
        fcb     28,40,54,70,76,86,93,97,255
TCCHANCE
        fcb     0,20,35,50,65,80,100
LOOTLISTS
        fdb     LL_POTION,LL_SCROLL,0,0,0,LL_WEAPON,LL_ARMOR,LL_JEWEL
        fdb     LL_WAND
LL_POTION
        fcb     38,1,39,5,40,2,41,3,42,5,43,3,44,1,45,5
        fcb     46,6,47,1,255
LL_SCROLL
        fcb     48,3,49,4,50,1,51,2,52,2,53,2,255
LL_WEAPON
        fcb     1,1,2,1,3,1,4,1,5,1,6,2,7,1,8,2
        fcb     9,1,10,2,11,2,12,3,13,3,14,1,15,1,16,2
        fcb     17,2,255
LL_ARMOR
        fcb     18,1,19,1,20,2,21,2,22,3,23,3,24,4,25,5
        fcb     27,1,28,1,29,3,255
LL_JEWEL
        fcb     30,2,31,6,32,4,33,5,34,4,35,4,36,3,37,3
        fcb     255
LL_WAND
        fcb     54,2,55,5,56,3,57,7,255
GEMTOP
        fcb     3,4,6,8,9,11,13,14,16,17,17
ARTTOP
        fcb     3,4,5,6,7,8,9,10,11,11,11
EGOW
        fdb     0,559,560,561,562,563
EGOA
        fdb     0,564
SHOPTAB
        fdb     SHOP0,SHOP1,SHOP2
SHOP0
        fcb     38,0,50
        fcb     47,0,30
        fcb     58,0,5
        fcb     44,0,25
        fcb     50,0,80
        fcb     51,0,200
        fcb     41,0,100
        fcb     0
SHOP1
        fcb     38,0,50
        fcb     39,0,200
        fcb     45,0,250
        fcb     58,0,5
        fcb     47,0,30
        fcb     50,0,80
        fcb     51,0,200
        fcb     40,0,80
        fcb     0
SHOP2
        fcb     38,0,50
        fcb     39,0,200
        fcb     45,0,250
        fcb     46,0,120
        fcb     47,0,30
        fcb     51,0,200
        fcb     52,0,150
        fcb     42,0,200
        fcb     0
GIFTTAB
        fcb     10,2,0,0
        fcb     5,49,0,0
        fcb     16,1,0,0
        fcb     11,2,0,0
        fcb     3,2,0,0
        fcb     34,0,0,0
        fcb     24,1,0,0
        fcb     24,1,0,0
        fcb     22,1,0,0
        fcb     22,1,0,0
        fcb     20,2,0,0
        fcb     30,2,0,0
        fcb     12,19,0,0
        fcb     5,51,0,0
        fcb     16,35,0,0
        fcb     4,51,0,0
        fcb     3,83,0,0
        fcb     57,0,8,0
XPTAB
        fdb     0,70,170,600,1300,2300,3700,5800
        fdb     8800,12800,18500,27000
MAXLEV           equ     12
VB_N             equ     1
VB_S             equ     2
VB_E             equ     3
VB_W             equ     4
VB_U             equ     5
VB_D             equ     6
VB_LOOK          equ     7
VB_EXAMINE       equ     8
VB_GET           equ     9
VB_DROP          equ     10
VB_INV           equ     11
VB_EQUIP         equ     12
VB_REMOVE        equ     13
VB_USE           equ     14
VB_DRINK         equ     15
VB_EAT           equ     16
VB_READ          equ     17
VB_CAST          equ     18
VB_ATTACK        equ     19
VB_FLEE          equ     20
VB_SEARCH        equ     21
VB_OPEN          equ     22
VB_UNLOCK        equ     23
VB_PICK          equ     24
VB_BASH          equ     25
VB_TALK          equ     26
VB_BUY           equ     27
VB_SELL          equ     28
VB_LIST          equ     29
VB_REST          equ     30
VB_MAP           equ     31
VB_CHAR          equ     32
VB_SAVE          equ     33
VB_RESTORE       equ     34
VB_HELP          equ     35
VB_QUIT          equ     36
VB_PRAY          equ     37
VB_PULL          equ     38
VB_RING          equ     39
VB_SAY           equ     40
VB_FORGE         equ     41
VB_RIDE          equ     42
VB_RALLY         equ     43
VB_SMITE         equ     44
VB_LAY           equ     45
VB_TURN          equ     46
VB_CASE          equ     47
VB_SCORE         equ     48
VB_THROW         equ     49
VB_GO            equ     50
VB_FIRST         equ     60
VB_ENTER         equ     61
VB_KILL          equ     62
VERBTAB
        fcb     1,78,1
        fcb     5,78,79,82,84,72,1
        fcb     1,83,2
        fcb     5,83,79,85,84,72,2
        fcb     1,69,3
        fcb     4,69,65,83,84,3
        fcb     1,87,4
        fcb     4,87,69,83,84,4
        fcb     1,85,5
        fcb     2,85,80,5
        fcb     6,65,83,67,69,78,68,5
        fcb     1,68,6
        fcb     4,68,79,87,78,6
        fcb     7,68,69,83,67,69,78,68,6
        fcb     1,76,7
        fcb     4,76,79,79,75,7
        fcb     1,88,8
        fcb     7,69,88,65,77,73,78,69,8
        fcb     7,73,78,83,80,69,67,84,8
        fcb     5,83,84,85,68,89,8
        fcb     3,71,69,84,9
        fcb     4,84,65,75,69,9
        fcb     4,71,82,65,66,9
        fcb     4,68,82,79,80,10
        fcb     5,76,69,65,86,69,10
        fcb     1,73,11
        fcb     3,73,78,86,11
        fcb     9,73,78,86,69,78,84,79,82,89,11
        fcb     4,80,65,67,75,11
        fcb     5,69,81,85,73,80,12
        fcb     5,87,73,69,76,68,12
        fcb     4,87,69,65,82,12
        fcb     4,72,79,76,68,12
        fcb     5,82,69,65,68,89,12
        fcb     6,82,69,77,79,86,69,13
        fcb     7,85,78,69,81,85,73,80,13
        fcb     7,85,78,87,73,69,76,68,13
        fcb     3,85,83,69,14
        fcb     5,65,80,80,76,89,14
        fcb     3,90,65,80,14
        fcb     5,68,82,73,78,75,15
        fcb     5,81,85,65,70,70,15
        fcb     3,69,65,84,16
        fcb     4,82,69,65,68,17
        fcb     4,67,65,83,84,18
        fcb     1,65,19
        fcb     6,65,84,84,65,67,75,19
        fcb     4,75,73,76,76,19
        fcb     5,70,73,71,72,84,19
        fcb     3,72,73,84,19
        fcb     6,83,84,82,73,75,69,19
        fcb     4,83,84,65,66,19
        fcb     4,70,76,69,69,20
        fcb     3,82,85,78,20
        fcb     6,69,83,67,65,80,69,20
        fcb     7,82,69,84,82,69,65,84,20
        fcb     6,83,69,65,82,67,72,21
        fcb     4,79,80,69,78,22
        fcb     6,85,78,76,79,67,75,23
        fcb     4,80,73,67,75,24
        fcb     4,66,65,83,72,25
        fcb     5,70,79,82,67,69,25
        fcb     5,66,82,69,65,75,25
        fcb     5,83,77,65,83,72,25
        fcb     4,75,73,67,75,25
        fcb     4,84,65,76,75,26
        fcb     5,83,80,69,65,75,26
        fcb     3,65,83,75,26
        fcb     5,71,82,69,69,84,26
        fcb     5,72,69,76,76,79,26
        fcb     3,66,85,89,27
        fcb     8,80,85,82,67,72,65,83,69,27
        fcb     4,83,69,76,76,28
        fcb     4,76,73,83,84,29
        fcb     5,87,65,82,69,83,29
        fcb     4,82,69,83,84,30
        fcb     5,83,76,69,69,80,30
        fcb     4,67,65,77,80,30
        fcb     1,77,31
        fcb     3,77,65,80,31
        fcb     1,67,32
        fcb     4,67,72,65,82,32
        fcb     9,67,72,65,82,65,67,84,69,82,32
        fcb     5,83,84,65,84,83,32
        fcb     5,83,72,69,69,84,32
        fcb     4,83,65,86,69,33
        fcb     7,82,69,83,84,79,82,69,34
        fcb     4,76,79,65,68,34
        fcb     1,72,35
        fcb     4,72,69,76,80,35
        fcb     1,63,35
        fcb     1,81,36
        fcb     4,81,85,73,84,36
        fcb     4,80,82,65,89,37
        fcb     5,75,78,69,69,76,37
        fcb     4,80,85,76,76,38
        fcb     4,80,85,83,72,38
        fcb     4,76,73,70,84,38
        fcb     5,82,65,73,83,69,38
        fcb     5,76,79,87,69,82,38
        fcb     4,82,73,78,71,39
        fcb     3,83,65,89,40
        fcb     5,83,72,79,85,84,40
        fcb     4,67,65,76,76,40
        fcb     5,70,79,82,71,69,41
        fcb     4,77,69,78,68,41
        fcb     6,82,69,80,65,73,82,41
        fcb     4,82,73,68,69,42
        fcb     5,82,65,76,76,89,43
        fcb     5,83,77,73,84,69,44
        fcb     3,76,65,89,45
        fcb     4,84,85,82,78,46
        fcb     4,67,65,83,69,47
        fcb     9,76,79,87,69,82,67,65,83,69,47
        fcb     5,83,67,79,82,69,48
        fcb     5,84,72,82,79,87,49
        fcb     4,72,85,82,76,49
        fcb     2,71,79,50
        fcb     4,87,65,76,75,50
        fcb     5,67,76,73,77,66,50
        fcb     5,69,78,84,69,82,50
        fcb     0
VERBJ
        fdb     v_move,v_move,v_move,v_move,v_move,v_move,v_look,v_exam
        fdb     v_get,v_drop,v_inv,v_equip,v_remove,v_use,v_use,v_use
        fdb     v_use,v_cast,v_attack,v_flee,v_search,v_open,v_unlock,v_pick
        fdb     v_bash,v_talk,v_buy,v_sell,v_list,v_rest,v_map,v_char
        fdb     v_save,v_restore,v_help,v_quit,v_pray,v_pull,v_ring,v_say
        fdb     v_forge,v_ride,v_rally,v_smite,v_lay,v_turn,v_case,v_score
        fdb     v_use,v_go
FL_BELLRUNG      equ     0
FL_TAMSIN_FREE   equ     1
FL_WENDEL_FREE   equ     2
FL_BELLMADE      equ     3
FL_ALDOUS_DEAD   equ     4
FL_ALDOUS_TOLD   equ     5
FL_SHRINE1       equ     6
FL_FALLEN1       equ     7
FL_BONEDOOR      equ     8
FL_TOMB2         equ     9
FL_SLUICE        equ     10
FL_LOOT4         equ     11
FL_IDOL4         equ     12
FL_DURGAN_DONE   equ     13
FL_KINGS5        equ     14
FL_QUIET6        equ     15
FL_POOL6         equ     16
FL_EXPL6         equ     17
FL_CHAP7         equ     18
FL_GALL7         equ     19
FL_LIB7          equ     20
FL_ISOLDE        equ     21
FL_MOULD8        equ     22
FL_PANE9         equ     23
FL_FOUNT9        equ     24
FL_MIRROR9       equ     25
FL_LASTSEAL      equ     26
FL_MONKS10       equ     27
DIRNAMES
        fdb     545,546,547,548,549,550
NUMWORDS
        fdb     44,0,551,552,553
STATNAME
        fdb     554,555,556,557,558
TRAPMSG
        fdb     565,566,567,568
DIARYSTR
        fdb     183,184,185,186,187,188,189,190
        fdb     191,192
BPEPAIRS
        fcb     101,32,115,32,116,104,105,110,100,32,32,97,101,114,116,32
        fcb     130,128,111,117,111,110,44,32,131,103,108,108,111,102,97,114
        fcb     110,132,32,115,114,111,32,136,46,32,114,101,104,97,101,110
        fcb     142,32,101,132,133,144,111,114,140,32,84,104,133,32,115,116
        fcb     105,116,121,32,101,129,111,119,105,129,65,32,116,111,121,137
        fcb     99,107,97,110,157,128,119,97,134,32,105,114,108,105,108,97
        fcb     101,108,119,105,101,97,111,108,44,154,111,109,32,98,119,104
        fcb     141,32,114,97,99,104,177,130,114,105,117,110,103,104,101,115
        fcb     105,108,32,102,89,137,108,111,138,128,149,97,131,32,98,101
        fcb     134,128,32,99,108,101,97,144,118,134,160,129,100,129,110,111
        fcb     115,46,32,104,105,135,146,109,146,119,145,116,101,46,138,32
        fcb     114,32,112,97,110,32,115,104,107,128,117,114,97,32,101,101
        fcb     118,128,151,32,97,141,39,129,116,134,130,101,69,32,131,166
        fcb     98,108,168,32,100,46,115,139,150,110,99,128,97,108,142,147
        fcb     115,135,181,101,101,143,179,132,101,139,138,103,109,97,58,32
        fcb     97,135,108,128,102,211,102,155,183,200,115,115,141,129,114,137
TABLEEND
