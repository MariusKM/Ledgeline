LEDGELINE 0.9.0 - a parkour mini game for WoW: Forever

INSTALL (Windows)
1. In Battle.net pick WoW: Forever, click the gear next to Play, then Show in Explorer.
2. Open the Forever folder (_forever_), then Interface, then AddOns. Create the folders if missing.
3. Unzip so you end up with AddOns\Ledgeline\Ledgeline.toc
4. Restart the game. On the character screen, check that Ledgeline is ticked under AddOns.

UPDATE FROM AN OLDER VERSION
Exit the game, delete the old AddOns\Ledgeline folder, unzip the new one in its place.
Your scores are kept, because the game saves them in its WTF folder instead.

FIRST TIME
Type /ledge calibrate, then jump 3 times on level ground.

HOW TO SCORE
- Jump up onto a crate, fence or wall. Run along it to grind. Higher pays more.
- Jump or walk off to earn it. Points bank 2 seconds after you come down.
- Turn in the air for 180, 360, 540, 720. Spins pay more on bigger drops.
- Spin back the other way in the same jump for a Revert. See MORE TRICKS below.
- Jump off backwards for 50 extra points, or sideways for 25. Running diagonally forwards does
  not count, diagonally backwards does. Walking off an edge does not count.
- Land straight. Facing the way you took off, or exactly backwards, is what counts. A spin
  landed within 30 degrees is Clean and pays 25% more. Any landing more than 60 degrees off is
  Sketchy and pays half, but the combo goes on. Clean tricks are green in the combo counter,
  sketchy ones red.
- Add tricks in the air and right after landing. See MORE TRICKS below.
- Jump again within 2 seconds to keep the combo going. Each trick adds 1 to the multiplier.
- Repeating the same trick in one combo pays less each time.
- A hard fall loses the combo and empties the special meter. Set the limit in Options, from
  50% to 90% of your health, or death only. You can also switch bail off there.
  Add-ons cannot read damage, so the share is estimated from height: 50% is a drop of about
  41 yards and 90% about 63 yards. /ledge debug prints the estimate for each landing.
  In runs and H-O-R-S-E everyone uses the limit of the player who started it.
- Dying loses the combo. Staying up without jumping off loses that part.

SPECIAL METER AND REPEAT PENALTY
Each different trick you bank fills the thin bar under the counter. When it is full, your
points are doubled for 15 seconds. A trick you landed recently pays less, down to half.
Hop Ups, Grinds and Ledge Runs only pay less when repeated inside one combo.

TRICK EFFECTS
- The name of each trick pops up above the combo counter: green for a clean landing, red for a
  sketchy one, white for the rest. If one landing scores several tricks, you see the biggest.
- The paint splash grows with the combo. From 5,000 points, or with a new best combo, a second
  color bursts out behind it.
- The edges of the screen glow softly in gold while your points are doubled.
Switch all of this off with Trick effects in Options. Paint splash has its own switch there.

2-MINUTE RUNS
Open the Party tab and press Start 2-min run. Party members press Join run or type /ledge join.
Everyone needs 0.8.0 or newer and plays by the same rules: bail on, repeat penalty on, no
special meter. A run is on foot or mounted, depending on the player who starts it, and only
combos made that way count. You can join late, and you can also run alone.

H-O-R-S-E
Open the Party tab and click Start a game, or type /ledge horse. Others press Join game or type
/ledge join within 20 seconds. Everyone needs 0.8.0 or newer.
- The setter has 30 seconds to bank a combo. Its first 5 tricks are the chain to copy.
- Everyone else then gets one try, all at the same time, within 45 seconds. Your try starts when
  you land the first trick of the chain, so a wrong start does not count.
- Same tricks, same order. More spin is fine, and which way you jump off does not matter. Drops
  need roughly the same height. A short grind or an extra Fakie between tricks is forgiven.
- Miss and you get a letter. Spell the word and you are out. The setter changes every round.
- Combat voids your try without a letter, but the clock keeps running.
- Options: pick HORSE, PONY or PIG, and lock your chains to your saved spots.

MORE TRICKS
- Revert: spin at least a 180 one way and then at least a 180 back in the same jump. It is as big
  as the smaller of the two turns and pays for both, so 360 and 360 back is a 360 Revert. There is
  no limit. Height and a clean or sketchy landing count as for any spin. If you turn back more than
  once in a jump, the biggest Revert counts.
The others each work once per jump and pay 100 points before the multiplier.
- Spellflip: cast an instant spell in the air. All spells count as the same trick.
- Weapon Flip: draw your weapon or put it away in the air, with the sheathe key (Z by default).
- Weapon Swap: equip another weapon, shield or off-hand item in the air.
- Fakie: land with your back to where you are going, then keep walking backwards for 2 yards.
  Hold the walk backwards key as you land.
- Take a Seat: land, stop and sit down within 0.75 seconds, with the sit key or /sit.
Spellflips, Weapon Flips and Weapon Swaps need 0.4 seconds before you land. A late one does not
count, but you do not bail. Fakie and Take a Seat need a landing that scored.
On top of something they are only earned once you come down.

MOONFLIP (night elves only)
Set a key with /ledge key X, then press it in mid-air, once per jump, at least 0.4 seconds
before you land. Too late and you bail. The game does not tell add-ons when the real flip
animation plays, so the two will only sometimes line up. In H-O-R-S-E it only works when every
player is a night elf.

SPOTS
Open the Spots tab and press Save spot here, or type /ledge spot NAME. Combos that touch the
spot (within 15 yards) set its high score. Click a spot to share it with your party.
Shift + right-click deletes it. Spots above each other count as the same place.

GOALS AND RANKS
Three small goals each day. Each adds 1,000 points towards your rank, which also grows with
your all-time score. Your rank shows on the party leaderboard.

MOUNTED MODE
Off by default. Turn it on with the Mounted button on the scoreboard or /ledge mounted.
Mounted scores, records and party leaderboard are separate from the on-foot ones.
Flying does not score. For the best heights, type /ledge calibrate once while mounted.

SCREEN LAYOUT
- Scoreboard: drag it to move. Drag the bottom right corner sideways to scale it, or up and
  down to show fewer or more rows. Scroll with the mouse wheel.
- Combo counter: press Move counter, drag it, right-click it when done.

COMMANDS
/ledge            scoreboard, and Options at the bottom
/ledge reset      clear session scores, on foot and mounted (the button clears the one shown)
/ledge run        start a 2-minute party run
/ledge horse      start a game of H-O-R-S-E
/ledge join       join a run or game
/ledge leave      leave a run or game
/ledge key X      set your Moonflip key
/ledge spot NAME  save or rename the spot you stand on
/ledge accept     add a spot someone shared
/ledge font       graffiti or plain lettering
/ledge mounted    mounted mode on or off
/ledge layout     put both windows back to their starting size and place
/ledge calibrate  measure your jump
/ledge sound      sounds on or off
/ledge move       drag the combo display
/ledge on, off    start or stop scoring
/ledge status     why scoring is paused
/ledge debug      print each landing to chat, and spells, emotes, weapons and gear you use

LIMITS
WoW does not tell add-ons your height or what you stand on. Ledgeline works out height
from how long you are in the air. Jumping up a steep hill can look like hopping on an object.
Scoring pauses in combat, in instances, while flying, and with slow fall.

CREDITS
Lettering: Sedgwick Ave Display, Copyright 2017 The Sedgwick Ave Project Authors, SIL Open
Font License 1.1 (see Fonts\OFL.txt). Sounds and paint splashes were made for this add-on.
