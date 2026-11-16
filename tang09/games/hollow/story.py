"""story.py -- THE HOLLOW KING's words that belong to no one level: the
title, the tale so far, character creation, help, the diary of Brother
Wendel, death, and the endings.

Text is written in mixed case; on a Nano without the T1 lowercase (or with
it switched off) the engine shows it all in capitals.  {NAME} is the hero's
name and {CLASS} the class; a blank line is a new paragraph.
"""

TITLE = 'THE HOLLOW KING'
SUBTITLE = 'Beneath Greyhollow Abbey'

INTRO = """For three hundred years the great bell of Greyhollow Abbey rang the hours over the village of Ashwick, and no one in Ashwick ever wondered why the monks never once let it fall silent.

Three nights ago it stopped.

Since then the dead have stirred in Ashwick churchyard. The wells have run black. And every child in the village has dreamed the same dream: a king made of bones, a crown of cold light, and a dry voice counting slowly backward from ten.

No word has come down from the abbey. The elders scraped together forty silver crowns and a promise, and of all the swords and spells for three valleys around, only one answered.

You.

The abbey gates stand open. Its halls are empty and its bell tower is hollow, the great bell gone from its beam. In the chapel floor the stone over the crypt has been dragged aside, and cold air breathes up from the dark below."""

LOWER_ASK = """Your CoCo may have the MC6847T1 video chip (a later CoCo 2, or a CoCo Nano with it turned on), which can show true lower case letters.

Show lower case? (Y/N)"""

NAME_ASK = 'What is your name, adventurer?'

CLASS_ASK = 'Choose your calling:'

STATS_HELP = """Your abilities are rolled, four dice each with the lowest dropped, and the best of them given to the abilities your calling needs most. STR is strength, DEX dexterity, CON constitution, INT intellect and WIS wisdom.

ENTER to keep them, R to roll again."""

READY = """{NAME} the {CLASS}, the elders of Ashwick place their hope in you.

Type HELP at any time to see what you can do. CLEAR shows the map of what you have explored, and @ your character sheet."""

HELP = """Type commands of a word or two and press ENTER.

N S E W U D move (NORTH ... DOWN). LOOK, or LOOK AT something (X for short). GET, DROP, EQUIP, REMOVE, USE, DRINK, READ, EAT, OPEN, SEARCH. TALK to those who will. CAST a spell (CAST alone lists yours). ATTACK, FLEE. REST to heal and pray, if nothing is near. BUY, SELL and LIST with a merchant. PRAY, PULL, RING, SAY when it seems right. Your own skills: RALLY, SMITE, LAY, TURN, PICK.

CLEAR (Home on a PC keyboard) shows the map; @ the character sheet; I the pack. SAVE and RESTORE keep your game on the disk. CASE switches lower case, if your Nano can show it. QUIT ends the game."""

DEATH = """Your strength fails, and the dark of Greyhollow closes over you. Far below, the dry voice keeps counting.

You have died."""

DEATH_ASK = 'RESTORE your saved game, or begin a NEW one? (R/N)'

# --- the voice, counting: heard as each level is first reached ------------------
COUNT = ['TEN', 'NINE', 'EIGHT', 'SEVEN', 'SIX', 'FIVE', 'FOUR', 'THREE', 'TWO', 'ONE']

# --- the diary of Brother Wendel: one page on each level -------------------------
DIARY = [
    # 1
    """A torn page, in a young monk's careful hand: "Third week of my novitiate. Brother Aldous says the bell must be rung on every hour, day and night, and that a novice who sleeps through his hour will scrub the crypt for a month. Nobody will tell me why. Tonight, ringing the bell at the third hour, I thought I heard someone below the floor, laughing. -- W." """,
    # 2
    """A water-stained page: "I asked Brother Aldous about the voice. He went white and made me swear on Saint Aldric's bones never to speak of it. So it is real. Every night now it speaks to me between the strokes of the bell. It is so lonely. It says it was a king once, and wise, and that the monks have lied to me about everything. -- W." """,
    # 3
    """A page crusted with dried mud: "The voice showed me the city that sleeps beneath us -- Karth-Ammon, the City of Kings, white towers, gardens on the rooftops. Saint Aldric drowned it in darkness and buried it under this abbey, and the bell is the nail in its coffin. The king beneath us only wants to see the sky again. Is that so terrible? -- W." """,
    # 4
    """A page gnawed at the edges by small teeth: "The goblins came up through the old mine as he said they would. They bow to me. They call me the Herald. I am to bring them gold and they will dig. I told Abbot Hollis nothing. When the time comes I will need someone to carry the pieces down. -- W." """,
    # 5
    """A page in a shaking hand, the ink blotted: "It is done. I climbed the tower with a dwarf-hammer from the old forge and I broke it. The bell screamed when it split, like a living thing. Three pieces: the crown, the tongue, the yoke. The goblins carried them down into the deep. The silence afterward was the loudest thing I have ever heard. -- W." """,
    # 6
    """A page smelling of mould: "Abbot Hollis followed us to the cisterns and tried to take back the crown. I did not mean for him to drown. I did not mean it. The king says it is no matter, the dead serve him gladly. I can hear the abbot now, singing the hours under the black water. He does not stop. -- W." """,
    # 7
    """A page on fine old vellum, written over a much older text: "The king's court still waits for him, three hundred years in the dark, and they bowed to me as I passed. Ser Corvane gave me his own sword to carry. I am the Herald. When the last seal breaks, the king will give me a crown of my own. I have stopped dreaming of anything else. -- W." """,
    # 8
    """A scorched page: "He showed me how his crown was made, here in this forge, in the days of Karth-Ammon -- a crown to hold a king's heart, so that he could never die. Saint Aldric could not break it. Only the bell's voice drives him down into it, and keeps him there. That is why the monks rang and rang. That is why I had to break it. Why do my hands shake? -- W." """,
    # 9
    """A page so creased it has nearly been torn apart: "I saw myself in the mirrors today. I did not know the face. If anyone reads this -- I am still here, inside. I can feel him wearing me like a coat. If the bell is mended, ring it. Ring it even if it kills me. Please. -- W." """,
    # 10
    """The last page, blank but for one line, scratched rather than written: "He is counting for me now." """,
]

VICTORY = """The last echo of the Sanctum Bell rolls away through the deep places of the earth.

Where the Hollow King stood there is only a cold crown on the stones, and as you watch, a crack runs through it, and another, and it falls into grey dust that drifts away on no wind at all.

You climb. It takes a long time. When at last you push open the crypt door, you hear it before you see it: the bell of Greyhollow, ringing the hour over Ashwick, though no one stands in the tower to pull the rope.

The village is waiting in the churchyard. They have heard it too."""

VICTORY_TAMSIN = """At the front of the crowd is a girl with a fox-coloured braid, who breaks away from her mother and runs to you. It is Tamsin. She has told them everything."""

VICTORY_WENDEL = """Behind you on the crypt stair, thin and white-haired at twenty, Brother Wendel climbs into the daylight. He kneels to the elders and asks to ring the bell for the rest of his life. They let him."""

VICTORY_END = """Your name is cut into the stone of the abbey door, beneath Saint Aldric's, and the children of Ashwick sleep without dreaming.

THE END"""

QUIT_ASK = 'Leave the game? Anything not saved is lost. (Y/N)'
SAVED = 'Your game is saved to the disk.'
RESTORED = 'Your saved game is restored.'
NO_SAVE = 'There is no saved game on the disk.'
SAVE_FAIL = 'The disk could not be written. Is it write-protected?'
