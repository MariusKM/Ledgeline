# Decisions

What we decided and why, newest first. Ideas and open questions are in [TODO.md](TODO.md).

## Current state

Version 0.9.1. The tricks added in 0.6.0, 0.7.0 and 0.8.0 pass the automated tests but have not been
reported on from the game yet.

## 0.9.1 (2026-12-31): no more glow

- **Removed the glow at the screen edges during double points.** It was very distracting in the game.
  The "Double points" countdown and the sound still tell you when points are doubled.
- **The lettering and the paint bursts stay,** with Trick effects in Options as their switch.

## 0.9.0 (2026-12-29): trick effects

- **No shaders and no highlighted ledges.** We found no way for an add-on to bring its own shader, and
  nothing that tells it where ledges or buildings are. So the effects are drawn on the screen.
- **Added trick lettering, bigger paint bursts and a glow during double points.** They are short or soft,
  and add no new panels.
- **One lettering per landing,** for the trick worth most. A landing can score four tricks at once.
- **The paint stops growing at 5,000 points.** Spins have no limit, so the paint needs one.
- **The glow breathes slowly and never flashes,** and is hidden while scoring is paused.
- **One switch for all three,** Trick effects in Options. Off, everything looks as in 0.8.0.
- **Runs and H-O-R-S-E still work with 0.8.0,** because scoring did not change.

## 0.8.0 (2026-12-29): Revert and take-off bonus

- **Added Revert:** at least a 180 one way and then at least a 180 back in one jump. It is named after
  the smaller turn and pays for both turns, because they cancel out in the jump itself.
- **Spins stay without a limit, and so do Reverts.** Spinning on in one direction still pays more than
  turning back by the same amount, but a Revert is one more trick for the multiplier.
- **A Revert counts as a spin** for clean and sketchy landings, height, records and daily goals.
- **Turning back less than a 180 is a wobble.** It neither counts nor splits the turn.
- **Turns of more than 90 degrees in one frame are ignored for Reverts.** At that speed, or when the game
  stutters, a spin can look like a turn the other way. The spin itself is measured as before.
- **Jumping off backwards pays 50 extra, sideways 25,** as part of the jump and not as a trick of its own.
  Otherwise a strafe jump would raise the multiplier or spoil a H-O-R-S-E try by accident.
- **The nearest of eight directions counts.** Diagonally forwards is forwards, diagonally backwards is
  backwards. Jumps on the spot and walking off an edge pay nothing extra.
- **Runs and H-O-R-S-E need 0.8.0 for everyone,** for the same reasons as in 0.6.0.

## 0.7.0 (2026-12-28): Weapon Flip

- **Added Weapon Flip:** draw or sheathe your weapon in the air with the sheathe key (Z), 100 points.
  This is what the in-game test of "weapon swap" had meant.
- **It needs the key press and a real change of the weapon state.** Casting can draw or sheathe a weapon
  too, and that must not give away a second trick.
- **Weapon Swap stays as its own trick** for equipping another weapon.
- **Runs and H-O-R-S-E need 0.7.0 for everyone,** for the same reasons as in 0.6.0.

## 0.6.0 (2026-12-28): tricks in the air and after landing

Tested in the game first, using `/ledge debug`:

| Action in the air | Result |
|---|---|
| Emotes | Do not work: "You can't do that while moving" |
| Drawing or sheathing the weapon (Z) | Works |
| Instant spell on yourself | Works |

- **Added Spellflip, Weapon Swap, Fakie and Take a Seat**, 100 points each. A Moonflip stays at 150.
- **All spells count as one trick.** Otherwise cycling through spells would get around the repeat penalty.
- **Only spells the player starts count.** The game also reports casts the player did not start, so a
  Spellflip needs both the "sent" and the "succeeded" event.
- **A late Spellflip or Weapon Swap is ignored, not a bail.** The game confirms these with a delay, so
  being late is not always the player's fault. A late Moonflip still bails.
- **Drawing or sheathing a weapon does not count.** Changed in 0.7.0.
- **A Fakie needs no spin.** Jumping off backwards and landing the same way counts too.
- **Take a Seat goes by the key press or `/sit`.** The game does not tell add-ons whether you sit.
- **H-O-R-S-E: an unplanned Fakie does not spoil a try,** because a few steps back happen by accident.
- **Runs and H-O-R-S-E need 0.6.0 for everyone.** Runs compare points, and older versions cannot read
  H-O-R-S-E chains with the new tricks.

## 0.5.1 (2026-12-28): clean bonus for spins only

- **A straight jump without a spin is a normal landing.** With the bonus, almost every jump paid extra.

## 0.5.0 (2026-12-28): clean landings

- **Landings are rated by rotation since take-off,** to the nearest 180 degrees, so a 180 can be clean.
  Travel direction would punish strafe jumps and does not exist for a jump on the spot.
- **Clean: within 30 degrees, +25%. Sketchy: more than 60 off, half points.** The combo goes on either way.
- **Run invitations carry a scoring number.** Versions that score differently ignore each other's runs.

## Left out on purpose

- **Blink, leaps, Levitate and Slow Fall.** Height is worked out from time in the air, so these would
  give wrong heights.
- **Attacks.** Scoring pauses in combat.
